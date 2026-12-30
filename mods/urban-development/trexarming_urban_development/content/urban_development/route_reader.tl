-- ENGINE: times the truck routes from the street segments beside industry to the towns that want cargo
-- (destinations.tl), for the growth control to prefer quick ones. Its own search (route_graph.tl) over every street's
-- truck lanes, a slice per update. One copy of the script does it and saves the times in the script state; a round is
-- started again ROUTE_REFRESH_MS after the last ended. A failure drops the times, so industry is placed by the other
-- needs alone. Log prefix: TGROW ROUTES.
local config = ug_require "trexarming_urban_development::/urban_development/growth_config.tl" as TownControlConfig
local graph = ug_require "trexarming_urban_development::/urban_development/route_graph.tl" as TownRouteGraph
local destinations = ug_require "trexarming_urban_development::/urban_development/destinations.tl" as TownDestinations
local score = ug_require "trexarming_urban_development::/urban_development/site_score.tl" as TownSiteScore
local glog = ug_require "trexarming_urban_development::/urban_development/growth_log.tl" as TownControlLog
local timing = ug_require "trexarming_urban_development::/urban_development/timing.tl" as TownTiming
local entity_util = ug_require "::/scripts/entity_util.tl" as EntityUtil
local town_util = ug_require "::/game_mechanics/towns/town_util.tl" as TownUtil

local type Arc = TownRouteGraph.Arc
local type Lane = TownRouteGraph.Lane
local type Search = TownRouteGraph.Search

local record Truck
  name : string
  top : number   -- m/s
end

local record Candidate
  edge : integer
  lanes : {Lane}
  trips : {integer : number}   -- round-trip driving seconds, per destination it has a route to and from
end

local record TownWork
  id : integer
  name : string
  candidates : {Candidate}
end

local record Step
  name : string                -- the stage, for the slow log
  run : function() : boolean   -- each call does one slice; true when the step is finished
end

local record Job
  steps : {Step}
  searched : integer           -- searches finished, of two per destination
  progressMs : number          -- when the next progress line is due
  truck : Truck
  dests : {TownMarket}
  towns : {TownWork}
  arcs : {string : {Arc}}
  back : {string : {Arc}}
  startMs : number
  updates : integer
  longestMs : number
end

local me : string = tostring({})
local job : Job = nil
local fromMs : number = nil
local nextLookMs : number = 0
local failed = false

local function say(text : string)
  print(glog.PREFIX .. " ROUTES " .. text)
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

