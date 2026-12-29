-- TEST BUILD ONLY (branch route-times-test): logs truck route times, lines starting "TROUTE". It sends no command, so
-- it changes nothing in the game. town_growth.gs.lua runs this instead of the growth control.
-- Game scripts run in several Lua states, so the job queue and counters live in the script state, under `troute`,
-- beside whatever the growth control saved there. It reaches a save file only if the game is saved.
local graph = ug_require "danielschaffer_town_rci::/town_rci/route_graph.tl" as TownRouteGraph
local roads = ug_require "danielschaffer_town_rci::/town_rci/roads.tl" as TownRoads
local entity_util = ug_require "::/scripts/entity_util.tl" as EntityUtil

local STEP_MS <const> = 1000            -- game time between jobs
local FIRST_MS <const> = 10000          -- wait after a load
local DELIVERIES <const> = 10
local DELIVERY_WAIT_MS <const> = 240000 -- the test ends by then even with fewer deliveries
local LIMIT_MS <const> = 360000         -- jobs still queued then are dropped
local STOPS_S <const> = 120             -- stops per round trip in the site score
local FAST <const> = 22.3               -- metres per second: faster than 80 km/h counts as highway

local record Point
  x : number
  y : number
  name : string
end

local record Job
  kind : string
  tag : string
  a : Point
  b : {Point}
  town : integer
  line : integer
  edge : integer
  n : integer
  track : boolean
end

local record TownRec
  id : integer
  name : string
  x : number
  y : number
  n : integer
end

local record Trout
  startMs : number
  nextMs : number
  jobs : {Job}
  run : integer
  errors : integer
  deliveries : integer
  seen : {integer : boolean}             -- vehicles a delivery was logged for
  towns : {TownRec}
  top : number                           -- fastest truck on sale, m/s
  highway : {Job}                        -- call jobs whose route used a highway
  scores : {string : {number}}           -- per town: the best score of each site
  done : boolean
end

local record Shared
  troute : Trout
end

local record Stats
  len : number
  time : number
  junctions : integer
  lights : integer
  fast : number
  reversed : integer
  edges : integer
  endX : number
  endY : number
end

local record Timed
  path : {{EdgeId, boolean}}
  ms : number
end

local subscribed = false

local clock : function() : number = (os ~= nil and os.clock) or function() : number return 0 end

local function say(text : string)
  print("TROUTE " .. text)
end

local function gameTimeMs() : number
  local time = api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME) as Engine.Component.GameTime
  return time.gameTime
end

local function position(e : Engine.Entity) : Vec3f
  return entity_util.getPosition(e)
end

local function truckMode() : TransportMode
  return api.type["enum"].TransportMode.TRUCK
end

local function network(e : Engine.Entity) : Engine.Component.TransportNetwork
  return api.engine.getComponent(e, api.type.ComponentType.TRANSPORT_NETWORK) as Engine.Component.TransportNetwork
end

local function baseEdge(e : Engine.Entity) : Engine.Component.BaseEdge
  return api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE) as Engine.Component.BaseEdge
end

local function nodesAt(p : Point) : {NodeId}
  local at = api.type.Vec2f.new(p.x, p.y)
  local found = api.engine.util.octree.findTransportNetworkNodesInCircle(at, 80)
  if #found == 0 then found = api.engine.util.octree.findTransportNetworkNodesInCircle(at, 300) end
  return found
end

local function edgeNodes(e : Engine.Entity) : {NodeId}
  local out : {NodeId} = {}
  for i = 1, #network(e).nodes do out[i] = api.type.NodeId.new(e, i - 1) end
  return out
end

local function speedOf(lane : Edge, top : number) : number
  local speed = top
  if lane.speedLimit > 0 and lane.speedLimit < speed then speed = lane.speedLimit end
  if lane.curveSpeedLimit > 0 and lane.curveSpeedLimit < speed then speed = lane.curveSpeedLimit end
  return speed
end

local function isHighway(e : Engine.Entity, lane : Edge) : boolean
  if lane.speedLimit > FAST then return true end
  local base = baseEdge(e)
  return base ~= nil and tostring(base.roadTemplate):find("highway", 1, true) ~= nil
end

local function findRoute(from : {NodeId}, to : {NodeId}) : Timed
  local t0 = clock()
  local path = api.engine.util.pathfinding.findPathNodeToNode(from, to, { truckMode() })
  return { path = path, ms = (clock() - t0) * 1000 }
