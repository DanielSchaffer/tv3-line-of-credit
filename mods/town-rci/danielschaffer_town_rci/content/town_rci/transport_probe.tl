-- ENGINE, TEST CODE: logs which transport signals a game script can read. It changes nothing in the game: it only
-- reads, and every unproven call runs in pcall. Log tag: TPROBE (see docs/town-rci/transport-probe.md).
-- One hook: `probe.tick(dt)` at the top of town_growth.script.tl's `update`, before any other check, so it runs
-- whether or not 'Control town growth' is on, and while paused if the engine still calls `update` then.
local entity_util = ug_require "::/scripts/entity_util.tl" as EntityUtil

local TAG <const> = "TPROBE"
local ROAD_RADIUS <const> = 300      -- roads are taken from this circle around the probe town's centre
local SET_NEAR <const> = 8           -- the stable set: this many nearest roads ...
local SET_SPREAD <const> = 6         -- ... plus this many spread over the circle
local EXTREMES <const> = 3           -- each snapshot also lists the lowest and highest ratio roads right now
local SNAPSHOT_SECONDS <const> = 20  -- between road snapshots (wall clock; update calls if os.time is unavailable)
local HEAVY_SECONDS <const> = 600    -- between the stop, line and timing probes
local FIRST_HEAVY_SECONDS <const> = 15
local MAX_SNAPSHOTS <const> = 400
local TIMING_READS <const> = 240

local record Lane
  index : integer
  modes : string
  cur : number
  limit : number
  curve : number
  ratio : number
end

local record Road
  id : integer
  set : string
  name : string
  template : string
  x : number
  y : number
  dist : number
  bearing : string
  length : number
  lanes : {Lane}
  lowest : number
end

local started = false
local startClock : number = 0
local lastSnapshot : number = -1e9
local lastHeavy : number = -1e9
local snapshots = 0
local runningUpdates = 0
local pausedUpdates = 0
local pausedSeen = false
local noTime = false
local updates = 0
local townEntity : Engine.Entity = nil
local townName = "?"
local centreX : number = 0
local centreY : number = 0
local stable : {integer} = {}
local stableSet : {integer : string} = {}
local roadsChosen = false
local candidates : {Road} = {}

local function say(text : string)
  print(TAG .. " " .. text)
end

local function try(label : string, fn : function() : string)
  local ok, err = pcall(fn)
  if not ok then say("ERR " .. label .. ": " .. tostring(err)) end
end

local function wall() : number
  if not noTime then
    local ok, t = pcall(os.time)
    if ok and type(t) == "number" then return t as number end
    noTime = true
  end
  return updates / 60
end

local function clock() : number
  local ok, t = pcall(os.clock)
  if ok and type(t) == "number" then return t as number end
  return -1
end

local function nameOf(e : Engine.Entity) : string
  local ok, c = pcall(function() : any
    return api.engine.getComponent(e, api.type.ComponentType.NAME)
  end)
  if ok and c ~= nil then return tostring((c as Engine.Component.Name).name) end
  return "-"
end

local function f1(x : number) : string
  if x == nil then return "nil" end
  return string.format("%.2f", x)
end

local function bearing(dx : number, dy : number) : string
  local names = { "E", "NE", "N", "NW", "W", "SW", "S", "SE" }
  local a = math.atan2(dy, dx)
  local i = math.floor(a / (math.pi / 4) + 0.5) % 8
  return names[i + 1]
end

local function gameDay() : string
  local ok, ms = pcall(function() : number
    return (api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME) as Engine.Component.GameTime).gameTime
  end)
  if not ok then return "?" end
  return string.format("%d", ms as number)
end

-- ---- roads -----------------------------------------------------------------------------------------------------

