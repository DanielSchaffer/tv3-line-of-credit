-- TEST BUILD ONLY (branch route-times-sites): logs truck route times, lines starting "TROUTE". It sends no command, so
-- it changes nothing in the game. town_growth.gs.lua runs this instead of the growth control.
-- Game scripts run in several Lua states. The work (a graph of every street's truck lanes, then searches over it) is
-- module data of one copy, the owner named in the script state; another copy starts over if the owner stops running.
-- The script state holds only `troute`, beside whatever the growth control saved there; it reaches a save file only if
-- the game is saved.
local graph = ug_require "danielschaffer_town_rci::/town_rci/route_graph.tl" as TownRouteGraph
local roads = ug_require "danielschaffer_town_rci::/town_rci/roads.tl" as TownRoads
local entity_util = ug_require "::/scripts/entity_util.tl" as EntityUtil

local type Arc = TownRouteGraph.Arc
local type Lane = TownRouteGraph.Lane

local FIRST_MS <const> = 10000          -- wait after a load
local TAKEOVER_MS <const> = 20000       -- game time without the owner before another copy starts over
local PROGRESS_MS <const> = 30000
local LIMIT_MS <const> = 600000         -- about three times the expected run
-- Work per update; at least one slice of it, whatever the clock says. The game calls `update` once per 200 ms step, in
-- one of about 11 copies in turn, so the owner works about every 2 s of game time (second run: 283 updates in 590 s).
local BUDGET_MS <const> = 150
local CHECKS <const> = 6                -- candidates compared with the game's call
local STOPS_S <const> = 120             -- stops per round trip in the site score
local FAST <const> = 33.333             -- m/s: the fastest truck on sale in the first run (120 km/h)
local SLOW <const> = 8.333              -- a 30 km/h truck
-- Fitted to the 15 line sections of the first run: real drive time is about the lane time times SCALE, or else the
-- lane time plus JUNCTION_S per junction.
local SCALE <const> = 1.43
local JUNCTION_S <const> = 4.2

local record Point
  x : number
  y : number
  name : string
end

local record TownRec
  id : integer
  name : string
  x : number
  y : number
  n : integer
end

local record Value
  time : number   -- round trip, driving alone
  cost : number   -- round trip with junction delays
  len : number
end

-- What `parcelSystem.getParcelData` returns; the game's declarations give it as `any`.
local record ParcelData
  leftEntities : {Engine.Entity}
  rightParcels : {Engine.Entity}
end

local record Candidate
  edge : integer
  x : number
  y : number
  lanes : {Lane}
  ends : {{integer}}          -- entity and index of each lane's far node, for the game's call
  parts : {string : Value}    -- by destination and truck
  ways : {string : integer}   -- directions found; 2 makes a round trip
end

local record Site
  town : TownRec
  dests : {TownRec}
  candidates : {Candidate}
end

local record Step
  name : string
  run : function() : boolean   -- one slice; true when the step is finished
  search : boolean             -- counted in the progress line
  alone : boolean              -- a slice calls the game's path finding: only one per update
end

local record Work
  steps : {Step}
  towns : {TownRec}
  arcs : {string : {Arc}}
  back : {string : {Arc}}
  sites : {Site}
  updates : integer
  longestMs : number
  longestStep : string
  longestCallMs : number
  lastProgressMs : number
  total : integer              -- steps and searches planned, for the progress line
  searches : integer
end

local record Trout
  startMs : number
  owner : string
  beatMs : number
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
  edges : integer
end

local me : string = tostring({})
local work : Work = nil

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

local function speedOf(lane : Edge) : number
  local speed : number = math.huge
  if lane.speedLimit > 0 then speed = lane.speedLimit end
  if lane.curveSpeedLimit > 0 and lane.curveSpeedLimit < speed then speed = lane.curveSpeedLimit end
  return speed
end

local function key(node : NodeId) : string
  return (node.entity as integer) .. ":" .. node.index
end

local function keys(nodes : {NodeId}) : {string}
  local out : {string} = {}
  for i, node in ipairs(nodes) do out[i] = key(node) end
  return out
end

local function findRoute(from : {NodeId}, to : {NodeId}) : {{EdgeId, boolean}}, number
  local t0 = clock()
  local path = api.engine.util.pathfinding.findPathNodeToNode(from, to, { truckMode() })
  local ms = (clock() - t0) * 1000
  work.longestCallMs = math.max(work.longestCallMs, ms)
  return path, ms
end

-- A step of a path: the call returns pairs; a vehicle's MOVE_PATH had no [1] in the first run, so `edgeId` there.
local function edgeOf(step : any) : EdgeId
  local s = step as {any : any}
  return (s[1] or s["edgeId"]) as EdgeId
end

-- Length, driving time at `top`, junctions (nodes where three or more segments meet) and traffic lights.
local function stats(path : {{EdgeId, boolean}}, top : number) : Stats
  local out : Stats = { len = 0, time = 0, junctions = 0, lights = 0, edges = #path }
  local previous = -1
  for _, step in ipairs(path) do
    local id = edgeOf(step)
    local e = id.entity
    local lane = network(e).edges[id.index + 1]
    out.len = out.len + lane.geometry.length
    out.time = out.time + lane.geometry.length / math.min(speedOf(lane), top)
    if (e as integer) ~= previous and api.engine.getComponent(e, api.type.ComponentType.BASE_NODE) ~= nil then
      if #api.engine.system.streetSystem.getNodeStreetSegments(e) >= 3 then
        out.junctions = out.junctions + 1
        if api.engine.getComponent(e, api.type.ComponentType.BASE_NODE_TRAFFIC_LIGHT) ~= nil then out.lights = out.lights + 1 end
      end
    end
    previous = e as integer
  end
  return out
end

local function describe(s : Stats) : string
  return string.format("edges=%d len=%.0fm time=%.1fs junctions=%d lights=%d", s.edges, s.len, s.time, s.junctions, s.lights)
end

local function straight(a : TownRec, x : number, y : number) : number
  return math.sqrt((a.x - x) ^ 2 + (a.y - y) ^ 2)
end

local function townNodes(town : TownRec) : {NodeId}
  return nodesAt({ x = town.x, y = town.y, name = town.name })
end

-- ---- the steps -------------------------------------------------------------------------------------------------

-- Every street's truck lanes, the segments' and the junctions' (which belong to the node entities).
local function graphStep() : Step
  local list : {integer} = nil
  local junction : {integer : boolean} = {}
  local at, lanes = 1, 0
  return { name = "graph", run = function() : boolean
    if list == nil then
      list = {}
      local edges : {integer : boolean} = {}
      for node, segments in pairs(api.engine.system.streetSystem.getNode2StreetEdgeMap()) do
        list[#list + 1] = node as integer
        junction[node as integer] = #segments >= 3
        for _, e in ipairs(segments) do
          if not edges[e as integer] then
            edges[e as integer] = true
            list[#list + 1] = e as integer
          end
        end
      end
      return false
    end
    local truck = truckMode()
    for i = at, math.min(at + 99, #list) do
      local net = network(list[i] as Engine.Entity)
      for _, lane in ipairs(net and net.edges or {}) do
        if lane.transportModes[truck] then
          local from, to = key(lane.conns[1]), key(lane.conns[2])
          local len, speed, meets = lane.geometry.length, speedOf(lane), junction[list[i]]
          lanes = lanes + 1
          graph.add(work.arcs, work.back, from, { to = to, len = len, speed = speed, junction = meets })
          if not lane.forwardOnly then
            graph.add(work.arcs, work.back, to, { to = from, len = len, speed = speed, junction = meets })
          end
        end
      end
    end
    at = at + 100
    if at <= #list then return false end
    say(string.format("graph streetsAndNodes=%d truckLanes=%d", #list, lanes))
    return true
  end }
end

local parcelsUnread = false

-- Parcels along both sides of a segment, the places where town buildings can stand; nil when they cannot be read.
local function parcelsOf(e : Engine.Entity) : integer
  local ok, count = pcall(function() : integer
    local data = api.engine.system.parcelSystem.getParcelData(e) as ParcelData
    if data == nil then return 0 end
    return #data.leftEntities + #data.rightParcels
  end)
  if ok then return count end
  if not parcelsUnread then
    parcelsUnread = true
    say("ERROR parcels not read, so not used to leave segments out: " .. tostring(count))
  end
  return nil
end

local MODES <const> : {string} = { "PERSON", "CAR", "BUS", "TRUCK", "TRAM", "ELECTRIC_TRAM", "TRAM_TRACK",
  "ELECTRIC_TRAM_TRACK", "TRAIN", "AIRCRAFT", "SMALL_AIRCRAFT" }

-- The transport modes any lane of the segment allows.
local function modesOf(lanes : {Edge}) : string
  local byName = api.type["enum"].TransportMode as {string : TransportMode}
  local out : {string} = {}
  for _, name in ipairs(MODES) do
    local m = byName[name]
    for _, lane in ipairs(lanes) do
      if m ~= nil and lane.transportModes[m] then
        out[#out + 1] = name
        break
      end
    end
  end
  return table.concat(out, ",")
end

local function edgeTypeName(base : Engine.Component.BaseEdge) : string
  local types = api.type["enum"].BaseEdgeType
  if base.type == types.TUNNEL then return "tunnel" end
  if base.type == types.BRIDGE then return "bridge" end
  return "normal"
end

-- One town's industry candidates: street segments near its industry and centre and those connected to them, as the
-- growth control looks for them; of those whose nearest building is industry, the ones on the ground that trucks can
-- use and that have parcels. Every one of them gets a `seg` line, left out or not.
local function candidatesStep(site : Site) : Step
  local town = site.town
  local buildings : {{number}} = {}   -- x, y, 1 when industry
  local seeds : {integer} = {}
  local seen : {integer : boolean} = {}
  local ids : {Engine.Entity} = nil
  local found : {integer} = nil
  local b, f = 1, 1
  local beside = 0
  local leftOut : {string : integer} = {}
  local node2edges : {Engine.Entity : {Engine.Entity}} = nil
  local function near(x : number, y : number, radius : number)
    for _, e in ipairs(api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(x, y), radius, api.type.ComponentType.BASE_EDGE)) do
      if not seen[e as integer] and api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE_STREET) ~= nil then
        seen[e as integer] = true
        seeds[#seeds + 1] = e as integer
      end
    end
  end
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
  local function classify(id : integer)
    local e = id as Engine.Entity
    local base = baseEdge(e)
    local x, y = (base.position0.x + base.position1.x) / 2, (base.position0.y + base.position1.y) / 2
    local nearest, industry = math.huge as number, 0 as number
    for _, other in ipairs(buildings) do
      local d = (other[1] - x) ^ 2 + (other[2] - y) ^ 2
      if d < nearest then nearest, industry = d, other[3] end
    end
    if industry ~= 1 then return end
    local c : Candidate = { edge = id, x = x, y = y, lanes = {}, ends = {}, parts = {}, ways = {} }
    local truck = truckMode()
    local lanes = network(e).edges
    for _, lane in ipairs(lanes) do
      if lane.transportModes[truck] then
        local len, speed = lane.geometry.length, speedOf(lane)
        c.lanes[#c.lanes + 1] = { from = key(lane.conns[1]), to = key(lane.conns[2]), len = len, speed = speed }
        c.ends[#c.ends + 1] = { lane.conns[2].entity as integer, lane.conns[2].index }
        if not lane.forwardOnly then
          c.lanes[#c.lanes + 1] = { from = key(lane.conns[2]), to = key(lane.conns[1]), len = len, speed = speed }
          c.ends[#c.ends + 1] = { lane.conns[1].entity as integer, lane.conns[1].index }
        end
      end
    end
    local kind, parcels = edgeTypeName(base), parcelsOf(e)
    local use = #c.lanes == 0 and "noTruckLane" or kind ~= "normal" and kind or parcels == 0 and "noParcels" or "candidate"
    beside = beside + 1
    say(string.format("seg %s x=%.0f y=%.0f z=%.1f type=%s parcels=%s use=%s modes=%s template=%s", town.name, x, y,
      (base.position0.z + base.position1.z) / 2, kind, parcels and tostring(parcels) or "?", use, modesOf(lanes),
      tostring(base.roadTemplate)))
    if use == "candidate" then
      site.candidates[#site.candidates + 1] = c
    else
      leftOut[use] = (leftOut[use] or 0) + 1
    end
  end
  return { name = "candidates " .. town.name, run = function() : boolean
    if ids == nil then
      -- Copies: an engine container's parts are not kept across updates.
      ids = {}
      for i, id in ipairs(api.engine.system.townBuildingSystem.getTown2BuildingMap()[town.id as Engine.Entity] or {}) do ids[i] = id end
      node2edges = api.engine.system.streetSystem.getNode2StreetEdgeMap()
      near(town.x, town.y, 150)
      return false
    end
    if b <= #ids then
      for i = b, math.min(b + 49, #ids) do
        local at = position(ids[i])
        local building = api.engine.getComponent(ids[i], api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
        local capacity = building and api.engine.getComponent(building.personCapacity, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
        if at and capacity then
          local industry = (capacity.type as integer) == 2
          buildings[#buildings + 1] = { at.x, at.y, industry and 1 or 0 }
          if industry then near(at.x, at.y, 60) end
        end
      end
      b = b + 50
      return false
    end
    if found == nil then
      found = roads.collect(seeds, neighbours, usable, 6, 200)
      return false
    end
    for i = f, math.min(f + 19, #found) do classify(found[i]) end
    f = f + 20
    if f <= #found then return false end
    say(string.format("sites %s: segments=%d besideIndustry=%d candidates=%d leftOut: noTruckLane=%d tunnel=%d bridge=%d noParcels=%d",
      town.name, #found, beside, #site.candidates, leftOut["noTruckLane"] or 0, leftOut["tunnel"] or 0,
      leftOut["bridge"] or 0, leftOut["noParcels"] or 0))
    return true
  end }
end

-- One search from a destination (the trips back), or over the reversed lanes (the trips to it).
local function searchStep(dest : TownRec, reversed : boolean, top : number, delay : number,
    finish : function(TownRouteGraph.Search)) : Step
  local search : TownRouteGraph.Search = nil
  local name = string.format("search %s %s %.0f", dest.name, reversed and "to" or "from", top * 3.6)
  return { name = name, search = true, run = function() : boolean
    if search == nil then
      search = graph.start(reversed and work.back or work.arcs, keys(townNodes(dest)), top, delay)
      return false
    end
    if not graph.advance(search, 1500) then return false end
    finish(search)
    return true
  end }
end

local function take(site : Site, part : string, search : TownRouteGraph.Search, reversed : boolean)
  for _, c in ipairs(site.candidates) do
    local trip = graph.trip(search, c.lanes, reversed)
    if trip then
      local v = c.parts[part] or { time = 0, cost = 0, len = 0 }
      v.time, v.cost, v.len = v.time + trip.time, v.cost + trip.cost, v.len + trip.len
      c.parts[part] = v
      c.ways[part] = (c.ways[part] or 0) + 1
    end
  end
end

local function numbers(list : {number}, form : string) : string
  if list == nil then return "none" end
  local out : {string} = {}
  for i, v in ipairs(list) do out[i] = string.format(form, v) end
  return table.concat(out, "/")
end

local record Scored
  rt : number
  score : number
end

-- Round-trip time and score of every candidate with both ways to `dest`, under one delay model.
local function scored(site : Site, dest : TownRec, truck : string, model : string) : {integer : Scored}
  local out : {integer : Scored} = {}
  local part = dest.name .. " " .. truck
  for i, c in ipairs(site.candidates) do
    if c.ways[part] == 2 then
      local v = c.parts[part]
      local rt = model == "scaled" and v.time * SCALE or v.cost
      out[i] = { rt = rt, score = straight(dest, c.x, c.y) / (rt + STOPS_S) }
    end
  end
  return out
end

-- How the candidates differ, for one truck and destination name, in both delay models.
local function saySpread(site : Site, truck : string, dest : string, rows : function(string) : {integer : Scored})
  for _, model in ipairs({ "scaled", "junctions" }) do
    local rts : {number} = {}
    local scores : {number} = {}
    for _, row in pairs(rows(model)) do rts[#rts + 1], scores[#scores + 1] = row.rt, row.score end
    say(string.format("spread %s truck=%s model=%s dest=%s n=%d/%d roundTrip=%s score=%s", site.town.name, truck, model, dest,
      #rts, #site.candidates, numbers(graph.spread(rts), "%.0f"), numbers(graph.spread(scores), "%.2f")))
  end
end

-- Each destination's two searches and its spread, then a line per candidate (round trip: driving s, with junction delays
-- s, metres) and the spread over each candidate's best destination.
local function townSteps(steps : {Step}, site : Site, top : number)
  local truck = string.format("%.0f", top * 3.6)
  for _, dest in ipairs(site.dests) do
    local part = dest.name .. " " .. truck
    steps[#steps + 1] = searchStep(dest, true, top, JUNCTION_S, function(search : TownRouteGraph.Search)
      take(site, part, search, true)
    end)
    steps[#steps + 1] = searchStep(dest, false, top, JUNCTION_S, function(search : TownRouteGraph.Search)
      take(site, part, search, false)
      saySpread(site, truck, dest.name, function(model : string) : {integer : Scored} return scored(site, dest, truck, model) end)
    end)
  end
  steps[#steps + 1] = { name = "report " .. site.town.name, run = function() : boolean
    saySpread(site, truck, "best", function(model : string) : {integer : Scored}
      local best : {integer : Scored} = {}
      for _, dest in ipairs(site.dests) do
        for i, row in pairs(scored(site, dest, truck, model)) do
          if best[i] == nil or row.score > best[i].score then best[i] = row end
        end
      end
      return best
    end)
    for i, c in ipairs(site.candidates) do
      local text : {string} = {}
      for _, dest in ipairs(site.dests) do
        local part = dest.name .. " " .. truck
        local v = c.parts[part]
        text[#text + 1] = c.ways[part] == 2 and string.format("%s: %.0f %.0f %.0f", dest.name, v.time, v.cost, v.len)
          or (dest.name .. ": no route")
      end
      say(string.format("cand %s truck=%s #%d x=%.0f y=%.0f lanes=%d | %s", site.town.name, truck, i, c.x, c.y, #c.lanes,
        table.concat(text, " | ")))
    end
    return true
  end }
end

-- Candidates spread through one town's list, to its nearest destination: the game's call from the far ends of the
-- segment's lanes beside our search without junction delays.
local function checkSteps(steps : {Step}, site : Site)
  local dest = site.dests[1]
  local ours : TownRouteGraph.Search = nil
  steps[#steps + 1] = searchStep(dest, true, FAST, 0, function(search : TownRouteGraph.Search) ours = search end)
  for k = 1, CHECKS do
    steps[#steps + 1] = { name = "check " .. site.town.name, alone = true, run = function() : boolean
      local c = site.candidates[1 + math.floor((k - 1) * (#site.candidates - 1) / (CHECKS - 1))]
      if c == nil then return true end
      local from : {NodeId} = {}
      for i, v in ipairs(c.ends) do from[i] = api.type.NodeId.new(v[1] as Engine.Entity, v[2]) end
      local path, ms = findRoute(from, townNodes(dest))
      local theirs = #path == 0 and "NO ROUTE" or describe(stats(path, FAST))
      local node : string = nil
      for _, lane in ipairs(c.lanes) do
        if ours.cost[lane.to] and (node == nil or ours.cost[lane.to] < ours.cost[node]) then node = lane.to end
      end
      local mine = node and string.format("len=%.0fm time=%.1fs", ours.len[node], ours.time[node]) or "NO ROUTE"
      say(string.format("check %s>%s x=%.0f y=%.0f truckLanes=%d game: %s ms=%.0f | ours: %s", site.town.name, dest.name, c.x,
        c.y, #c.lanes, theirs, ms, mine))
      return true
    end }
  end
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

-- A moving truck's own path against the call between the same two terminals.
local function movingTruck(name : string, comp : Engine.Component.Line, vehicles : {Engine.Entity}, top : number)
  for _, v in ipairs(vehicles) do
    local move = api.engine.getComponent(v, api.type.ComponentType.MOVE_PATH) as Engine.Component.MovePath
    local tv = api.engine.getComponent(v, api.type.ComponentType.TRANSPORT_VEHICLE) as Engine.Component.TransportVehicle
    if move and move.dyn.speed > 1 and #move.path.edges > 1 then
      local n = #comp.stops
      local goal = tv.stopIndex % n
      local origin = (goal - 1) % n
      local path = findRoute({ terminalNode(comp.stops[origin + 1]) }, { terminalNode(comp.stops[goal + 1]) })
      local called : {integer : boolean} = {}
      for _, step in ipairs(path) do called[edgeOf(step).entity as integer] = true end
      local own = stats(move.path.edges, top)
      local shared, total = 0, 0
      local seen : {integer : boolean} = {}
      for _, step in ipairs(move.path.edges) do
        local e = edgeOf(step).entity as integer
        if not seen[e] then
          seen[e] = true
          total = total + 1
          if called[e] then shared = shared + 1 end
        end
      end
      say(string.format("movepath %s vehicle=%d stops=%d>%d at=%d endOffset=%d shared=%d/%d", name, v as integer, origin, goal,
        move.dyn.pathPos.edgeIndex, move.path.endOffset, shared, total))
      say("movepath " .. name .. " vehicle path: " .. describe(own))
      say("movepath " .. name .. " call: " .. describe(stats(path, top)))
      return
    end
  end
  say("movepath " .. name .. ": no truck moving now")
end

-- Up to five truck lines with the most vehicles, one per update.
local function movePathStep() : Step
  local found : {{integer, integer}} = nil
  local n = 1
  return { name = "movepath", alone = true, run = function() : boolean
    if found == nil then
      found = {}
      local truck = truckMode()
      for _, line in ipairs(api.engine.system.lineSystem.getLines()) do
        local comp = api.engine.getComponent(line, api.type.ComponentType.LINE) as Engine.Component.Line
        local count = #api.engine.system.transportVehicleSystem.getLineVehicles(line)
        if comp.vehicleInfo.transportModes[truck] and count > 0 and #comp.stops > 1 then found[#found + 1] = { line as integer, count } end
      end
      table.sort(found, function(a : {integer, integer}, b : {integer, integer}) : boolean
        if a[2] ~= b[2] then return a[2] > b[2] end
        return a[1] < b[1]
      end)
      say("truck lines with vehicles: " .. #found)
      return #found == 0
    end
    local line = found[n][1] as Engine.Entity
    n = n + 1
    local comp = api.engine.getComponent(line, api.type.ComponentType.LINE) as Engine.Component.Line
    local vehicles = api.engine.system.transportVehicleSystem.getLineVehicles(line)
    local tv = api.engine.getComponent(vehicles[1], api.type.ComponentType.TRANSPORT_VEHICLE) as Engine.Component.TransportVehicle
    movingTruck(api.engine.util.getEntityName(line), comp, vehicles, vehicleTop(tv))
    return n > math.min(5, #found)
  end }
end

-- The towns, the three largest as sites with their three nearest towns over 1 km away, and the steps to run, the most
-- wanted results first: the largest town's spreads, its check against the game's call, real trucks' routes, the other two
-- towns, and last the slow truck.
local function plan() : Work
  local out : Work = { steps = {}, towns = {}, arcs = {}, back = {}, sites = {}, updates = 0, longestMs = 0,
    longestStep = "", longestCallMs = 0, lastProgressMs = 0, total = 0, searches = 0 }
  local buildings = api.engine.system.townBuildingSystem.getTown2BuildingMap()
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local at = position(e)
    out.towns[#out.towns + 1] = { id = e as integer, name = api.engine.util.getEntityName(e), x = at.x, y = at.y, n = #(buildings[e] or {}) }
  end, api.type.ComponentType.TOWN)
  table.sort(out.towns, function(a : TownRec, b : TownRec) : boolean
    if a.n ~= b.n then return a.n > b.n end
    return a.id < b.id
  end)
  out.steps[1] = graphStep()
  for i = 1, math.min(3, #out.towns) do
    local town = out.towns[i]
    local dests : {TownRec} = {}
    for _, other in ipairs(out.towns) do
      if straight(town, other.x, other.y) > 1000 then dests[#dests + 1] = other end
    end
    table.sort(dests, function(p : TownRec, q : TownRec) : boolean return straight(town, p.x, p.y) < straight(town, q.x, q.y) end)
    while #dests > 3 do table.remove(dests) end
    out.sites[i] = { town = town, dests = dests, candidates = {} }
  end
  for i, site in ipairs(out.sites) do
    out.steps[#out.steps + 1] = candidatesStep(site)
    townSteps(out.steps, site, FAST)
    if i == 1 then
      checkSteps(out.steps, site)
      out.steps[#out.steps + 1] = movePathStep()
    end
  end
  townSteps(out.steps, out.sites[1], SLOW)
  out.total = #out.steps
  for _, step in ipairs(out.steps) do
    if step.search then out.searches = out.searches + 1 end
  end
  return out
end

-- Runs slices until the budget is used. A failing step is logged and dropped. The longest update counts our own work,
-- not the updates that called the game's path finding.
local function runSlices()
  local t0 = clock()
  local name = ""
  local called = false
  repeat
    local step = work.steps[1]
    if step == nil or (step.alone and name ~= "") then break end
    name, called = step.name, step.alone
    local ok, finished = pcall(step.run)
    if not ok then say("ERROR step=" .. step.name .. " " .. tostring(finished)) end
    if not ok or finished then table.remove(work.steps, 1) end
  until called or (clock() - t0) * 1000 >= BUDGET_MS
  work.updates = work.updates + 1
  local ms = (clock() - t0) * 1000
  if not called and ms > work.longestMs then work.longestMs, work.longestStep = ms, name end
end

-- ---- the game script -------------------------------------------------------------------------------------------

local function readShared(state : GameScriptState<Shared>) : Shared
  return state:get() or {}
end

local function finish(state : GameScriptState<Shared>, waited : number, analysed : boolean)
  local shared = readShared(state)
  shared.troute.done = true
  state:set(shared)
  say(string.format("DONE analysed=%s gameSeconds=%.0f updates=%d longestUpdateMs=%.0f (%s) longestCallMs=%.0f. You can quit now, without saving.",
    tostring(analysed), waited / 1000, work and work.updates or 0, work and work.longestMs or 0,
    work and work.longestStep or "", work and work.longestCallMs or 0))
  work = nil
end

local function progress(waited : number)
  local searches = 0
  for _, step in ipairs(work.steps) do
    if step.search then searches = searches + 1 end
  end
  say(string.format("progress steps=%d/%d searches=%d/%d now=%s updates=%d gameSeconds=%.0f longestUpdateMs=%.0f",
    work.total - #work.steps, work.total, work.searches - searches, work.searches, work.steps[1].name, work.updates,
    waited / 1000, work.longestMs))
end

local function step(state : GameScriptState<Shared>)
  local shared = readShared(state)
  local now = gameTimeMs()
  local t = shared.troute
  if t == nil then
    say("START route times test: logging only. Do not save. About 4 minutes at normal speed, until TROUTE DONE.")
    shared.troute = { startMs = now, owner = "", beatMs = 0, done = false }
    state:set(shared)
    return
  end
  if t.done or now < t.startMs + FIRST_MS then return end
  local waited = now - t.startMs
  if waited >= LIMIT_MS then
    finish(state, waited, false)
    return
  end
  if t.owner ~= me and now - t.beatMs < TAKEOVER_MS then
    work = nil
    return
  end
  t.owner, t.beatMs = me, now
  state:set(shared)
  if work == nil then
    work = plan()
    work.lastProgressMs = now
    say(string.format("work started by a copy of the script: steps=%d searches=%d", work.total, work.searches))
    return
  end
  runSlices()
  if work.steps[1] == nil then
    finish(state, waited, true)
  elseif now - work.lastProgressMs >= PROGRESS_MS then
    work.lastProgressMs = now
    progress(waited)
  end
end

local ret : GameScript<Shared> = {
  update = function(_userParams : table, state : GameScriptState<Shared>, dt : number) : any
    if dt == 0.0 then return end
    local ok, err = pcall(function() : string step(state); return "" end)
    if not ok then say("ERROR step " .. tostring(err)) end
  end,
}

return ret
