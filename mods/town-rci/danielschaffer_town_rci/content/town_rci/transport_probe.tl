-- ENGINE, TEST CODE: logs how full the public transport stops of one town are over time, which lines serve them, and
-- what that costs. It changes nothing in the game: it only reads, and every unproven call runs in pcall.
-- Log tag: TPROBE, then c=<copy tag> (see docs/town-rci/transport-probe.md).
-- One hook: `probe.tick(dt, state)` at the top of town_growth.script.tl's `update`. Game scripts run in several Lua
-- states, so every copy of this module samples on its own; each copy puts its tag on every line it logs.
local entity_util = ug_require "::/scripts/entity_util.tl" as EntityUtil

local TAG <const> = "TPROBE"
local STOP_RADIUS <const> = 500          -- stops are taken from this circle around the probe town's centre
local SAMPLE_MS <const> = 2000           -- game time between samples (a paused game does not advance it)
local MAX_WEIGHT_MS <const> = 6000       -- longest span one sample may stand for (after a jump in game time)
local HEALTH_MS <const> = 10000          -- game time between checks of the stops in range and their lines' health
local SHORT_MS <const> = 300000          -- short window: 5 game minutes
local LONG_MS <const> = 1800000          -- long window: 30 game minutes
local RAW_MS <const> = 60000             -- raw series are logged in chunks of this much game time
local RAW_STOPS <const> = 3              -- raw series for this many stops, and for any chunk with a full reading
local RAW_FIRST_MS <const> = 600000         -- ... but only during the first 10 game minutes
local RAW_MAX_LINES <const> = 60         -- per copy
local MAX_VEHICLES_READ <const> = 20     -- vehicles read per line for capacity and light rail

local record Acc
  start : number
  n : integer
  ms : number
  usedMs : number
  capMs : number
  max : number
  overMs : number
  longest : number
  paxMs : number
  paxMax : number
  paxN : integer
end

local record Stop
  id : integer
  name : string
  kind : string
  rank : integer
  working : boolean
  reason : string
  lineIds : {integer}
  lastT : number
  wasOver : boolean
  streak : number
  lastUsed : number
  lastCap : number
  lastOver : boolean
  lastPax : number
  short : Acc
  long : Acc
  raw : {string}
  rawStart : number
  rawFull : boolean
  logged : boolean
end

local record LineStat
  ok : boolean
  reason : string
end

local tag : string = nil
local tagHash = 0
local started = false
local noTime = false
local updates = 0
local startReal : number = 0
local startGame : number = 0
local nextSample : number = 0
local nextHealth : number = 0
local shortEnd : number = 0
local longEnd : number = 0
local rawEnd : number = 0
local townEntity : Engine.Entity = nil
local townName = "?"
local centreX : number = 0
local centreY : number = 0
local towns : {Engine.Entity} = {}
local stops : {integer : Stop} = {}
local order : {integer} = {}
local nextRank = 0
local linesLogged : {integer : boolean} = {}
local paxId : integer = nil
local rawLines = 0
local errSeen : {string : boolean} = {}
local lineProblemNames : {integer : string} = {}
local lineProblemNothing : integer = 0
local worldStations = -1
local groupsWithLines = -1

-- cost counters, reset each short window
local passes = 0
local passMsSum : number = 0
local passMsMax : number = 0
local passStopsSum = 0
local healthPasses = 0
local healthMsSum : number = 0
local healthMsMax : number = 0

local function say(text : string)
  print(TAG .. " c=" .. tostring(tag) .. " " .. text)
end

local function sayOnce(key : string, text : string)
  if errSeen[key] then return end
  errSeen[key] = true
  say(text)
end

local function clock() : number
  local ok, t = pcall(os.clock)
  if ok and type(t) == "number" then return t as number end
  return -1
end

local function real() : number
  if not noTime then
    local ok, t = pcall(os.time)
    if ok and type(t) == "number" then return t as number end
    noTime = true
  end
  return -1
end

local function try(label : string, fn : function() : string)
  local ok, err = pcall(fn)
  if not ok then sayOnce("ERR " .. label .. tostring(err), "ERR " .. label .. ": " .. tostring(err)) end