end

-- Length, time at `top`, junctions (nodes where three or more segments meet), traffic lights and highway metres.
local function stats(path : {{EdgeId, boolean}}, top : number) : Stats
  local out : Stats = { len = 0, time = 0, junctions = 0, lights = 0, fast = 0, reversed = 0, edges = #path, endX = 0, endY = 0 }
  local networks : {integer : Engine.Component.TransportNetwork} = {}
  local previous = -1
  for _, step in ipairs(path) do
    local id = step[1] as EdgeId
    local e = id.entity
    local net = networks[e as integer] or network(e)
    networks[e as integer] = net
    local lane = net.edges[id.index + 1]
    local len = lane.geometry.length
    out.len = out.len + len
    out.time = out.time + len / speedOf(lane, top)
    if not (step[2] as boolean) then out.reversed = out.reversed + 1 end
    if isHighway(e, lane) then out.fast = out.fast + len end
    if (e as integer) ~= previous and api.engine.getComponent(e, api.type.ComponentType.BASE_NODE) ~= nil then
      if #api.engine.system.streetSystem.getNodeStreetSegments(e) >= 3 then
        out.junctions = out.junctions + 1
        if api.engine.getComponent(e, api.type.ComponentType.BASE_NODE_TRAFFIC_LIGHT) ~= nil then out.lights = out.lights + 1 end
      end
    end
    previous = e as integer
  end
  if #path > 0 then
    local last = position((path[#path][1] as EdgeId).entity)
    if last then out.endX, out.endY = last.x, last.y end
  end
  return out
end

local function describe(s : Stats) : string
  return string.format("edges=%d len=%.0fm time=%.1fs junctions=%d lights=%d highway=%.0f%% reversed=%d",
    s.edges, s.len, s.time, s.junctions, s.lights, s.len > 0 and 100 * s.fast / s.len or 0, s.reversed)
end

local function straight(a : Point, b : Point) : number
  return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

local function townPoint(town : TownRec) : Point
  return { x = town.x, y = town.y, name = town.name }
end

-- ---- jobs ------------------------------------------------------------------------------------------------------

-- 1. The fastest truck on sale, per cargo and overall.
local function vehiclesJob(t : Trout)
  local year = api.engine.util.getYear()
  local cargos = api.res.cargoTypeRep.getAll()
  local passengers = api.res.cargoTypeRep.getPassengerCargoTypeId()
  local best : {integer : {string, number, integer, integer}} = {}
  local overall : {string, number, integer, integer} = nil
  local overallAny : {string, number, integer, integer} = nil
  local trucks, ending = 0, 0
  api.res.modelRep.forEachModelWithMetadata("transportVehicle", function(name : string)
    local model = api.res.modelRep.get(api.res.modelRep.find(name))
    local tv = model.metadata["transportVehicle"] as ModelMetadata.TransportVehicle
    local land = model.metadata["landVehicle"] as ModelMetadata.LandVehicle
    if tv == nil or land == nil or tv.carrier ~= api.type["enum"].Carrier.ROAD then return end
    local carried : {integer} = {}
    for cargo, _ in pairs(cargos) do
      local id = cargo as integer
      if id ~= (passengers as integer) then
        local found = false
        for _, compartment in ipairs(tv.compartments) do
          for _, config in ipairs(compartment.loadConfigs) do
            if api.res.cargoTypeRep.hasCargoType(config.cargoEntry.cargoTypeSet, cargo) then found = true end
          end
        end
        if found then carried[#carried + 1] = id end
      end
    end
    if #carried == 0 then return end
    trucks = trucks + 1
    local av = model.metadata["availability"] as ModelMetadata.Availability
    local from, to = av and av.yearFrom or 0, av and av.yearTo or 0
    if to > 0 then ending = ending + 1 end
    local entry : {string, number, integer, integer} = { name, land.topSpeed, from, to }
    if overallAny == nil or land.topSpeed > (overallAny[2] as number) then overallAny = entry end
    if (from > 0 and year < from) or (to > 0 and year >= to) then return end
    if overall == nil or land.topSpeed > (overall[2] as number) then overall = entry end
    for _, id in ipairs(carried) do
      if best[id] == nil or land.topSpeed > (best[id][2] as number) then best[id] = entry end
    end
  end)
  local function line(what : string, v : {string, number, integer, integer})
    if v == nil then say("vehicle " .. what .. ": none"); return end
    say(string.format("vehicle %s: %s top=%.1fkm/h years=%d-%d", what, v[1] as string, (v[2] as number) * 3.6, v[3] as integer, v[4] as integer))
  end
  say(string.format("vehicle gameYear=%d trucks=%d withEndYear=%d (0 = end years ignored, the No End Year mod)", year, trucks, ending))
  line("fastest on sale", overall)
  line("fastest ignoring years", overallAny)
  for cargo, v in pairs(best) do line("cargo " .. cargos[cargo as CargoTypeId], v) end
  t.top = overall and overall[2] as number or 25
end

-- The towns, largest first, and the about twenty calls of items 2 and 3.
local function townsJob(t : Trout)
  local buildings = api.engine.system.townBuildingSystem.getTown2BuildingMap()
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local at = position(e)
    t.towns[#t.towns + 1] = { id = e as integer, name = api.engine.util.getEntityName(e), x = at.x, y = at.y, n = #(buildings[e] or {}) }
  end, api.type.ComponentType.TOWN)
  table.sort(t.towns, function(a : TownRec, b : TownRec) : boolean
    if a.n ~= b.n then return a.n > b.n end
    return a.id < b.id
  end)
  for _, town in ipairs(t.towns) do say(string.format("town %s buildings=%d x=%.0f y=%.0f", town.name, town.n, town.x, town.y)) end
  local towns = t.towns
  local jobs = t.jobs

  -- Within a town: from the centre to the building farthest from it.
  for i = 1, math.min(5, #towns) do
    local centre = townPoint(towns[i])
    local far : Point = nil
    for _, b in ipairs(buildings[towns[i].id as Engine.Entity] or {}) do
      local at = position(b)
      if at then
        local p : Point = { x = at.x, y = at.y, name = towns[i].name .. " edge" }
        if far == nil or straight(centre, p) > straight(centre, far) then far = p end
      end
    end
    if far then jobs[#jobs + 1] = { kind = "call", tag = "within", a = centre, b = { far } } end
  end

  -- Between towns: ten pairs spread over the range of distances, among the eight largest.
  local pairs_ : {{Point}} = {}
  for i = 1, math.min(8, #towns) do
    for k = i + 1, math.min(8, #towns) do pairs_[#pairs_ + 1] = { townPoint(towns[i]), townPoint(towns[k]) } end
  end
  table.sort(pairs_, function(a : {Point}, b : {Point}) : boolean return straight(a[1], a[2]) < straight(b[1], b[2]) end)
  local count = math.min(10, #pairs_)
  for i = 1, count do
    local pair = pairs_[1 + math.floor((i - 1) * (#pairs_ - 1) / math.max(1, count - 1))]
    jobs[#jobs + 1] = { kind = "call", tag = "between", a = pair[1], b = { pair[2] } }
  end

  -- Several destination towns at once.
  for i = 1, math.min(4, #towns) do
    local others : {Point} = {}
    for k = 1, #towns do
      if k ~= i then others[#others + 1] = townPoint(towns[k]) end
    end
    local a = townPoint(towns[i])
    table.sort(others, function(p : Point, q : Point) : boolean return straight(a, p) < straight(a, q) end)
    while #others > 5 do table.remove(others) end
    jobs[#jobs + 1] = { kind = "call", tag = "multi", a = a, b = others }
  end

  -- No route: a truck to a railway track.
  if #towns > 0 then jobs[#jobs + 1] = { kind = "call", tag = "noroute", a = townPoint(towns[1]), b = {}, track = true } end

  jobs[#jobs + 1] = { kind = "pickShortest" }
  jobs[#jobs + 1] = { kind = "lines" }
  for i = 1, math.min(3, #towns) do jobs[#jobs + 1] = { kind = "sites", town = i } end
end

local function trackNodes(p : Point) : {NodeId}
  local found = api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(p.x, p.y), 5000, api.type.ComponentType.BASE_EDGE)
  for _, e in ipairs(found) do
    if api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE_STREET) == nil then return edgeNodes(e) end
  end
end

-- 2. One timed call.
local function callJob(t : Trout, job : Job)
  local from = nodesAt(job.a)
  local to : {NodeId} = {}
  if job.track then
    to = trackNodes(job.a)
    if to == nil then say("call noroute: no track within 5 km, skipped"); return end
  else
    for _, p in ipairs(job.b) do
      for _, node in ipairs(nodesAt(p)) do to[#to + 1] = node end
    end
  end
  local r = findRoute(from, to)
  local names : {string} = {}
  for i, p in ipairs(job.b) do names[i] = p.name end
  local head = string.format("call %s from=%s to=%s ms=%.2f fromNodes=%d toNodes=%d", job.tag, job.a.name,
    job.track and "a railway track" or table.concat(names, ","), r.ms, #from, #to)
  if #r.path == 0 then say(head .. " NO ROUTE"); return end
  local s = stats(r.path, t.top)
  local reached = job.b[1]
  for _, p in ipairs(job.b) do
    if reached and straight(p, { x = s.endX, y = s.endY }) < straight(reached, { x = s.endX, y = s.endY }) then reached = p end
  end
  local tail = ""
  if reached then tail = string.format(" reached=%s straight=%.0fm", reached.name, straight(job.a, reached)) end
  say(head .. " " .. describe(s) .. tail)
  if job.tag == "between" and s.fast > 0.1 * s.len and straight(job.a, job.b[1]) < 5000 then t.highway[#t.highway + 1] = job end
end

-- 3. Which pairs to compare: up to four of the shortest ones whose route uses a highway.
local function pickShortestJob(t : Trout)
  say("highway pairs under 5 km: " .. #t.highway)
  local picks = t.highway
  if #picks == 0 and #t.towns > 1 then
    picks = { { kind = "call", a = townPoint(t.towns[1]), b = { townPoint(t.towns[2]) } } }
  end
  -- Ahead of the other jobs' results in the log, and before the deadline.
  for i = 1, math.min(4, #picks) do
    table.insert(t.jobs, 1, { kind = "shortest", a = picks[i].a, b = picks[i].b })
  end
end

-- The game's route beside the shortest and the quickest route over the truck lanes of the streets around the pair.
local function shortestJob(t : Trout, job : Job)
  local a, b = job.a, job.b[1]
  local t0 = clock()
  local mid = api.type.Vec2f.new((a.x + b.x) / 2, (a.y + b.y) / 2)
  local found = api.engine.util.octree.findEntitiesInCircle(mid, straight(a, b) / 2 + 1200, api.type.ComponentType.BASE_EDGE)
  local entities : {integer : boolean} = {}
  for _, e in ipairs(found) do
    if api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE_STREET) ~= nil then
      local base = baseEdge(e)
      entities[e as integer], entities[base.node0 as integer], entities[base.node1 as integer] = true, true, true
    end
  end
  local truck = truckMode()
  local arcs : {string : {TownRouteGraph.Arc}} = {}
  local lanes, twoWay = 0, 0
  local function key(node : NodeId) : string
    return (node.entity as integer) .. ":" .. node.index
  end
  local function add(from : string, arc : TownRouteGraph.Arc)
    arcs[from] = arcs[from] or {}
    table.insert(arcs[from], arc)
  end
  for id, _ in pairs(entities) do
    local e = id as Engine.Entity
    local net = network(e)
    for _, lane in ipairs(net and net.edges or {}) do
      if lane.transportModes[truck] then
        local len = lane.geometry.length
        local time, fast = len / speedOf(lane, t.top), isHighway(e, lane) and len or 0
        local from, to = key(lane.conns[1]), key(lane.conns[2])
        lanes = lanes + 1
        add(from, { to = to, len = len, time = time, fast = fast })
        if not lane.forwardOnly then
          twoWay = twoWay + 1
          add(to, { to = from, len = len, time = time, fast = fast })
        end
      end
    end
  end
  local starts : {string} = {}
  for _, node in ipairs(nodesAt(a)) do starts[#starts + 1] = key(node) end
  local goals : {string : boolean} = {}
  for _, node in ipairs(nodesAt(b)) do goals[key(node)] = true end
  local built = (clock() - t0) * 1000
  local name = a.name .. " to " .. b.name
  t0 = clock()
  local short = graph.cheapest(arcs, starts, goals, "len")
  local quick = graph.cheapest(arcs, starts, goals, "time")
  say(string.format("compare %s: graph lanes=%d twoWay=%d buildMs=%.0f searchMs=%.0f", name, lanes, twoWay, built, (clock() - t0) * 1000))
  local function other(what : string, r : TownRouteGraph.Route)
    if r == nil then say("compare " .. name .. " " .. what .. ": no route in the lane graph"); return end
    say(string.format("compare %s %s: len=%.0fm time=%.1fs highway=%.0f%%", name, what, r.len, r.time, 100 * r.fast / math.max(1, r.len)))
  end
  local r = findRoute(nodesAt(a), nodesAt(b))
  local s = stats(r.path, t.top)
  say(string.format("compare %s game: %s", name, describe(s)))
  other("shortest", short)
  other("quickest", quick)
end

-- 5. Which truck lines to read: up to five with the most vehicles.
local function linesJob(t : Trout)
  local found : {{integer, integer}} = {}
  local truck = truckMode()
  for _, line in ipairs(api.engine.system.lineSystem.getLines()) do
    local comp = api.engine.getComponent(line, api.type.ComponentType.LINE) as Engine.Component.Line
    local n = #api.engine.system.transportVehicleSystem.getLineVehicles(line)
    if comp.vehicleInfo.transportModes[truck] and n > 0 and #comp.stops > 1 then found[#found + 1] = { line as integer, n } end
  end
  table.sort(found, function(a : {integer, integer}, b : {integer, integer}) : boolean
    if a[2] ~= b[2] then return a[2] > b[2] end
    return a[1] < b[1]
  end)
  say("truck lines with vehicles: " .. #found)
  for i = math.min(5, #found), 1, -1 do table.insert(t.jobs, 1, { kind = "line", line = found[i][1] }) end
end

local function terminalNode(stop : Engine.Component.Line.Stop) : NodeId
  local group = api.engine.getComponent(stop.stationGroup, api.type.ComponentType.STATION_GROUP) as Engine.Component.StationGroup
  local station = api.engine.getComponent(group.stations[stop.station + 1], api.type.ComponentType.STATION) as Station
  return station.terminals[stop.terminal + 1].vehicleNodeId
end

local function vehicleTop(tv : Engine.Component.TransportVehicle) : number
  local top : number = math.huge
  for _, part in ipairs(tv.transportVehicleConfig.vehicles) do
    local land = api.res.modelRep.get(part.part.modelId).metadata["landVehicle"] as ModelMetadata.LandVehicle
    if land then top = math.min(top, land.topSpeed) end
  end
  return top
end

local function numbers(list : {number}) : string
  local out : {string} = {}
  for i, v in ipairs(list or {}) do out[i] = string.format("%.1f", v) end
  return table.concat(out, "/")
end

local function firsts(list : {{number, integer}}) : string
  local out : {string} = {}
  for i, v in ipairs(list or {}) do out[i] = string.format("%.1f(n=%d)", v[1] as number, v[2] as integer) end
  return table.concat(out, "/")
end

-- 4. A moving truck's own path against the call between the same two terminals.
local function movingTruck(name : string, comp : Engine.Component.Line, vehicles : {Engine.Entity}, top : number)
  for _, v in ipairs(vehicles) do
    local move = api.engine.getComponent(v, api.type.ComponentType.MOVE_PATH) as Engine.Component.MovePath
    local tv = api.engine.getComponent(v, api.type.ComponentType.TRANSPORT_VEHICLE) as Engine.Component.TransportVehicle
    if move and move.dyn.speed > 1 and #move.path.edges > 1 then
      local n = #comp.stops
      local goal = tv.stopIndex % n
      local origin = (goal - 1) % n
      local r = findRoute({ terminalNode(comp.stops[origin + 1]) }, { terminalNode(comp.stops[goal + 1]) })
      local called : {integer : boolean} = {}
      for _, step in ipairs(r.path) do called[(step[1] as EdgeId).entity as integer] = true end
      local own = stats(move.path.edges, top)
      local shared, total = 0, 0
      local seen : {integer : boolean} = {}
      for _, step in ipairs(move.path.edges) do
        local e = (step[1] as EdgeId).entity as integer
        if not seen[e] then
          seen[e] = true
          total = total + 1
          if called[e] then shared = shared + 1 end
        end
      end
      say(string.format("movepath %s vehicle=%d stops=%d>%d at=%d endOffset=%d shared=%d/%d", name, v as integer, origin, goal,
        move.dyn.pathPos.edgeIndex, move.path.endOffset, shared, total))
      say("movepath " .. name .. " vehicle path: " .. describe(own))
      say("movepath " .. name .. " call: " .. describe(stats(r.path, top)))
      return
    end
  end
  say("movepath " .. name .. ": no truck moving now")
end

local function lineJob(t : Trout, job : Job)
  local line = job.line as Engine.Entity
  local comp = api.engine.getComponent(line, api.type.ComponentType.LINE) as Engine.Component.Line
  local vehicles = api.engine.system.transportVehicleSystem.getLineVehicles(line)
  local tv = api.engine.getComponent(vehicles[1], api.type.ComponentType.TRANSPORT_VEHICLE) as Engine.Component.TransportVehicle
  local name = api.engine.util.getEntityName(line)
  local top = vehicleTop(tv)
  local stops = #comp.stops
  say(string.format("line %s stops=%d vehicles=%d vehicleTop=%.1fkm/h sectionTimes(vehicle)=%s", name, stops, #vehicles, top * 3.6, numbers(tv.sectionTimes)))
  for cargo, cargoName in pairs(api.res.cargoTypeRep.getAll()) do
    local info = api.engine.system.transportVehicleSystem.getLineCargoInfo(line, cargo)
    if info and info.totalCapacity > 0 then
      say(string.format("line %s cargo=%s frequency=%.2f numVehicles=%d sectionTimes=%s driveSectionTimes=%s realSectionTimes=%s driveRealSectionTimes=%s",
        name, cargoName, info.frequency, info.numVehicles, numbers(info.sectionTimes), numbers(info.driveSectionTimes),
        firsts(info.realSectionTimes), firsts(info.driveRealSectionTimes)))
    end
  end
  for i = 1, math.min(stops, 8) do
    local r = findRoute({ terminalNode(comp.stops[i]) }, { terminalNode(comp.stops[i % stops + 1]) })
    local s = stats(r.path, top)
    say(string.format("line %s section %d (stop %d>%d) estimate: %s ms=%.2f estimateWithFastest=%.1fs", name, i, i - 1, i % stops,
      #r.path == 0 and "NO ROUTE" or describe(s), r.ms, stats(r.path, t.top).time))
  end
  movingTruck(name, comp, vehicles, top)
end

-- 6. Twelve industry candidate sites of one town: street segments near its industry and centre and those connected to
-- them (as the growth control looks for them), spread apart, ones nearest an industry building first.
local function sitesJob(t : Trout, job : Job)
  local town = t.towns[job.town]
  local node2edges = api.engine.system.streetSystem.getNode2StreetEdgeMap()
  local seeds : {integer} = {}
  local seen : {integer : boolean} = {}
  local function near(x : number, y : number, radius : number)
    for _, e in ipairs(api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(x, y), radius, api.type.ComponentType.BASE_EDGE)) do
      if not seen[e as integer] and api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE_STREET) ~= nil then
        seen[e as integer] = true
        seeds[#seeds + 1] = e as integer
      end
    end
  end
  local buildings : {{number}} = {}   -- x, y, 1 when industry
  for _, b in ipairs(api.engine.system.townBuildingSystem.getTown2BuildingMap()[town.id as Engine.Entity] or {}) do
    local at = position(b)
    local building = api.engine.getComponent(b, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
    local capacity = building and api.engine.getComponent(building.personCapacity, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
    if at and capacity then
      local industry = (capacity.type as integer) == 2
      buildings[#buildings + 1] = { at.x, at.y, industry and 1 or 0 }
      if industry then near(at.x, at.y, 60) end
    end
  end
  near(town.x, town.y, 150)

  local function neighbours(id : integer) : {integer}
    local base = baseEdge(id as Engine.Entity)
    local out : {integer} = {}
    for _, node in ipairs({ base.node0, base.node1 }) do
      for _, other in ipairs(node2edges[node] or {}) do
        if (other as integer) ~= id then out[#out + 1] = other as integer end
      end
    end
    return out
  end
  local function usable(id : integer) : boolean
    local base = baseEdge(id as Engine.Entity)
    return base ~= nil and not base.roadDevelopmentLocked
  end
  local found = roads.collect(seeds, neighbours, usable, 6, 200)

  local industrial : {{number}} = {}   -- edge, x, y
  local rest : {{number}} = {}
  for _, id in ipairs(found) do
    local base = baseEdge(id as Engine.Entity)
    local x, y = (base.position0.x + base.position1.x) / 2, (base.position0.y + base.position1.y) / 2
    local nearest, kind = math.huge as number, 0 as number
    for _, b in ipairs(buildings) do
      local d = (b[1] - x) ^ 2 + (b[2] - y) ^ 2
      if d < nearest then nearest, kind = d, b[3] end
    end
    local list = kind == 1 and industrial or rest
    list[#list + 1] = { id, x, y }
  end

  -- Farthest from those already picked, each time.
  local picked : {{number}} = {}
  local function pick(list : {{number}})
    while #picked < 12 and #list > 0 do
      local best, bestD = 1, -1 as number
      for i, c in ipairs(list) do
        local d = math.huge as number
        for _, p in ipairs(picked) do d = math.min(d, (p[2] - c[2]) ^ 2 + (p[3] - c[3]) ^ 2) end
        if d > bestD then best, bestD = i, d end
      end
      picked[#picked + 1] = table.remove(list, best)
    end
  end
  local industryCount = #industrial
  pick(industrial)
  pick(rest)

  local dests : {Point} = {}
  local here = townPoint(town)
  for _, other in ipairs(t.towns) do
    if straight(here, townPoint(other)) > 1000 then dests[#dests + 1] = townPoint(other) end
  end
  table.sort(dests, function(p : Point, q : Point) : boolean return straight(here, p) < straight(here, q) end)
  while #dests > 3 do table.remove(dests) end

  say(string.format("sites %s: segments=%d industry=%d picked=%d destinations=%d", town.name, #found, industryCount, #picked, #dests))
  local jobs : {Job} = {}
  for i, c in ipairs(picked) do
    jobs[i] = { kind = "site", town = job.town, n = i, edge = c[1] as integer, a = { x = c[2], y = c[3], name = town.name }, b = dests }
  end
  jobs[#jobs + 1] = { kind = "siteSummary", town = job.town }
  for i = #jobs, 1, -1 do table.insert(t.jobs, 1, jobs[i]) end
end

local function siteJob(t : Trout, job : Job)
  local town = t.towns[job.town]
  local from = edgeNodes(job.edge as Engine.Entity)
  local parts : {string} = {}
  local best, ms = 0 as number, 0 as number
  for _, dest in ipairs(job.b) do
    local to = nodesAt(dest)
    local out, back = findRoute(from, to), findRoute(to, from)
    ms = ms + out.ms + back.ms
    if #out.path == 0 or #back.path == 0 then
      parts[#parts + 1] = dest.name .. " no route"
    else
      local rt = stats(out.path, t.top).time + stats(back.path, t.top).time
      local d = straight(job.a, dest)
      local score = d / (rt + STOPS_S)
      best = math.max(best, score)
      parts[#parts + 1] = string.format("%s straight=%.0fm roundTrip=%.0fs score=%.2f", dest.name, d, rt, score)
    end
  end
  say(string.format("site %s #%d x=%.0f y=%.0f best=%.2f callMs=%.2f | %s", town.name, job.n, job.a.x, job.a.y, best, ms, table.concat(parts, " | ")))
  t.scores[town.name] = t.scores[town.name] or {}
  table.insert(t.scores[town.name], best)
end

local function siteSummaryJob(t : Trout, job : Job)
  local name = t.towns[job.town].name
  local scores = t.scores[name] or {}
  if #scores == 0 then say("sites " .. name .. ": no scores"); return end
  table.sort(scores)
  say(string.format("sites %s summary: sites=%d bestScore min=%.2f median=%.2f max=%.2f", name, #scores, scores[1], scores[math.floor((#scores + 1) / 2)], scores[#scores]))
end

local JOBS : {string : function(Trout, Job)} = {
  vehicles = function(t : Trout) vehiclesJob(t) end,
  towns = function(t : Trout) townsJob(t) end,
  call = callJob,
  pickShortest = function(t : Trout) pickShortestJob(t) end,
  shortest = shortestJob,
  lines = function(t : Trout) linesJob(t) end,
  line = lineJob,
  sites = sitesJob,
  site = siteJob,
  siteSummary = siteSummaryJob,
}

-- ---- 7. deliveries ---------------------------------------------------------------------------------------------

local function logDeliveries(t : Trout, events : {CalcTicketPriceCargoEvent})
  for _, p in ipairs(events) do
    if t.deliveries >= DELIVERIES then return end
    if p.stockListEntity >= 0 and not t.seen[p.vehicleEntity as integer] then
      local cargo = api.engine.getComponent(p.simEntity, api.type.ComponentType.SIM_CARGO) as Engine.Component.SimCargo
      local from = cargo and position(cargo.sourceEntity)
      local to = cargo and position(p.stockListEntity)
      if from and to then
        t.seen[p.vehicleEntity as integer] = true
        t.deliveries = t.deliveries + 1
        local now = gameTimeMs()
        say(string.format("delivery %d cargo=%s from=%.0f,%.0f,%.0f to=%.0f,%.0f,%.0f basePrice=%.2f distance=%.1f startTime=%d pickupTime=%d now=%.0f extension=%d adjustedDeliveryTime=%d",
          t.deliveries, api.res.cargoTypeRep.getName(cargo.cargoType), from.x, from.y, from.z, to.x, to.y, to.z, p.basePrice, p.distance,
          cargo.startTime, cargo.pickupTime, now, cargo.deliveryExtensionDuration, api.engine.util.stock.getAdjustedDeliveryTime(cargo.cargoType)))
      end
    end
  end
end

-- ---- the game script -------------------------------------------------------------------------------------------

local function readShared(state : GameScriptState<Shared>) : Shared
  return state:get() or {}
end

local function step(state : GameScriptState<Shared>)
  local shared = readShared(state)
  local now = gameTimeMs()
  local t = shared.troute
  if t == nil then
    say("START route times test: logging only. Do not save. Done in about 5 minutes at normal speed.")
    shared.troute = {
      startMs = now, nextMs = now + FIRST_MS, jobs = { { kind = "vehicles" }, { kind = "towns" } }, run = 0, errors = 0,
      deliveries = 0, seen = {}, towns = {}, top = 25, highway = {}, scores = {}, done = false,
    }
    state:set(shared)
    return
  end
  if t.done or now < t.nextMs then return end
  t.nextMs = now + STEP_MS
  local job = table.remove(t.jobs, 1)
  if job and now - t.startMs > LIMIT_MS then
    say("time limit: dropped " .. (#t.jobs + 1) .. " jobs")
    t.jobs = {}
    job = nil
  end
  if job then
    state:set(shared)   -- the job is taken before it runs, so a failure does not repeat it
    t.run = t.run + 1
    local ok, err = pcall(function() : string JOBS[job.kind](t, job); return "" end)
    if not ok then
      t.errors = t.errors + 1
      say("ERROR job=" .. job.kind .. " " .. tostring(err))
    end
  elseif t.deliveries >= DELIVERIES or now - t.startMs >= DELIVERY_WAIT_MS then
    t.done = true
    say(string.format("DONE jobs=%d errors=%d deliveries=%d gameSeconds=%.0f. You can quit now, without saving.",
      t.run, t.errors, t.deliveries, (now - t.startMs) / 1000))
  end
  state:set(shared)
end

local ret : GameScript<Shared> = {
  update = function(_userParams : table, state : GameScriptState<Shared>, dt : number) : any
    if not subscribed then
      subscribed = true
      state:subscribeToEvent("OnCalcTicketPrice")
    end
    if dt == 0.0 then return end
    local ok, err = pcall(function() : string step(state); return "" end)
    if not ok then say("ERROR step " .. tostring(err)) end
  end,

  handleEvent = function(_userParams : table, state : GameScriptState<Shared>, _src : string, id : string, name : string, param : any) : any
    if id ~= "TransportVehicleSystem" or name ~= "OnCalcTicketPrice" then return nil end
    local shared = readShared(state)
    local t = shared.troute
    if t == nil or t.done or t.deliveries >= DELIVERIES then return nil end
    local before = t.deliveries
    local ok, err = pcall(function() : string logDeliveries(t, param as {CalcTicketPriceCargoEvent}); return "" end)
    if not ok then say("ERROR delivery " .. tostring(err)) end
    if t.deliveries > before then state:set(shared) end
    return nil
  end,
}

return ret
