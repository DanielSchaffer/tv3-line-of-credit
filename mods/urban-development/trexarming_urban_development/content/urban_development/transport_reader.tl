-- ENGINE: what the site scoring reads from the game. `sample` keeps the saved stop records (state.stops) up to date:
-- it finds stops near controlled towns, looks at their lines, and folds a reading of how full each counted stop is into
-- its running share. `roadRatio` reads how freely the cars on a street segment move. Pure parts: site_score.tl, stop_usage.tl.
local config = ug_require "trexarming_urban_development::/urban_development/growth_config.tl" as TownControlConfig
local usage = ug_require "trexarming_urban_development::/urban_development/stop_usage.tl" as TownStopUsage
local entity_util = ug_require "::/scripts/entity_util.tl" as EntityUtil

local M : TownTransportReader = {}

-- Line problems after which a line does not run (the rest are not treated as fatal).
local FATAL_PROBLEMS <const> = { "NO_PATH", "ZERO_OR_ONE_STATION", "INCOMPATIBLE_STATIONS" }

local record LineContext
  fatal : {integer : boolean}
  allTowns : {Engine.Entity}
  rooms : {integer : number}             -- per line: its room, or -1 when it does not count
  runs : {integer : boolean}             -- per line: it works (two stops, a vehicle the player has not stopped, no fatal problem)
  cargos : {integer : {integer}}         -- per line: the cargo types (not passengers) it carries, when it works
end

local paxId : integer = nil   -- cargo type ids are 0-based, the line usage table is keyed from 1

local function fatalLines() : {integer : boolean}
  local fatal : {integer : boolean} = {}
  local problem = api.type["enum"].LineProblem as {string : integer}
  for _, row in ipairs(api.engine.util.line.getLineProblems()) do
    for _, name in ipairs(FATAL_PROBLEMS) do
      if row[2] == problem[name] then fatal[row[1] as integer] = true end
    end
  end
  return fatal
end

-- Whether a line works: two stops, a vehicle the player has not stopped, no fatal problem.
local function lineRuns(line : Engine.Entity, ctx : LineContext) : boolean
  local cached = ctx.runs[line as integer]
  if cached ~= nil then return cached end
  local result = false
  local comp = api.engine.getComponent(line, api.type.ComponentType.LINE) as Engine.Component.Line
  if #comp.stops >= 2 and not ctx.fatal[line as integer] then
    for _, v in ipairs(api.engine.system.transportVehicleSystem.getLineVehicles(line)) do
      local tv = api.engine.getComponent(v, api.type.ComponentType.TRANSPORT_VEHICLE) as Engine.Component.TransportVehicle
      if not tv.userStopped then result = true; break end
    end
  end
  ctx.runs[line as integer] = result
  return result
end

-- A line's room for passengers (0 to 1) when it counts for a stop, else nil. It counts when it carries passengers (a
-- passenger capacity above 0), works and is local: buses and trams (light rail reads as tram) always, trains only when
-- one town is all it serves.
local function lineRoom(line : Engine.Entity, ctx : LineContext) : number | nil
  local cached = ctx.rooms[line as integer]
  if cached ~= nil then return cached >= 0 and cached or nil end
  local result : number = -1
  local comp = api.engine.getComponent(line, api.type.ComponentType.LINE) as Engine.Component.Line
  local modes = comp.vehicleInfo.transportModes
  local mode = api.type["enum"].TransportMode
  local road = modes[mode.BUS] or modes[mode.TRAM] or modes[mode.ELECTRIC_TRAM]
  local rail = modes[mode.TRAIN] or modes[mode.ELECTRIC_TRAIN]
  if (road or rail) and lineRuns(line, ctx) then
    local local_ = road
    if not local_ then
      local served = 0
      for _, t in ipairs(ctx.allTowns) do
        if api.engine.util.town.isLineStoppingInTown(line, t) then served = served + 1 end
      end
      local_ = served == 1
    end
    if local_ then
      local u = api.engine.util.line.getLineCapacityUsages(line, false)[paxId + 1]
      if u ~= nil and u.capacity > 0 then result = math.max(0, math.min(1, 1 - u.used / u.capacity)) end
    end
  end
  ctx.rooms[line as integer] = result
  return result >= 0 and result or nil
end