local function truckLanes(e : Engine.Entity) : {Lane}
  local truck = api.type["enum"].TransportMode.TRUCK
  local network = api.engine.getComponent(e, api.type.ComponentType.TRANSPORT_NETWORK) as Engine.Component.TransportNetwork
  local out : {Lane} = {}
  for _, lane in ipairs(network and network.edges or {}) do
    if lane.transportModes[truck] then
      local from, to = key(lane.conns[1]), key(lane.conns[2])
      local len, speed = lane.geometry.length, speedOf(lane)
      out[#out + 1] = { from = from, to = to, len = len, speed = speed }
      if not lane.forwardOnly then out[#out + 1] = { from = to, to = from, len = len, speed = speed } end
    end
  end
  return out
end

-- The fastest road vehicle for freight that can be bought this year.
local function fastestTruck() : Truck
  local best : Truck = nil
  local year = api.engine.util.getYear()
  api.res.modelRep.forEachModelWithMetadata("transportVehicle", function(name : string)
    local metadata = api.res.modelRep.get(api.res.modelRep.find(name)).metadata
    local vehicle = metadata["transportVehicle"] as ModelMetadata.TransportVehicle
    local land = metadata["landVehicle"] as ModelMetadata.LandVehicle
    local years = metadata["availability"] as ModelMetadata.Availability
    if land == nil or vehicle.carrier ~= api.type["enum"].Carrier.ROAD then return end
    if years ~= nil and ((years.yearFrom > 0 and year < years.yearFrom) or (years.yearTo > 0 and year >= years.yearTo)) then return end
    for _, mode in ipairs(vehicle.transportModes) do
      if mode == api.type["enum"].TransportMode.TRUCK and (best == nil or land.topSpeed > best.top) then
        best = { name = name, top = land.topSpeed }
      end
    end
  end)
  return best
end

local function markets() : {TownMarket}
  local out : {TownMarket} = {}
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local demands = town_util.getCargoSupplyDemands(e)
    local unmet = destinations.unmet({ demands.residential or {}, demands.commercial or {}, demands.industrial or {} })
    local at = entity_util.getPosition(e)
    out[#out + 1] = { id = e as integer, name = api.engine.util.getEntityName(e), x = at.x, y = at.y,
      weight = unmet[1] + unmet[2] + unmet[3], unmet = unmet }
  end, api.type.ComponentType.TOWN)
  return out
end

-- The ground-level street segments with a truck lane near the town's industry buildings.
local function candidateStep(town : TownWork, siteOf : function(Engine.Entity) : TownBuildingSite) : function() : boolean
  local buildings : {Engine.Entity} = nil
  local seen : {integer : boolean} = {}
  local at = 1
  return function() : boolean
    if buildings == nil then
      -- A copy: an engine container is not kept across updates.
      buildings = {}
      for i, b in ipairs(api.engine.system.townBuildingSystem.getTown2BuildingMap()[town.id as Engine.Entity] or {}) do buildings[i] = b end
      return false
    end
    for i = at, math.min(at + 19, #buildings) do
      -- Gone since the list was copied: the town replaced it, or the player bulldozed it.
      local site = api.engine.entityExists(buildings[i]) and siteOf(buildings[i]) or nil
      if site ~= nil and site.type == 3 then
        for _, e in ipairs(api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(site.x, site.y), config.ROUTE_SITE_RADIUS, api.type.ComponentType.BASE_EDGE)) do
          if not seen[e as integer] then
            seen[e as integer] = true
            local base = api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE) as Engine.Component.BaseEdge
            if base.type == api.type["enum"].BaseEdgeType.NORMAL and not base.roadDevelopmentLocked
              and api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE_STREET) ~= nil then
              local lanes = truckLanes(e)
              if #lanes > 0 then
                town.candidates[#town.candidates + 1] = { edge = e as integer, lanes = lanes, trips = {} }
              end
            end
          end
        end
      end
    end
    at = at + 20
    return at > #buildings
  end
end

-- Every street's truck lanes, the segments' and the junctions' (which belong to the node entities).
local function graphStep(work : Job) : function() : boolean
  local list : {integer} = nil
  local at = 1
  return function() : boolean
    if list == nil then
      list = {}
      local seen : {integer : boolean} = {}
      local since = timing.ms()
      local map = api.engine.system.streetSystem.getNode2StreetEdgeMap()
      timing.slow("route-street-map", since)
      for node, segments in pairs(map) do
        list[#list + 1] = node as integer
        for _, e in ipairs(segments) do
          if not seen[e as integer] then
            seen[e as integer] = true
            list[#list + 1] = e as integer
          end
        end
      end
      return false
    end
    for i = at, math.min(at + 99, #list) do
      local e = list[i] as Engine.Entity
      if api.engine.entityExists(e) then
        for _, lane in ipairs(truckLanes(e)) do
          graph.add(work.arcs, work.back, lane.from, { to = lane.to, len = lane.len, speed = lane.speed })
        end
      end
    end
    at = at + 100
    return at > #list
  end
end

-- One destination: the search back to it (times there) and from it (times back), then the trip of each site.
local function destinationStep(work : Job, dest : TownMarket) : function() : boolean
  local starts : {string} = nil
  local there : Search = nil
  local back : Search = nil
  return function() : boolean
    if starts == nil then
      local at = api.type.Vec2f.new(dest.x, dest.y)
      local found = api.engine.util.octree.findTransportNetworkNodesInCircle(at, 80)
      if #found == 0 then found = api.engine.util.octree.findTransportNetworkNodesInCircle(at, 300) end
      starts = {}
      for i, node in ipairs(found) do starts[i] = key(node) end
      there = graph.start(work.back, starts, work.truck.top)
      return false
    end
    if back == nil then
      if graph.advance(there, 500) then
        back = graph.start(work.arcs, starts, work.truck.top)
        work.searched = work.searched + 1
      end
      return false
    end
    if not graph.advance(back, 500) then return false end
    work.searched = work.searched + 1
    local since = timing.ms()
    for _, town in ipairs(work.towns) do
      if town.id ~= dest.id then
        for _, c in ipairs(town.candidates) do
          local out = graph.trip(there, c.lanes, true)
          local home = graph.trip(back, c.lanes, false)
          if out ~= nil and home ~= nil then
            c.trips[dest.id] = config.ROUTE_TIME_FACTOR * (out as number + home as number)
          end
        end
      end
    end
    timing.slow("route-site-times " .. dest.name, since)
    return true
  end
end

local function newJob(now : number, controlled : {Engine.Entity}, hooks : TownRouteHooks) : Job
  local work : Job = { steps = {}, dests = {}, towns = {}, arcs = {}, back = {}, searched = 0,
    progressMs = now + config.ROUTE_PROGRESS_MS, startMs = now, updates = 0, longestMs = 0 }
  work.steps[1] = { name = "setup", run = function() : boolean
    local since = timing.ms()
    work.truck = fastestTruck()
    timing.slow("route-trucks", since)
    since = timing.ms()
    work.dests = destinations.choose(markets())
    timing.slow("route-markets", since)
    if work.truck == nil or #work.dests == 0 then
      say(work.truck == nil and "no truck on sale, industry routes not timed" or "no town has unmet demand, industry routes not timed")
      work.steps = { work.steps[1] }
      return true
    end
    local parts : {string} = {}
    for i, d in ipairs(work.dests) do parts[i] = string.format("%s %.0f/%.0f/%.0f", d.name, d.unmet[1], d.unmet[2], d.unmet[3]) end
    say(string.format("searching: truck %s %.0f km/h; destinations (unmet demand res/com/ind): %s", work.truck.name, work.truck.top * 3.6, table.concat(parts, ", ")))
    for _, e in ipairs(controlled) do
      local town : TownWork = { id = e as integer, name = api.engine.util.getEntityName(e), candidates = {} }
      work.towns[#work.towns + 1] = town
      work.steps[#work.steps + 1] = { name = "sites " .. town.name, run = candidateStep(town, hooks.siteOf) }
    end
    work.steps[#work.steps + 1] = { name = "graph", run = graphStep(work) }
    for _, dest in ipairs(work.dests) do work.steps[#work.steps + 1] = { name = "search " .. dest.name, run = destinationStep(work, dest) } end
    return true
  end }
  return work
end

-- The time of each site is the mean over the destinations other than its own town, weighted by unmet demand. Every site
-- of a town counts the same destinations, those any of them has a route to: a site without one counts the slowest time
-- another site of the town has to it, so that missing a far town does not make it look quick.
local function result(work : Job) : {integer : {integer : number}}
  local out : {integer : {integer : number}} = {}
  for _, town in ipairs(work.towns) do
    local weight = 0.0
    local sums : {number} = {}
    for i = 1, #town.candidates do sums[i] = 0 end
    for _, d in ipairs(work.dests) do
      local slowest : number = nil
      for _, c in ipairs(town.candidates) do
        local t = c.trips[d.id]
        if t ~= nil and (slowest == nil or t > slowest) then slowest = t end
      end
      if slowest ~= nil then
        weight = weight + d.weight
        for i, c in ipairs(town.candidates) do sums[i] = sums[i] + d.weight * (c.trips[d.id] or slowest) end
      end
    end
    if weight > 0 then
      local times : {integer : number} = {}
      local values : {number} = {}
      for i, c in ipairs(town.candidates) do
        values[i] = sums[i] / weight
        times[c.edge] = values[i]
      end
      out[town.id] = times
      table.sort(values)
      say(string.format("%s: %d sites timed, trip time p10 %.0f median %.0f p90 %.0f s", town.name, #values,
        values[math.ceil(#values * 0.1)], score.median(values), values[math.ceil(#values * 0.9)]))
    end
  end
  return out
end

local function controlledTowns(s : TownControlState) : {Engine.Entity}
  local out : {Engine.Entity} = {}
  for e, entry in pairs(s.towns) do
    if entry.confirmedOff then out[#out + 1] = e end
  end
  table.sort(out, function(a : Engine.Entity, b : Engine.Entity) : boolean return (a as integer) < (b as integer) end)
  return out
end

-- Starts a round when one is due and no other copy is at it.
local function claim(state : GameScriptState<TownControlState>, now : number, hooks : TownRouteHooks)
  if not hooks.isOn() then return end
  local s = timing.get(state)
  if s == nil or s.towns == nil then return end
  local routes : TownRouteState = s.trips or {}
  local silentMs : number = nil   -- set when another copy's round is taken over
  if routes.owner ~= nil then
    silentMs = now - routes.beatMs
    if silentMs < config.ROUTE_TAKEOVER_MS then return end
  elseif routes.doneMs ~= nil and now - routes.doneMs < config.ROUTE_REFRESH_MS then
    return
  end
  local controlled = controlledTowns(s)
  if #controlled == 0 then return end
  if silentMs ~= nil then say(string.format("taking over a round silent for %.0f s of game time", silentMs / 1000)) end
  routes.owner, routes.beatMs = me, now
  s.trips = routes
  timing.set(state, s)
  job = newJob(now, controlled, hooks)
end

-- Says this copy is still at it; false when another has taken over or the option is off.
local function beat(state : GameScriptState<TownControlState>, now : number, hooks : TownRouteHooks) : boolean
  local s = timing.get(state)
  if s.trips == nil or s.trips.owner ~= me then return false end
  local on = hooks.isOn()
  if on then s.trips.beatMs = now else s.trips.owner = nil end
  timing.set(state, s)
  return on
end

local function publish(state : GameScriptState<TownControlState>, now : number)
  local s = timing.get(state)
  if s.trips == nil or s.trips.owner ~= me then return end
  local since = timing.ms()
  local times = result(job)
  timing.slow("route-result", since)
  s.trips = { doneMs = now, beatMs = now, times = times }
  timing.set(state, s)
  say(string.format("done: %.0f s of game time, %d updates, longest %.0f ms", (now - job.startMs) / 1000, job.updates, job.longestMs))
end

local function work(state : GameScriptState<TownControlState>, now : number, hooks : TownRouteHooks)
  if now >= nextLookMs then
    nextLookMs = now + config.ROUTE_BEAT_MS
    if job == nil then
      claim(state, now, hooks)
    elseif not beat(state, now, hooks) then
      job = nil
    end
  end
  if job == nil then return end
  local clock : function() : number = os ~= nil and os.clock or nil
  local started = clock and clock() or 0
  local elapsed : number = 0
  local since = timing.ms()
  local first, last = job.steps[1].name, job.steps[1].name
  repeat
    last = job.steps[1].name
    if job.steps[1].run() then table.remove(job.steps, 1) end
    elapsed = clock and (clock() - started) * 1000 or config.ROUTE_BUDGET_MS
  until #job.steps == 0 or elapsed >= config.ROUTE_BUDGET_MS
  job.updates = job.updates + 1
  job.longestMs = math.max(job.longestMs, timing.ms() - since)
  timing.slow("route-slice " .. (first == last and first or first .. " .. " .. last), since)
  if #job.steps == 0 then
    publish(state, now)
    job = nil
  elseif now >= job.progressMs then
    job.progressMs = now + config.ROUTE_PROGRESS_MS
    say(string.format("progress: %d of %d searches done, %d updates", job.searched, 2 * #job.dests, job.updates))
  end
end

local M : TownRouteReader = {}

function M.update(state : GameScriptState<TownControlState>, now : number, hooks : TownRouteHooks)
  if fromMs == nil then fromMs = now + config.ROUTE_START_MS end
  if now < fromMs then return end
  local ok, err = pcall(function() : string work(state, now, hooks); return "" end)
  if ok then return end
  job = nil
  if not failed then
    failed = true
    print(glog.problem("searching truck routes failed, industry is placed without them: " .. tostring(err)))
  end
  pcall(function() : string
    local s = timing.get(state)
    s.trips = { doneMs = now, beatMs = now }
    timing.set(state, s)
    return ""
  end)
end

return M