end

local function fld(o : any, key : any) : any
  if o == nil then return nil end
  local ok, v = pcall(function() : any return (o as {any : any})[key] end)
  if ok then return v end
  return nil
end

local function nameOf(e : Engine.Entity) : string
  local ok, c = pcall(function() : any
    return api.engine.getComponent(e, api.type.ComponentType.NAME)
  end)
  if ok and c ~= nil then return tostring((c as Engine.Component.Name).name) end
  return "-"
end

local function gameMs() : number
  return (api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME) as Engine.Component.GameTime).gameTime as number
end

local function f2(x : number) : string
  if x == nil then return "nil" end
  return string.format("%.2f", x)
end

local function secs(ms : number) : string
  return string.format("%.0fs", ms / 1000)
end

local function modeString(modes : any) : string
  if modes == nil then return "-" end
  local out : {string} = {}
  local enum = api.type["enum"].TransportMode as {string : any}
  local names : {string} = {
    "PERSON", "CARGO", "CAR", "BUS", "TRUCK", "TRAM", "ELECTRIC_TRAM", "TRAIN", "ELECTRIC_TRAIN", "AIRCRAFT", "SHIP",
    "SMALL_AIRCRAFT", "SMALL_SHIP", "HELICOPTER", "TRAM_TRACK", "ELECTRIC_TRAM_TRACK",
  }
  local set = modes as {any : any}
  for _, n in ipairs(names) do
    if set[enum[n]] then out[#out + 1] = n end
  end
  if #out == 0 then return "(none)" end
  return table.concat(out, "+")
end

-- ---- accumulators ------------------------------------------------------------------------------------------------

local function newAcc(t : number) : Acc
  return { start = t, n = 0, ms = 0, usedMs = 0, capMs = 0, max = 0, overMs = 0, longest = 0, paxMs = 0, paxMax = 0, paxN = 0 }
end

local function addTo(a : Acc, w : number, used : number, cap : number, over : boolean, streak : number, pax : number)
  a.n = a.n + 1
  a.ms = a.ms + w
  a.usedMs = a.usedMs + used * w
  a.capMs = a.capMs + cap * w
  if used > a.max then a.max = used end
  if over then
    a.overMs = a.overMs + w
    if streak > a.longest then a.longest = streak end
  end
  if pax ~= nil then
    a.paxN = a.paxN + 1
    a.paxMs = a.paxMs + pax * w
    if pax > a.paxMax then a.paxMax = pax end
  end
end

-- ---- the probe town --------------------------------------------------------------------------------------------

-- Chosen once per copy: the town with the most buildings (ties go to the lower entity id). Never changed afterwards.
local function pickTown()
  if townEntity ~= nil then return end
  local buildings = api.engine.system.townBuildingSystem.getTown2BuildingMap()
  local best : Engine.Entity = nil
  local bestCount = -1
  towns = {}
  for e, list in pairs(buildings) do
    towns[#towns + 1] = e
    if #list > bestCount or (#list == bestCount and (e as integer) < (best as integer)) then best = e; bestCount = #list end
  end
  table.sort(towns, function(a : Engine.Entity, b : Engine.Entity) : boolean return (a as integer) < (b as integer) end)
  if best == nil then error("no town found") end
  townEntity = best
  townName = nameOf(best)
  local at = entity_util.getPosition(best)
  centreX, centreY = at.x, at.y
  say(string.format("town chosen (fixed for this session): %s (entity %d, %d buildings of %d towns) centre=(%.0f,%.0f); stops within %dm",
    townName, best as integer, bestCount, #towns, centreX, centreY, STOP_RADIUS))
end

-- ---- lines -----------------------------------------------------------------------------------------------------

local function problemName(p : integer) : string
  return lineProblemNames[p] or ("problem#" .. tostring(p))
end

local function loadProblemNames()
  local ok, enum = pcall(function() : any return api.type["enum"].LineProblem end)
  if not ok or enum == nil then return end
  for k, v in pairs(enum as {string : any}) do
    if type(v) == "number" then
      lineProblemNames[v as integer] = tostring(k)
      if k == "NOTHING" then lineProblemNothing = v as integer end
    end
  end
end

-- The light rail flag: read where a script could find it, and say where. The game's own GUI record has `isLightrail`
-- (base/tealdef/gui/line_vehicle_mgmt/vehicle_store_util.d.tl); whether a script can read it is what this tests.
local function lightrailOf(comp : any) : string, string
  local direct = fld(comp, "isLightrail")
  if direct ~= nil then return tostring(direct), "TRANSPORT_VEHICLE.isLightrail" end
  local viaConfig = fld(fld(comp, "config"), "isLightrail")
  if viaConfig ~= nil then return tostring(viaConfig), "TRANSPORT_VEHICLE.config.isLightrail" end
  local tvc = fld(comp, "transportVehicleConfig")
  local parts = fld(tvc, "vehicles")
  local part = fld(fld(parts, 1), "part")
  local modelId = fld(part, "modelId")
  if modelId ~= nil then
    local ok, model = pcall(function() : any return api.res.modelRep.get(modelId as integer) end)
    if ok and model ~= nil then
      local meta = fld(fld(model, "metadata"), "transportVehicle")
      local v = fld(meta, "isLightrail")
      if v ~= nil then return tostring(v), "model metadata.transportVehicle.isLightrail" end
      return "unreadable", "model " .. tostring(modelId) .. " metadata.transportVehicle present=" .. tostring(meta ~= nil)
    end
    return "unreadable", "model " .. tostring(modelId) .. " not found"
  end
  return "unreadable", "no model id"
end

local function tagsOf(comp : any) : string
  local tvc = fld(comp, "transportVehicleConfig")
  local parts = fld(tvc, "vehicles")
  if parts == nil then return "-" end
  local part = fld(fld(parts, 1), "part")
  local modelId = fld(part, "modelId")
  if modelId == nil then return "-" end
  local ok, model = pcall(function() : any return api.res.modelRep.get(modelId as integer) end)
  if not ok or model == nil then return "-" end
  local meta = fld(fld(model, "metadata"), "transportVehicle")
  local ft = fld(meta, "filterTags")
  local out : {string} = {}
  if ft ~= nil then
    for _, t in pairs(ft as {any : any}) do out[#out + 1] = tostring(t) end
  end
  return "model=" .. tostring(modelId) .. " filterTags=[" .. table.concat(out, ",") .. "] meta.transportModes=" .. modeString(fld(meta, "transportModes"))
end

-- Whether a line works: at least 2 stops, at least one vehicle that is not stopped by the player and has a path,
-- and no line problem that stops it running.
local function lineHealth(line : Engine.Entity, problems : {integer : {integer}}, noPath : {integer : boolean}) : LineStat
  local comp : any = api.engine.getComponent(line, api.type.ComponentType.LINE)
  if comp == nil then return { ok = false, reason = "no LINE component" } end
  local nStops = #((comp as Engine.Component.Line).stops)
  if nStops < 2 then return { ok = false, reason = "fewer than 2 stops (" .. tostring(nStops) .. ")" } end
  local vehicles = api.engine.system.transportVehicleSystem.getLineVehicles(line)
  if #vehicles == 0 then return { ok = false, reason = "no vehicles" } end
  local running, stopped, lost = 0, 0, 0
  for _, v in ipairs(vehicles) do
    local tv : any = api.engine.getComponent(v, api.type.ComponentType.TRANSPORT_VEHICLE)
    if fld(tv, "userStopped") == true then
      stopped = stopped + 1
    elseif noPath[v as integer] then
      lost = lost + 1
    else
      running = running + 1
    end
  end
  local list = problems[line as integer]
  local text : {string} = {}
  local fatal = false
  if list ~= nil then
    for _, p in ipairs(list) do
      text[#text + 1] = problemName(p)
      if p ~= lineProblemNothing and (problemName(p) == "NO_PATH" or problemName(p) == "ZERO_OR_ONE_STATION" or problemName(p) == "INCOMPATIBLE_STATIONS") then fatal = true end
    end
  end
  local note = string.format("vehicles=%d running=%d stoppedByPlayer=%d noPath=%d problems=[%s]", #vehicles, running, stopped, lost, table.concat(text, ","))
  if running == 0 then
    local why = stopped > 0 and "all vehicles stopped by the player" or "all vehicles without a path"
    if stopped > 0 and lost > 0 then why = "all vehicles stopped or without a path" end
    return { ok = false, reason = why .. " " .. note }
  end
  if fatal then return { ok = false, reason = "line problem " .. note } end
  return { ok = true, reason = note }
end

-- Logs everything asked about a line, once per copy.
local function logLine(line : Engine.Entity, stat : LineStat)
  if linesLogged[line as integer] then return end
  linesLogged[line as integer] = true
  local c0 = clock()
  local parts : {string} = {}
  local comp = api.engine.getComponent(line, api.type.ComponentType.LINE) as Engine.Component.Line
  parts[#parts + 1] = string.format("line %d name=%s stops=%s health=%s (%s)", line as integer, nameOf(line),
    comp and tostring(#comp.stops) or "?", stat.ok and "working" or "BROKEN", stat.reason)
  try("modes", function() : string
    parts[#parts + 1] = "modeUnion=" .. modeString(api.engine.util.line.getLineTransportModesUnion(line))
    return ""
  end)
  try("lineVehicleInfo", function() : string
    if comp ~= nil and comp.vehicleInfo ~= nil then parts[#parts + 1] = "lineVehicleModes=" .. modeString(comp.vehicleInfo.transportModes) end
    return ""
  end)
  try("vehicles", function() : string
    local vehicles = api.engine.system.transportVehicleSystem.getLineVehicles(line)
    local lrTrue, lrFalse, lrNone = 0, 0, 0
    local lrWhere = "-"
    local capMin : number = 1e9
    local capMax : number = -1
    local capsFirst = "-"
    local carrier = "-"
    local vModes = "-"
    local tags = "-"
    for i, v in ipairs(vehicles) do
      if i > MAX_VEHICLES_READ then break end
      local tv : any = api.engine.getComponent(v, api.type.ComponentType.TRANSPORT_VEHICLE)
      if i == 1 then
        carrier = tostring(fld(tv, "carrier"))
        vModes = modeString(fld(fld(tv, "config"), "transportModes"))
        tags = tagsOf(tv)
      end
      local flag, where = lightrailOf(tv)
      if flag == "true" then lrTrue = lrTrue + 1 elseif flag == "false" then lrFalse = lrFalse + 1 else lrNone = lrNone + 1 end
      if i == 1 then lrWhere = where end
      local okC, caps = pcall(function() : {integer} return api.engine.util.vehicle.getVehicleCapacities(v) end)
      if okC and caps ~= nil then
        local total : number = 0
        local shown : {string} = {}
        for k, x in pairs(caps as {any : any}) do total = total + (x as number); if #shown < 6 then shown[#shown + 1] = tostring(k) .. "=" .. tostring(x) end end
        if total < capMin then capMin = total end
        if total > capMax then capMax = total end
        if i == 1 then capsFirst = table.concat(shown, ",") end
      end
    end
    parts[#parts + 1] = string.format("vehicles=%d carrier=%s vehicleModes=%s isLightrail(true=%d false=%d unreadable=%d, read at %s) capacityPerVehicle=%s..%s (first vehicle by cargo index: %s) %s",
      #vehicles, carrier, vModes, lrTrue, lrFalse, lrNone, lrWhere, capMax >= 0 and tostring(capMin) or "?", capMax >= 0 and tostring(capMax) or "?", capsFirst, tags)
    return ""
  end)
  try("stoppingInTown", function() : string
    local inProbe = api.engine.util.town.isLineStoppingInTown(line, townEntity)
    local others : {string} = {}
    local count = 0
    for _, t in ipairs(towns) do
      if api.engine.util.town.isLineStoppingInTown(line, t) then
        count = count + 1
        if t ~= townEntity then others[#others + 1] = nameOf(t) end
      end
    end
    parts[#parts + 1] = string.format("stopsInProbeTown=%s otherTowns=[%s] townsServed=%d allStopsInOneTown=%s",
      tostring(inProbe), table.concat(others, ","), count, tostring(count == 1))
    return ""
  end)
  try("capacityUsages", function() : string
    local usages = api.engine.util.line.getLineCapacityUsages(line, false)
    local u : {string} = {}
    for cargo, x in pairs(usages) do u[#u + 1] = string.format("cargo%s:%s/%s", tostring(cargo), tostring(x.used), tostring(x.capacity)) end
    table.sort(u)
    parts[#parts + 1] = "capacityUsages=" .. (#u > 0 and table.concat(u, " ") or "(empty)")
    return ""
  end)
  try("maxFrequency", function() : string
    parts[#parts + 1] = "maxFrequency=" .. tostring(api.engine.util.line.getMaxFrequency(line))
    return ""
  end)
  say(table.concat(parts, " | ") .. string.format(" | (%.1f ms)", (clock() - c0) * 1000))
end

-- ---- stops in range and their health -----------------------------------------------------------------------------

local function stopKind(st : Engine.Entity) : string
  local pax = false
  local cargo = false
  local ok1, a = pcall(function() : boolean return api.engine.util.station.isStationOfType(st, false) end)
  local ok2, b = pcall(function() : boolean return api.engine.util.station.isStationOfType(st, true) end)
  if ok1 then pax = a end
  if ok2 then cargo = b end
  if not ok1 and not ok2 then return "?" end
  if pax and cargo then return "pax+cargo" end
  if pax then return "pax" end
  if cargo then return "cargo" end
  return "none"
end

local function healthPass(t : number)
  local c0 = clock()
  -- Line problems (whole world), vehicles with no path.
  local problems : {integer : {integer}} = {}
  local okP, listP = pcall(function() : {{any}} return api.engine.util.line.getLineProblems() as {{any}} end)
  if okP and listP ~= nil then
    for _, row in ipairs(listP) do
      local ln = row[1] as integer
      problems[ln] = problems[ln] or {}
      problems[ln][#problems[ln] + 1] = row[2] as integer
    end
  else
    sayOnce("getLineProblems", "ERR getLineProblems: " .. tostring(listP))
  end
  local noPath : {integer : boolean} = {}
  local okN, listN = pcall(function() : {Engine.Entity} return api.engine.system.transportVehicleSystem.getNoPathVehicles() end)
  if okN and listN ~= nil then
    for _, v in ipairs(listN) do noPath[v as integer] = true end
  else
    sayOnce("getNoPathVehicles", "ERR getNoPathVehicles: " .. tostring(listN))
  end

  local found = api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(centreX, centreY), STOP_RADIUS, api.type.ComponentType.STATION)
  local seen : {integer : boolean} = {}
  local lineStat : {integer : LineStat} = {}
  for _, st in ipairs(found) do
    local id = st as integer
    seen[id] = true
    local lineIds : {integer} = {}
    local have : {integer : boolean} = {}
    local okL, lineStops = pcall(function() : {{Engine.Entity}} return api.engine.system.lineSystem.getLineStopsForStation(st) as {{Engine.Entity}} end)
    if okL and lineStops ~= nil then
      for _, ls in ipairs(lineStops) do
        local ln = ls[1] as integer
        if not have[ln] then have[ln] = true; lineIds[#lineIds + 1] = ln end
      end
    else
      sayOnce("getLineStopsForStation", "ERR getLineStopsForStation: " .. tostring(lineStops))
    end
    local anyOk = false
    local reasons : {string} = {}
    for _, ln in ipairs(lineIds) do
      if lineStat[ln] == nil then
        local okS, stat = pcall(lineHealth, ln as Engine.Entity, problems, noPath)
        lineStat[ln] = okS and stat or { ok = false, reason = "health check failed: " .. tostring(stat) }
      end
      logLine(ln as Engine.Entity, lineStat[ln])
      if lineStat[ln].ok then anyOk = true else reasons[#reasons + 1] = string.format("line %d: %s", ln, lineStat[ln].reason) end
    end
    local reason : string
    if anyOk then reason = "has a working line"
    elseif #lineIds == 0 then reason = "no line"
    else reason = "only broken lines: " .. table.concat(reasons, "; ") end

    local s = stops[id]
    if s == nil then
      nextRank = nextRank + 1
      s = {
        id = id, name = nameOf(st), kind = stopKind(st), rank = nextRank, working = false, reason = "", lineIds = lineIds,
        lastT = -1, wasOver = false, streak = 0, lastUsed = 0, lastCap = 0, lastOver = false, lastPax = nil,
        short = newAcc(t), long = newAcc(t), raw = {}, rawStart = t, rawFull = false, logged = false,
      }
      stops[id] = s
      order[#order + 1] = id
    end
    s.lineIds = lineIds
    if not s.logged then
      s.logged = true
      say(string.format("stop %d %s kind=%s: %s (lines=%d) -> %s", id, s.name, s.kind, anyOk and "WORKING, tracked" or "SKIPPED, not tracked", #lineIds, reason))
    elseif s.working ~= anyOk then
      say(string.format("stop %d %s changed %s -> %s at game %s (lines=%d): %s", id, s.name,
        s.working and "working" or "not working", anyOk and "working" or "not working", secs(t), #lineIds, reason))
    elseif not anyOk and s.reason ~= reason then
      say(string.format("stop %d %s still skipped, reason changed: %s", id, s.name, reason))
    end
    if anyOk and not s.working then s.lastT = -1; s.streak = 0; s.wasOver = false end
    s.working = anyOk
    s.reason = reason
  end
  for id, s in pairs(stops) do
    if not seen[id] and s.working then
      s.working = false
      s.reason = "no longer in range or removed"
      say(string.format("stop %d %s changed working -> not working at game %s: %s", id, s.name, secs(t), s.reason))
    end
  end
  local ms = (clock() - c0) * 1000
  healthPasses = healthPasses + 1
  healthMsSum = healthMsSum + ms
  if ms > healthMsMax then healthMsMax = ms end
end

-- ---- sampling --------------------------------------------------------------------------------------------------

local function readPax(st : Engine.Entity) : number
  if paxId == nil then
    local ok, id = pcall(function() : integer return api.res.cargoTypeRep.getPassengerCargoTypeId() end)
    if not ok then sayOnce("paxId", "ERR getPassengerCargoTypeId: " .. tostring(id)); return nil end
    paxId = id
  end
  local ok, data = pcall(function() : integer
    return api.engine.util.cargo.getCargoQualityDataAtStation(st, paxId).countTotal
  end)
  if not ok then sayOnce("paxRead", "ERR getCargoQualityDataAtStation: " .. tostring(data)); return nil end
  return data as number
end

local function samplePass(t : number)
  local c0 = clock()
  local n = 0
  for _, id in ipairs(order) do
    local s = stops[id]
    if s.working then
      local ok, u = pcall(function() : any
        return api.engine.util.station.calculateStationUsage(id as Engine.Entity)
      end)
      if ok and u ~= nil then
        n = n + 1
        local used = (fld(u, "totalUsed") or 0) as number
        local cap = (fld(u, "terminalCapacity") or 0) as number
        local over = (fld(u, "overflow") or 0) as number > 0 or (cap > 0 and used >= cap)
        local pax = readPax(id as Engine.Entity)
        local w = 0.0
        if s.lastT >= 0 then
          w = t - s.lastT
          if w > MAX_WEIGHT_MS then w = MAX_WEIGHT_MS end
        end
        if over then
          if s.wasOver then s.streak = s.streak + w else s.streak = 0 end
        else
          s.streak = 0
        end
        s.wasOver = over
        s.lastT = t
        s.lastUsed, s.lastCap, s.lastOver, s.lastPax = used, cap, over, pax
        if w > 0 then
          addTo(s.short, w, used, cap, over, s.streak, pax)
          addTo(s.long, w, used, cap, over, s.streak, pax)
        end
        if over then s.rawFull = true end
        s.raw[#s.raw + 1] = string.format("%d/%d%s", used, cap, pax ~= nil and ("p" .. tostring(pax)) or "")
      else
        sayOnce("usage" .. tostring(id), "ERR calculateStationUsage " .. tostring(id) .. ": " .. tostring(u))
      end
    end
  end
  local ms = (clock() - c0) * 1000
  passes = passes + 1
  passMsSum = passMsSum + ms
  passStopsSum = passStopsSum + n
  if ms > passMsMax then passMsMax = ms end
end

local function accLine(win : string, t0 : number, t1 : number, s : Stop, a : Acc) : string
  local span = a.ms
  local mean = span > 0 and a.usedMs / span or 0
  local capMean = span > 0 and a.capMs / span or 0
  local share = span > 0 and a.overMs / span or 0
  local paxMean = (a.paxN > 0 and span > 0) and a.paxMs / span or nil
  return string.format(
    "stopwin win=%s t=[%s..%s] stop=%d %s kind=%s rank=%d lines=%d samples=%d covered=%s mean=%s max=%d capMean=%s overShare=%s longestFull=%s last=%d/%d lastOver=%s pax(mean=%s max=%s last=%s)",
    win, secs(t0), secs(t1), s.id, s.name, s.kind, s.rank, #s.lineIds, a.n, secs(span), f2(mean), a.max, f2(capMean), f2(share),
    secs(a.longest), s.lastUsed, s.lastCap, tostring(s.lastOver), paxMean and f2(paxMean) or "n/a", a.paxN > 0 and tostring(a.paxMax) or "n/a",
    s.lastPax ~= nil and tostring(s.lastPax) or "n/a")
end

local function worldCounts()
  local c0 = clock()
  local ok, map = pcall(function() : any return api.engine.system.catchmentAreaSystem.getStation2edgesMap() end)
  if ok and map ~= nil then
    local n = 0
    for _ in pairs(map as {any : any}) do n = n + 1 end
    worldStations = n
  end
  local c1 = clock()
  local ok2, groups = pcall(function() : any return api.engine.system.lineSystem.getStationGroup2LineStopsMap() end)
  if ok2 and groups ~= nil then
    local n = 0
    for _ in pairs(groups as {any : any}) do n = n + 1 end
    groupsWithLines = n
  end
  say(string.format("world: %d stations (getStation2edgesMap %.1f ms), %d station groups with line stops (getStationGroup2LineStopsMap %.1f ms)",
    worldStations, (c1 - c0) * 1000, groupsWithLines, (clock() - c1) * 1000))
end

local function costLine(t0 : number, t1 : number)
  local avgPass = passes > 0 and passMsSum / passes or 0
  local avgStops = passes > 0 and passStopsSum / passes or 0
  local perStop = avgStops > 0 and avgPass / avgStops or 0
  local perMinute = (60000 / SAMPLE_MS) * avgPass
  local est = ""
  if groupsWithLines >= 0 and perStop > 0 then
    est = string.format(" estimateAllTowns: %d station groups with lines x %.4f ms = %.2f ms per pass, %.1f ms per game minute (per copy); %d stations in the world would be %.2f ms per pass",
      groupsWithLines, perStop, perStop * groupsWithLines, perStop * groupsWithLines * (60000 / SAMPLE_MS), worldStations, perStop * math.max(worldStations, 0))
  end
  say(string.format("cost t=[%s..%s] passes=%d passMs(avg=%.3f max=%.3f) stopsPerPass=%.1f msPerStopSample=%.4f msPerGameMinute=%.2f healthPasses=%d healthMs(avg=%.2f max=%.2f).%s (os.clock)",
    secs(t0), secs(t1), passes, avgPass, passMsMax, avgStops, perStop, perMinute, healthPasses,
    healthPasses > 0 and healthMsSum / healthPasses or 0, healthMsMax, est))
  passes, passMsSum, passMsMax, passStopsSum = 0, 0, 0, 0
  healthPasses, healthMsSum, healthMsMax = 0, 0, 0
end

local function flushRaw(t : number)
  for _, id in ipairs(order) do
    local s = stops[id]
    if #s.raw > 0 then
      if s.working and rawLines < RAW_MAX_LINES and (tagHash % 2 == 0) and ((s.rank <= RAW_STOPS and t - startGame <= RAW_FIRST_MS) or s.rawFull) then
        rawLines = rawLines + 1
        say(string.format("raw stop=%d %s t=%s step=%s used/capacity[pPassengers]: %s", id, s.name, secs(s.rawStart), secs(SAMPLE_MS), table.concat(s.raw, " ")))
      end
      s.raw = {}
      s.rawFull = false
    end
    s.rawStart = t
  end
end

local function stateFingerprint(state : GameScriptState<TownControlState>) : string
  local ok, s = pcall(function() : TownControlState return state:get() end)
  if not ok then return "state:get() raised: " .. tostring(s) end
  if s == nil then return "state:get() = nil" end
  local nTowns, sumLast, sumCalls = 0, 0.0, 0
  for _, e in pairs(s.towns or {}) do
    nTowns = nTowns + 1
    sumLast = sumLast + (e.lastMs or 0)
    sumCalls = sumCalls + (e.calls or 0)
  end
  return string.format("version=%s controlledTowns=%d sumLastMs=%.0f sumCalls=%d topUpBroken=%s", tostring(s.version), nTowns, sumLast, sumCalls, tostring(s.topUpBroken))
end

local function makeTag()
  local addr = tostring({})
  local c = clock()
  tag = string.format("%s-%05x", (addr:match("(%x+)$") or addr):sub(-6), math.floor((c > 0 and c or 0) * 1e6) % 0xfffff)
  tagHash = 0
  for i = 1, #tag do tagHash = tagHash + tag:byte(i) end
end

-- ---- hook ------------------------------------------------------------------------------------------------------

local M : TransportProbe = {}

function M.tick(dt : number, state : GameScriptState<TownControlState>)
  local ok, err = pcall(function() : string
    updates = updates + 1
    if not started then
      started = true
      makeTag()
      loadProblemNames()
      local t = gameMs()
      startGame, startReal = t, real()
      nextSample, nextHealth = t, t
      shortEnd, longEnd, rawEnd = t + SHORT_MS, t + LONG_MS, t + RAW_MS
      local dayLen = "?"
      pcall(function() : string dayLen = tostring(api.util.getDefaultDayDuration()); return "" end)
      say(string.format("copy started (test code, read-only). This tag marks this Lua state's copy of the probe. os.time %s, os.clock %s, game ms %.0f, day length %s ms, sample every %s of game time",
        noTime and "unavailable" or "ok", clock() >= 0 and "ok" or "unavailable", t, dayLen, secs(SAMPLE_MS)))
      say("state check: " .. stateFingerprint(state) .. " (compare this line between copies: the same values at the same game time suggest state:get() is shared)")
    end
    if dt == 0.0 then return "" end
    local t = gameMs()
    if townEntity == nil then
      pickTown()
      worldCounts()
    end
    if t >= nextHealth then
      nextHealth = t + HEALTH_MS
      try("health", function() : string healthPass(t); return "" end)
    end
    if t >= nextSample then
      nextSample = t + SAMPLE_MS
      samplePass(t)
    end
    if t >= rawEnd then
      rawEnd = t + RAW_MS
      flushRaw(t)
    end
    if t >= shortEnd then
      local t0 = shortEnd - SHORT_MS
      say(string.format("---- short window (%s of game time) ended at game %s; real clock elapsed %s s, game advanced %s s", secs(SHORT_MS), secs(t),
        real() >= 0 and tostring(real() - startReal) or "?", tostring(math.floor((t - startGame) / 1000))))
      for _, id in ipairs(order) do
        local s = stops[id]
        if s.working and s.short.n > 0 then say(accLine("short", t0, t, s, s.short)) end
        s.short = newAcc(t)
      end
      costLine(t0, t)
      shortEnd = t + SHORT_MS
    end
    if t >= longEnd then
      local t0 = longEnd - LONG_MS
      say(string.format("---- long window (%s of game time) ended at game %s", secs(LONG_MS), secs(t)))
      for _, id in ipairs(order) do
        local s = stops[id]
        if s.working and s.long.n > 0 then say(accLine("long", t0, t, s, s.long)) end
        s.long = newAcc(t)
      end
      say("state check: " .. stateFingerprint(state))
      try("worldCounts", function() : string worldCounts(); return "" end)
      longEnd = t + LONG_MS
    end
    return ""
  end)
  if not ok then sayOnce("tick" .. tostring(err), "ERR tick: " .. tostring(err)) end
end

return M