-- The cargo types (not passengers) a working line has capacity for, by cargo type id; rail and truck alike.
local function lineCargos(line : Engine.Entity, ctx : LineContext) : {integer}
  local cached = ctx.cargos[line as integer]
  if cached ~= nil then return cached end
  local out : {integer} = {}
  if lineRuns(line, ctx) then
    for key, u in pairs(api.engine.util.line.getLineCapacityUsages(line, false)) do
      local cargo = (key as integer) - 1   -- the table is keyed from 1, cargo type ids from 0
      if cargo ~= paxId and u.capacity > 0 then out[#out + 1] = cargo end
    end
  end
  ctx.cargos[line as integer] = out
  return out
end

-- Whether any counted line serves the stop, the most room among them, and the cargo types its working lines carry. A stop
-- with no passenger terminal capacity (cargo only) never counts for passengers.
local function classify(station : Engine.Entity, ctx : LineContext) : boolean, number, {integer : boolean}
  local working = false
  local room : number = 0
  local carries : {integer : boolean} = {}
  local passengers = api.engine.util.station.calculateStationUsage(station).terminalCapacity > 0
  local seen : {integer : boolean} = {}
  for _, ls in ipairs(api.engine.system.lineSystem.getLineStopsForStation(station)) do
    local line = ls[1] as Engine.Entity
    if not seen[line as integer] then
      seen[line as integer] = true
      if passengers then
        local r = lineRoom(line, ctx)
        if r ~= nil then working = true; room = math.max(room, r as number) end
      end
      for _, cargo in ipairs(lineCargos(line, ctx)) do carries[cargo] = true end
    end
  end
  return working, room, carries
end

-- One sample: the caller has already decided that it is time (game time `now`). `controlled` are the towns the mod
-- builds for, `allTowns` every town (to tell a one-town train line).
function M.sample(s : TownControlState, now : number, controlled : {Engine.Entity}, allTowns : {Engine.Entity})
  paxId = paxId or api.res.cargoTypeRep.getPassengerCargoTypeId()

  -- Stops that are gone are dropped: removed, or still an entity but without its station component (asking the game for
  -- the usage of such an entity fails with an engine assertion on a missing component).
  for id, _ in pairs(s.stops) do
    local e = id as Engine.Entity
    if not api.engine.entityExists(e) or api.engine.getComponent(e, api.type.ComponentType.STATION) == nil then s.stops[id] = nil end
  end

  -- New stops near one controlled town, the towns in turn.
  if #controlled > 0 then
    s.searchCursor = s.searchCursor % #controlled + 1
    local centre = entity_util.getPosition(controlled[s.searchCursor])
    if centre ~= nil then
      for _, st in ipairs(api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(centre.x, centre.y), config.STOP_SEARCH_RADIUS, api.type.ComponentType.STATION)) do
        if s.stops[st as integer] == nil then
          local at = entity_util.getPosition(st)
          if at ~= nil then s.stops[st as integer] = { x = at.x, y = at.y, working = false, room = 0, share = 0 } end
        end
      end
    end
  end

  -- Which stops have a counted line, a few per sample.
  local looking = usage.pickClassify(s.stops, now, config.LINES_RECHECK_MS, config.LINES_PER_SAMPLE)
  if #looking > 0 then
    local ctx : LineContext = { fatal = fatalLines(), allTowns = allTowns, rooms = {}, runs = {}, cargos = {} }
    for _, id in ipairs(looking) do
      local working, room, carries = classify(id as Engine.Entity, ctx)
      usage.classified(s.stops[id], now, working, room, carries)
    end
  end

  -- How full the counted stops are: over capacity (`overflow`) is full, as the stop readings showed.
  for _, id in ipairs(usage.pickRead(s.stops, config.USAGE_READS_PER_SAMPLE)) do
    local u = api.engine.util.station.calculateStationUsage(id as Engine.Entity)
    usage.observe(s.stops[id], now, u.overflow > 0, config.USAGE_HALF_LIFE_MS)
  end
end

-- The lowest speed ratio over the car lanes of a street segment: current speed over min(limit, curve limit). About 0.67 on an
-- empty street, near 0 in a jam. nil when no car lane was read. Also the lowest current speed itself (metres per second).
function M.roadRatio(edge : Engine.Entity) : number | nil, number | nil
  local network = api.engine.getComponent(edge, api.type.ComponentType.TRANSPORT_NETWORK) as Engine.Component.TransportNetwork
  local car = api.type["enum"].TransportMode.CAR
  local lowest : number | nil = nil
  local slowest : number | nil = nil
  for _, lane in ipairs(network.edges) do
    if lane.transportModes[car] then
      local limit = math.min(lane.speedLimit, lane.curveSpeedLimit)
      if limit > 0 then
        local ratio = lane.curSpeed / limit
        if lowest == nil or ratio < lowest then lowest = ratio end
        if slowest == nil or lane.curSpeed < slowest then slowest = lane.curSpeed end
      end
    end
  end
  return lowest, slowest
end

return M