local function modeString(modes : {any : boolean}) : string
  local out : {string} = {}
  local list : {{string}} = {
    {"CAR", "c"}, {"BUS", "b"}, {"TRUCK", "t"}, {"TRAM", "m"}, {"ELECTRIC_TRAM", "e"}, {"PERSON", "p"}, {"CARGO", "g"},
  }
  local enum = api.type["enum"].TransportMode as {string : any}
  for _, pair in ipairs(list) do
    if modes[enum[pair[1]]] then out[#out + 1] = pair[2] end
  end
  return table.concat(out)
end

-- Reads every vehicle lane (car, bus, truck or tram mode) of one road segment from its TRANSPORT_NETWORK.
local function readLanes(edge : Engine.Entity) : {Lane}, number
  local tn = api.engine.getComponent(edge, api.type.ComponentType.TRANSPORT_NETWORK) as Engine.Component.TransportNetwork
  local lanes : {Lane} = {}
  local lowest : number = nil
  if tn == nil then return lanes, nil end
  local enum = api.type["enum"].TransportMode as {string : any}
  for i, e in ipairs(tn.edges) do
    local modes = e.transportModes as {any : boolean}
    if modes[enum.CAR] or modes[enum.BUS] or modes[enum.TRUCK] or modes[enum.TRAM] or modes[enum.ELECTRIC_TRAM] then
      local limit = e.speedLimit
      local curve = e.curveSpeedLimit
      local cap : number = nil
      if limit and limit > 0 then cap = limit end
      if curve and curve > 0 and (cap == nil or curve < cap) then cap = curve end
      local ratio : number = nil
      if cap and e.curSpeed then ratio = e.curSpeed / cap end
      if ratio and (lowest == nil or ratio < lowest) then lowest = ratio end
      lanes[#lanes + 1] = { index = i - 1, modes = modeString(modes), cur = e.curSpeed, limit = limit, curve = curve, ratio = ratio }
    end
  end
  return lanes, lowest
end

local function describe(id : integer, set : string) : Road
  local edge = id as Engine.Entity
  local base = api.engine.getComponent(edge, api.type.ComponentType.BASE_EDGE) as Engine.Component.BaseEdge
  if base == nil then return nil end
  local x = (base.position0.x + base.position1.x) / 2
  local y = (base.position0.y + base.position1.y) / 2
  local dx, dy = x - centreX, y - centreY
  local lanes, lowest = readLanes(edge)
  return {
    id = id, set = set, name = nameOf(edge), template = tostring(base.roadTemplate),
    x = x, y = y, dist = math.sqrt(dx * dx + dy * dy), bearing = bearing(dx, dy),
    length = base.distance, lanes = lanes, lowest = lowest,
  }
end

local function pickTown() : string
  if townEntity ~= nil then return "" end
  local buildings = api.engine.system.townBuildingSystem.getTown2BuildingMap()
  local best : Engine.Entity = nil
  local bestCount = -1
  for e, list in pairs(buildings) do
    if #list > bestCount then best = e; bestCount = #list end
  end
  if best == nil then error("no town found") end
  townEntity = best
  townName = nameOf(best)
  local at = entity_util.getPosition(best)
  centreX, centreY = at.x, at.y
  say(string.format("town chosen: %s (entity %d, %d buildings) centre=(%.0f,%.0f); roads are taken within %dm of it",
    townName, best as integer, bestCount, centreX, centreY, ROAD_RADIUS))
  return ""
end

-- Scans the street segments around the town; chooses the stable set the first time.
local function scan() : string
  pickTown()
  local found = api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(centreX, centreY), ROAD_RADIUS, api.type.ComponentType.BASE_EDGE)
  local list : {Road} = {}
  for _, edge in ipairs(found) do
    if api.engine.getComponent(edge, api.type.ComponentType.BASE_EDGE_STREET) ~= nil then
      local road = describe(edge as integer, "scan")
      if road and #road.lanes > 0 then list[#list + 1] = road end
    end
  end
  table.sort(list, function(a : Road, b : Road) : boolean return a.dist < b.dist end)
  candidates = list
  if not roadsChosen then
    roadsChosen = true
    for i = 1, math.min(SET_NEAR, #list) do
      stable[#stable + 1] = list[i].id
      stableSet[list[i].id] = "near"
    end
    local rest = #list - SET_NEAR
    if rest > 0 then
      for k = 1, SET_SPREAD do
        local at = SET_NEAR + math.max(1, math.floor(rest * k / SET_SPREAD))
        if at > #list then at = #list end
        local id = list[at].id
        if not stableSet[id] then stable[#stable + 1] = id; stableSet[id] = "spread" end
      end
    end
    say(string.format("%d street segments with vehicle lanes within %dm; stable set of %d chosen", #list, ROAD_RADIUS, #stable))
  end
  return ""
end

local function roadLine(r : Road, seq : integer, paused : boolean, veh : integer) : string
  local parts : {string} = {}
  for _, l in ipairs(r.lanes) do
    parts[#parts + 1] = string.format("L%d[%s cur=%s lim=%s crv=%s r=%s]", l.index, l.modes, f1(l.cur), f1(l.limit), f1(l.curve), f1(l.ratio))
  end
  return string.format(
    "road seq=%d paused=%s set=%s id=%d name=%s tpl=%s at=(%.0f,%.0f) %s %.0fm from %s centre len=%.0f vehNear=%s lowestRatio=%s lanes=%d %s",
    seq, tostring(paused), r.set, r.id, r.name, r.template, r.x, r.y, r.bearing, r.dist, townName, r.length or -1,
    veh >= 0 and tostring(veh) or "n/a", f1(r.lowest), #r.lanes, table.concat(parts, " "))
end

-- Counts player vehicles (UtilVehicle.getVehicles) within reach of each road's midpoint; -1 when unreadable.
local function vehiclePositions() : {{number}}
  local out : {{number}} = {}
  local list = api.engine.util.vehicle.getVehicles()
  for _, v in ipairs(list) do
    local ok, p = pcall(function() : any return api.engine.util.vehicle.getPosition(v) end)
    if ok and p ~= nil then out[#out + 1] = { (p as Vec3f).x, (p as Vec3f).y } end
  end
  return out
end

local function snapshot(paused : boolean) : string
  snapshots = snapshots + 1
  local seq = snapshots
  scan()
  local positions : {{number}} = nil
  local okV, errV = pcall(function() : string positions = vehiclePositions(); return "" end)
  if not okV then say("ERR vehiclePositions: " .. tostring(errV)) end
  local function near(r : Road) : integer
    if positions == nil then return -1 end
    local reach = (r.length or 0) / 2 + 10
    local n = 0
    for _, p in ipairs(positions) do
      local dx, dy = p[1] - r.x, p[2] - r.y
      if dx * dx + dy * dy <= reach * reach then n = n + 1 end
    end
    return n
  end
  say(string.format("snapshot %d day-ms=%s paused=%s updates(running=%d paused=%d since last) playerVehicles=%s",
    seq, gameDay(), tostring(paused), runningUpdates, pausedUpdates, positions and tostring(#positions) or "n/a"))
  runningUpdates, pausedUpdates = 0, 0
  -- Re-read the stable set, so every snapshot shows the same roads.
  for _, id in ipairs(stable) do
    local r = describe(id, stableSet[id])
    if r then say(roadLine(r, seq, paused, near(r))) end
  end
  -- The roads with the lowest and highest ratio right now, as a check on where the traffic is.
  local ranked : {Road} = {}
  for _, r in ipairs(candidates) do if r.lowest ~= nil and not stableSet[r.id] then ranked[#ranked + 1] = r end end
  table.sort(ranked, function(a : Road, b : Road) : boolean return a.lowest < b.lowest end)
  for i = 1, math.min(EXTREMES, #ranked) do
    ranked[i].set = "low"
    say(roadLine(ranked[i], seq, paused, near(ranked[i])))
  end
  for i = #ranked, math.max(#ranked - EXTREMES + 1, EXTREMES + 1), -1 do
    ranked[i].set = "high"
    say(roadLine(ranked[i], seq, paused, near(ranked[i])))
  end
  return ""
end

-- ---- stops, lines, timing --------------------------------------------------------------------------------------

local function stopsProbe() : string
  pickTown()
  local t0 = clock()
  local map = api.engine.system.catchmentAreaSystem.getStation2edgesMap()
  local t1 = clock()
  local stations, entries = 0, 0
  local firstStation : Engine.Entity = nil
  local sample : {string} = {}
  for st, list in pairs(map) do
    stations = stations + 1
    entries = entries + #list
    if stations <= 3 then
      local first : {string} = {}
      for i = 1, math.min(3, #list) do
        local pair = list[i] as {any}
        local id = pair[1] as EdgeId
        first[#first + 1] = string.format("(edge entity=%s index=%s, n=%s)", tostring(id.entity), tostring(id.index), tostring(pair[2]))
      end
      sample[#sample + 1] = string.format("station %s %s has %d edges: %s", tostring(st), nameOf(st), #list, table.concat(first, " "))
    end
    if firstStation == nil and #list > 0 then firstStation = st end
  end
  local t2 = clock()
  say(string.format("getStation2edgesMap: %d stations, %d edge entries; call %.1f ms, counting it %.1f ms (os.clock; -1 = no clock)",
    stations, entries, (t1 - t0) * 1000, (t2 - t1) * 1000))
  for _, s in ipairs(sample) do say("  " .. s) end

  -- Can an EdgeId key be looked up? Read the TRANSPORT_NETWORK edge it points to, with the index as is and plus one.
  if firstStation ~= nil then
    local list = map[firstStation]
    local id = (list[1] as {any})[1] as EdgeId
    local tn = api.engine.getComponent(id.entity, api.type.ComponentType.TRANSPORT_NETWORK) as Engine.Component.TransportNetwork
    if tn == nil then
      say("  EdgeId lookup: no TRANSPORT_NETWORK on entity " .. tostring(id.entity))
    else
      local a, b = tn.edges[id.index], tn.edges[id.index + 1]
      say(string.format("  EdgeId lookup: entity %s has %d edges; edges[index]=%s edges[index+1]=%s (index=%s; Lua tables are 1-based, so index+1 is expected)",
        tostring(id.entity), #tn.edges, a and ("curSpeed " .. f1(a.curSpeed)) or "nil", b and ("curSpeed " .. f1(b.curSpeed)) or "nil", tostring(id.index)))
    end
  end

  -- Stops near the town: station entities in the octree, else every station within the radius.
  local near : {Engine.Entity} = {}
  local okO, resO = pcall(function() : {Engine.Entity}
    return api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(centreX, centreY), 500, api.type.ComponentType.STATION)
  end)
  if okO and #(resO as {Engine.Entity}) > 0 then
    near = resO as {Engine.Entity}
    say(string.format("stations within 500m of %s via octree: %d", townName, #near))
  else
    say("octree STATION search gave nothing (" .. (okO and "empty" or tostring(resO)) .. "); filtering getEntitiesWithComponent(STATION) by distance")
    for _, st in ipairs(api.engine.getEntitiesWithComponent(api.type.ComponentType.STATION)) do
      local at = entity_util.getPosition(st)
      if at ~= nil and (at.x - centreX) ^ 2 + (at.y - centreY) ^ 2 <= 500 * 500 then near[#near + 1] = st end
    end
    say(string.format("stations within 500m of %s by distance filter: %d", townName, #near))
  end
  for i = 1, math.min(8, #near) do
    local st = near[i]
    try("calculateStationUsage " .. tostring(st), function() : string
      local c0 = clock()
      local u = api.engine.util.station.calculateStationUsage(st)
      say(string.format("  station %s %s usage: totalUsed=%s overflow=%s poolCapacity=%s terminalCapacity=%s (%.2f ms)",
        tostring(st), nameOf(st), tostring(u.totalUsed), tostring(u.overflow), tostring(u.poolCapacity), tostring(u.terminalCapacity), (clock() - c0) * 1000))
      return ""
    end)
  end
  return ""
end

local function linesProbe() : string
  local lines = api.engine.getEntitiesWithComponent(api.type.ComponentType.LINE)
  say(string.format("lines in the world: %d", #lines))
  for i = 1, math.min(6, #lines) do
    local line = lines[i]
    try("getLineCapacityUsages " .. tostring(line), function() : string
      local c0 = clock()
      local usages = api.engine.util.line.getLineCapacityUsages(line, false)
      local parts : {string} = {}
      for cargo, u in pairs(usages) do
        parts[#parts + 1] = string.format("cargo %s used=%s cap=%s", tostring(cargo), tostring(u.used), tostring(u.capacity))
      end
      say(string.format("  line %s %s capacity usages (%.2f ms): %s", tostring(line), nameOf(line), (clock() - c0) * 1000,
        #parts > 0 and table.concat(parts, "; ") or "(empty)"))
      return ""
    end)
    try("getMaxFrequency " .. tostring(line), function() : string
      local c0 = clock()
      local freq = api.engine.util.line.getMaxFrequency(line)
      say(string.format("  line %s max frequency %s (%.2f ms)", tostring(line), tostring(freq), (clock() - c0) * 1000))
      return ""
    end)
  end
  return ""
end

-- About TIMING_READS TRANSPORT_NETWORK reads in one step, all lanes of each segment, three runs.
local function timingProbe() : string
  scan()
  local ids : {integer} = {}
  for _, r in ipairs(candidates) do ids[#ids + 1] = r.id end
  if #ids == 0 then say("timing: no segments to read"); return "" end
  for run = 1, 3 do
    local t0 = clock()
    local lanes = 0
    for i = 1, TIMING_READS do
      local edge = ids[(i - 1) % #ids + 1] as Engine.Entity
      local tn = api.engine.getComponent(edge, api.type.ComponentType.TRANSPORT_NETWORK) as Engine.Component.TransportNetwork
      if tn ~= nil then
        for _, e in ipairs(tn.edges) do
          local _c, _l, _v = e.curSpeed, e.speedLimit, e.curveSpeedLimit
          lanes = lanes + 1
        end
      end
    end
    say(string.format("timing run %d: %d TRANSPORT_NETWORK reads (%d distinct segments, %d edge records) in %.2f ms",
      run, TIMING_READS, #ids, lanes, (clock() - t0) * 1000))
  end
  return ""
end

local function heavy() : string
  say("---- heavy probe: stops, lines, timing ----")
  try("stops", stopsProbe)
  try("lines", linesProbe)
  try("timing", timingProbe)
  return ""
end

-- ---- hook ------------------------------------------------------------------------------------------------------

local M : TransportProbe = {}

function M.tick(dt : number)
  local ok, err = pcall(function() : string
    updates = updates + 1
    local paused = dt == 0.0
    if paused then pausedUpdates = pausedUpdates + 1 else runningUpdates = runningUpdates + 1 end
    if paused and not pausedSeen then
      pausedSeen = true
      say(string.format("update called with dt=0 (paused): the script DOES run while paused; snapshots continue (update %d)", updates))
    end
    local now = wall()
    if not started then
      started = true
      startClock = now
      lastSnapshot = now - SNAPSHOT_SECONDS + 5
      lastHeavy = now - HEAVY_SECONDS + FIRST_HEAVY_SECONDS
      say(string.format("probe started (test code, read-only). os.time %s, os.clock %s. snapshot every %ds, heavy probe every %ds",
        noTime and "unavailable" or "ok", clock() >= 0 and "ok" or "unavailable", SNAPSHOT_SECONDS, HEAVY_SECONDS))
    end
    if snapshots >= MAX_SNAPSHOTS then return "" end
    if now - lastSnapshot >= SNAPSHOT_SECONDS then
      lastSnapshot = now
      try("snapshot", function() : string return snapshot(paused) end)
    end
    if now - lastHeavy >= HEAVY_SECONDS then
      lastHeavy = now
      heavy()
    end
    return ""
  end)
  if not ok then say("ERR tick: " .. tostring(err)) end
end

return M
