-- ENGINE: town growth control. Switches each town's own development off and builds for it with
-- makeTownDevelopAtCmd(position, false, true), one building per call, so towns fill the roads that exist and add none.
-- Pure parts: town_target.tl (the size vanilla growth would aim for), xp.tl (experience the base script drops),
-- pace.tl, roads.tl. Settings: growth_config.tl; the on/off option is in mod.json "params" (growth_option.tl).
-- Never sends makeTownUpdateSizeCmd (it adds streets). Log prefix: TGROW.
local config = ug_require "danielschaffer_town_rci::/town_rci/growth_config.tl" as TownControlConfig
local option = ug_require "danielschaffer_town_rci::/town_rci/growth_option.tl" as TownControlOption
local target = ug_require "danielschaffer_town_rci::/town_rci/town_target.tl" as TownTarget
local xp = ug_require "danielschaffer_town_rci::/town_rci/xp.tl" as TownXp
local pace = ug_require "danielschaffer_town_rci::/town_rci/pace.tl" as TownPace
local roads = ug_require "danielschaffer_town_rci::/town_rci/roads.tl" as TownRoads
local score = ug_require "danielschaffer_town_rci::/town_rci/site_score.tl" as TownSiteScore
local needs = ug_require "danielschaffer_town_rci::/town_rci/site_needs.tl" as TownSiteNeeds
local steering = ug_require "danielschaffer_town_rci::/town_rci/type_steering.tl" as TownTypeSteering
local reader = ug_require "danielschaffer_town_rci::/town_rci/transport_reader.tl" as TownTransportReader
local gstate = ug_require "danielschaffer_town_rci::/town_rci/growth_state.tl" as TownControlStateLogic
local glog = ug_require "danielschaffer_town_rci::/town_rci/growth_log.tl" as TownControlLog
local demand = ug_require "danielschaffer_town_rci::/town_rci/demand.tl" as TownRciDemand
local entity_util = ug_require "::/scripts/entity_util.tl" as EntityUtil
local town_util = ug_require "::/game_mechanics/towns/town_util.tl" as TownUtil
local town_cargo_util = ug_require "::/game_mechanics/towns/town_cargo_util.tl" as TownCargoUtil

local MOD_ID <const> = "danielschaffer_town_rci"
local STATE_VERSION <const> = 1
local VANILLA_GAME_SCRIPT <const> = "::/game_mechanics/towns/town_cargo.gs"

-- Caches only: game scripts run in several Lua states, so durable data lives in the script state.
local nextStepMs : number = 0
local stopped = false
local subscribed = false
local sessionStarted = false
local tierByCargo : {integer : integer} = {}
local reported : {string : boolean} = {}
local ticks = 0
local buildingSites : {integer : TownBuildingSite} = {}   -- position and type per building, read once (neither changes)
local supplyRead : {integer : SupplyRead} = {}   -- per town: what was read about its industry, refreshed once a game week
local usageFromMs : number = nil   -- no stop readings before this game time (a minute after the first step of this copy)

local record SupplyRead
  readMs : number
  needed : {integer : boolean}      -- cargo types the town's industry needs
  supplied : {integer : boolean}    -- per industry building: it is consuming (consumeFrequency above 0)
end

local function say(text : string)
  print(text)
end

-- Logs a problem once per session and cause.
local function problem(cause : string, text : string)
  if reported[cause] then return end
  reported[cause] = true
  say(glog.problem(text))
end

local function freshState() : TownControlState
  return gstate.fresh(STATE_VERSION)
end

local function townOf(e : Engine.Entity) : Engine.Component.Town
  return api.engine.getComponent(e, api.type.ComponentType.TOWN) as Engine.Component.Town
end

local function gameTimeMs() : number
  return (api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME) as Engine.Component.GameTime).gameTime
end

local function dayMs() : number
  return api.util.getDefaultDayDuration()
end

local function readOption() : boolean
  local params = api.engine.config.getModParams()
  local mine = params[MOD_ID]
  local raw : any = mine and (mine as {string : any})[option.KEY] or nil
  if not reported["option-read"] then
    reported["option-read"] = true
    say(string.format("%s option %s = %s (%s)", glog.PREFIX, option.KEY, tostring(raw), type(raw)))
  end
  if raw == nil then problem("option-missing", "mod option " .. option.KEY .. " not found in the mod params; treated as off") end
  return option.isOn(raw)
end

-- The base experience record of a town, or nil when the base growth script has none yet.
-- Same lookup as town_cargo_util.getTownCargoState (town_cargo_util.tl:62-77), which cannot say "absent".
local function vanillaTownData(e : Engine.Entity) : TownsGrowthState.TownData
  local scriptEntity = api.engine.system.gameScriptSystem.getEntityForGameScript(VANILLA_GAME_SCRIPT)
  local comp = api.engine.getComponent(scriptEntity, api.type.ComponentType.GAME_SCRIPT) as Engine.Component.GameScript<TownsGrowthState>
  local native = comp.state_native
  if native then
    local found = native:findPath({"townState", e}) as NativeLuaTable
    if found then return found:asTable() as TownsGrowthState.TownData end
    return nil
  end
  local st = comp.state
  return st and st.townState and st.townState[e] or nil
end

local function clamp(x : number, lo : number, hi : number) : number
  return math.max(lo, math.min(hi, x))
end

-- Usage per land use, as the base script works it out (town_growth.script.tl:377-413).
local function townUsage(e : Engine.Entity) : {number}
  local lineUsage = api.engine.util.town.getTownLineUsage(e)
  local demands = town_util.getCargoSupplyDemands(e)
  local function ratio(list : {CargoTypeSupplyDemand}) : number, number
    local supply : number = 0
    local need : number = 0
    if list then
      for _, d in ipairs(list) do supply = supply + d.supply; need = need + d.demand end
    end
    return supply, need
  end
  local rs, rd = ratio(demands.residential)
  local cs, cd = ratio(demands.commercial)
  local is, id = ratio(demands.industrial)
  local residential = clamp(lineUsage * town_util.LineUsageRatingMultiplier, 0, 1)
  if rd > 0 then residential = (residential + clamp(rs / rd, 0, 1)) / 2 end
  return {
    residential,
    cd > 0 and clamp(cs / cd, 0, 1) or 0,
    id > 0 and clamp(is / id, 0, 1) or 0,
  }
end

local function sendDevelopment(e : Engine.Entity, active : boolean)
  api.cmd.sendCommand(api.cmd.makeTownSetDevelopmentActiveCmd(e, active))
end

local function sendExperience(e : Engine.Entity, amount : integer)
  api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd("", "Towns", "_debugAddExperience", { entity = e, amount = amount } as table))
end

local function copyNumbers(values : {number}) : {number}
  local out : {number} = {}
  for i = 1, 3 do out[i] = values[i] end
  return out
end

local function currentLandUse(town : Engine.Component.Town) : {number}
  local out : {number} = {}
  for i = 1, 3 do out[i] = town.initialLandUseCapacities[i] * town.sizeFactors[i] end
  return out
end

-- Gives one town its own development back. The town stays in the list until development is on again, so a failure
-- before that leaves it recorded and the next give-back tries again. Experience still held is passed on first and
-- zeroed before it is sent (the caller saves the state), so it is sent at most once.
local function giveBack(s : TownControlState, e : Engine.Entity)
  local entry = s.towns[e]
  if entry == nil then return end
  if not api.engine.entityExists(e) then s.towns[e] = nil; return end
  local pending = entry.xpPending
  local amount = gstate.giveBackExperience(pending, s.topUpBroken, vanillaTownData(e) ~= nil)
  entry.xpPending = 0
  if amount > 0 then
    -- A send that throws did not arrive: put the amount back so the retry sends it (zeroed first, so it is never sent twice).
    local sent, err = pcall(function() : string sendExperience(e, amount); return "" end)
    if not sent then entry.xpPending = pending; error(err, 0) end
  end
  -- Always sent: a switch-off queued earlier in the same step may not have applied yet, and "on" is harmless for a town that is on.
  sendDevelopment(e, true)
  s.towns[e] = nil
  -- The game reset the initial capacities to what is built while the town was ours; vanilla would aim at that x the
  -- level factor. Set them back so that initial x sizeFactors is what stands. Sent after "on" so that, if switching
  -- development on resets them again, ours wins. Development is already back on, so a failure here only costs this.
  local town = townOf(e)
  local built = demand.totals(api.engine.util.town.computeActualTownBuildingCapacityPerType(e))
  api.cmd.sendCommand(api.cmd.makeTownSetInitialLandUseCapacitiesCmd(e, gstate.giveBackInitial(built as {number}, town.sizeFactors as {number}, entry.initial)))
end

local function giveAllBack(s : TownControlState, why : string)
  local list : {Engine.Entity} = {}
  for e, _ in pairs(s.towns) do list[#list + 1] = e end
  local done, failed = gstate.giveEachBack(list, function(e : Engine.Entity) giveBack(s, e) end)
  -- Logging must not throw past here: the caller saves the state right after, and a skipped save could let a later give-back send experience again.
  pcall(function() : string
    for _, f in ipairs(failed) do
      say(glog.problem(string.format("giving town %s its development back failed (%s): %s", tostring(f[1]), why, f[2])))
    end
    if #done > 0 then say(string.format("%s RESTORED %d towns (%s)", glog.PREFIX, #done, why)) end
    return ""
  end)
end

-- Sets the town's initial capacities so that the game's own target (initial x sizeFactors) is the mod's. The first
-- makeTownDevelopAtCmd, and each one after it, resets them to what is built (seen in game), so this is queued after every
-- call and again at the start of each visit. sizeFactors stay frozen while development is off, so dividing by them is stable.
local function restoreInitial(e : Engine.Entity, wanted : {number}, sizeFactors : {number})
  api.cmd.sendCommand(api.cmd.makeTownSetInitialLandUseCapacitiesCmd(e, gstate.initialFor(wanted, sizeFactors)))
end

-- ---- roads -----------------------------------------------------------------------------------------------------

local record StepContext
  now : number
  towns : {Engine.Entity : Engine.Component.Town}
  buildings : {Engine.Entity : {Engine.Entity}}
  node2edges : {Engine.Entity : {Engine.Entity}}
  world : {number}
end

local function streetEdgesNear(x : number, y : number, radius : number, into : {integer}, seen : {integer : boolean})
  local found = api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(x, y), radius, api.type.ComponentType.BASE_EDGE)
  for _, edge in ipairs(found) do
    local id = edge as integer
    if not seen[id] and api.engine.getComponent(edge, api.type.ComponentType.BASE_EDGE_STREET) ~= nil then
      seen[id] = true
      into[#into + 1] = id
    end
  end
end

-- Where a building is and its type (1..3), read from the engine the first time it is seen; nil when it cannot be read.
-- PERSON_CAPACITY.type is 0..2 (homes, shops, industry), the per-type arrays 1..3.
local function siteOfBuilding(b : Engine.Entity) : TownBuildingSite
  local known = buildingSites[b as integer]
  if known then return known end
  local at = entity_util.getPosition(b)
  local building = api.engine.getComponent(b, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
  local capacity = building and api.engine.getComponent(building.personCapacity, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
  if at == nil or capacity == nil then return nil end
  local site : TownBuildingSite = { x = at.x, y = at.y, type = (capacity.type as integer) + 1 }
  buildingSites[b as integer] = site
  return site
end

-- The segments a town may be asked to build along: those near its own buildings (a sample, taken in turn) and its
-- centre, then the connected segments from those, so a new empty road is found. Locked roads are not targets.
local function candidateEdges(ctx : StepContext, e : Engine.Entity, entry : TownControlEntry) : {integer}
  local seeds : {integer} = {}
  local seen : {integer : boolean} = {}
  local list = ctx.buildings[e] or {}
  local picks, cursor = pace.pickBatch(#list, entry.seedCursor, config.SEED_BUILDINGS)
  entry.seedCursor = cursor
  for _, index in ipairs(picks) do
    local at = siteOfBuilding(list[index])
    if at ~= nil then streetEdgesNear(at.x, at.y, config.NEAR_BUILDING_RADIUS, seeds, seen) end
  end
  local centre = entity_util.getPosition(e)
  if centre ~= nil then streetEdgesNear(centre.x, centre.y, config.CENTRE_RADIUS, seeds, seen) end

  local function neighbours(id : integer) : {integer}
    local edge = id as Engine.Entity
    local base = api.engine.getComponent(edge, api.type.ComponentType.BASE_EDGE) as Engine.Component.BaseEdge
    local out : {integer} = {}
    if base == nil then return out end
    for _, node in ipairs({ base.node0, base.node1 }) do
      for _, other in ipairs(ctx.node2edges[node] or {}) do
        if (other as integer) ~= id then out[#out + 1] = other as integer end
      end
    end
    return out
  end
  local function usable(id : integer) : boolean
    local base = api.engine.getComponent(id as Engine.Entity, api.type.ComponentType.BASE_EDGE) as Engine.Component.BaseEdge
    return base ~= nil and not base.roadDevelopmentLocked
  end
  return roads.collect(seeds, neighbours, usable, config.MAX_HOPS, config.MAX_CANDIDATES)
end

local function edgeMidpoint(id : integer) : Vec2f
  local base = api.engine.getComponent(id as Engine.Entity, api.type.ComponentType.BASE_EDGE) as Engine.Component.BaseEdge
  if base == nil then return nil end
  return api.type.Vec2f.new((base.position0.x + base.position1.x) / 2, (base.position0.y + base.position1.y) / 2)
end

-- ---- TEST BUILD (location-needs-test): TLOC log lines. Not in the PR. ----
-- The noise sensitivity the scoring uses is overridden here, so the noise effect shows whatever the save's setting is.
local TEST_NOISE_SENSITIVITY <const> = 1
local clock : function() : number = (os ~= nil and os.clock) or function() : number return 0 end
local requestNo : integer = 0
local record Pending
  no : integer
  kind : integer
  sub : string
  x : number
  y : number
end
local record Trace
  no : integer
  kind : integer
  sub : string
  pool : integer
  lines : {string}
  readMs : number
end
local lastVisit : {integer : {Pending}} = {}          -- per town: the requests of its last visit
local knownBuildings : {integer : {integer : boolean}} = {}

local function f(v : number) : string return string.format("%.3f", v or 0) end

-- What the town's industry needs and which of its industry buildings is being supplied (consuming), read once per game
-- week per town. Industry consumes only in the cargo catchment of a station with a working freight line, so a building
-- that consumes shows that freight reaches it.
local function readSupply(ctx : StepContext, e : Engine.Entity, buildings : {Engine.Entity}) : SupplyRead
  local known = supplyRead[e as integer]
  if known ~= nil and ctx.now - known.readMs < config.SUPPLY_REFRESH_DAYS * dayMs() then return known end
  local read : SupplyRead = { readMs = ctx.now, needed = {}, supplied = {} }
  for _, d in ipairs(town_util.getCargoSupplyDemands(e).industrial) do
    if d.demand > 0 then read.needed[d.cargoTypeId as integer] = true end
  end
  local input = api.type.enum.StockListType.InputStock
  for _, b in ipairs(buildings) do
    local site = siteOfBuilding(b)
    if site ~= nil and site.type == 3 then
      local list = api.engine.getComponent(b, api.type.ComponentType.STOCK_LIST) as Engine.Component.StockList
      local frequency : number = 0
      if list ~= nil then
        for i, stock in ipairs(list.stocks) do
          if stock.type == input then frequency = frequency + list.stockDatas[i].consumeFrequency end
        end
      end
      read.supplied[b as integer] = frequency > 0
    end
  end
  supplyRead[e as integer] = read
  return read
end

-- TEST: a segment's car lanes, for the log: the highest posted limit, the lowest curve limit, the lowest current speed
-- (all metres per second) and the lowest flow (current speed over min of the two limits).
local function roadReading(edge : Engine.Entity) : string
  local network = api.engine.getComponent(edge, api.type.ComponentType.TRANSPORT_NETWORK) as Engine.Component.TransportNetwork
  local car = api.type["enum"].TransportMode.CAR
  local posted, curve, speed, flow = 0.0, math.huge, math.huge, math.huge
  for _, lane in ipairs(network.edges) do
    local limit = math.min(lane.speedLimit, lane.curveSpeedLimit)
    if lane.transportModes[car] and limit > 0 then
      posted, curve = math.max(posted, lane.speedLimit), math.min(curve, lane.curveSpeedLimit)
      speed, flow = math.min(speed, lane.curSpeed), math.min(flow, lane.curSpeed / limit)
    end
  end
  if posted == 0 then return "limit=- curveLimit=- speed=- flow=-" end
  return string.format("limit=%.2f curveLimit=%.2f speed=%.2f flow=%.2f", posted, curve, speed, flow)
end

-- Average noise (power; the rank is all that is used) at a point, as the game's noise overlay and building window show it.
local function noiseAt(at : Vec2f) : number
  return api.engine.system.emissionGridSystem.getInterpolatedEmission(at, true, api.type.EmissionGrid.Type.Noise)
end

-- Which of the candidate segments to build on: `wanted` of them. For each call a type is drawn by how far it is below its
-- target (type_steering.tl) and then a sub-type of it by share (growth_config.tl, SUB_TYPES); only segments whose nearest building
-- of the town is of that type are drawn from, by the odds the sub-type gives them (site_needs.tl): closeness to the town centre, a
-- stop with room, free-flowing roads (scaled by the town's Traffic Sensitivity) and what the sub-type wants besides. Every segment keeps some
-- chance. What a want needs is read for the candidates only when a sub-type with that want is drawn, and once per request.
-- Returns the picks (index into `candidates`, type, whether it was aimed at a type).
local function chooseSites(ctx : StepContext, s : TownControlState, e : Engine.Entity, candidates : {integer}, wanted : integer, buildings : {Engine.Entity}, shortfall : {number}) : {TownPick}
  local started = clock()
  say(string.format("TLOC visit town=%d name=%s candidates=%d wanted=%d buildings=%d shortfall=%s,%s,%s noiseSensitivity=%s (overridden; the save has %s)",
    e as integer, api.engine.util.getEntityName(e), #candidates, wanted, #buildings, f(shortfall[1]), f(shortfall[2]), f(shortfall[3]),
    f(TEST_NOISE_SENSITIVITY), f(town_util.getRatingSensitivity(town_util.externalGetTownState(e), "noise"))))
  local centre = entity_util.getPosition(e)
  local stops : {TownStopRecord} = {}
  for _, rec in pairs(s.stops) do stops[#stops + 1] = rec end
  local townState = town_util.externalGetTownState(e)
  local params : TownNeedsParams = {
    roadBonus = score.roadBonus(config.ROAD_BONUS, town_util.getRatingSensitivity(townState, "traffic_congestion"), config.ROAD_SENSITIVITY_CAP),
    shopsFull = config.NEAR_SHOPS_FULL, homesFull = config.NEAR_HOMES_FULL,
    noiseSensitivity = TEST_NOISE_SENSITIVITY, noiseCap = config.NOISE_CAP,
  }
  local points : {Vec2f} = {}
  local base : {TownSiteValues} = {}
  for i, id in ipairs(candidates) do
    local at = edgeMidpoint(id)
    points[i] = at
    local distance = math.sqrt((at.x - centre.x) ^ 2 + (at.y - centre.y) ^ 2)
    local ratio, speed = reader.roadRatio(id as Engine.Entity)
    base[i] = {
      closeness = score.closeness(distance, config.CLOSENESS_HALF_METRES),
      stop = score.bestStop(at.x, at.y, stops, config.STOP_RANGE_METRES, config.NO_ROOM_FACTOR),
      road = score.roadValue(ratio, config.FREE_FLOW_RATIO),
      fastRoad = score.roadValue(speed, config.FREE_FLOW_RATIO * config.FAST_ROAD_LIMIT),
    }
  end
  local sites : {TownBuildingSite} = {}
  local siteBuildings : {Engine.Entity} = {}   -- the building of each entry of `sites`
  if shortfall[1] > 0 or shortfall[2] > 0 or shortfall[3] > 0 then
    for _, b in ipairs(buildings) do
      local site = siteOfBuilding(b)
      if site ~= nil then sites[#sites + 1] = site; siteBuildings[#sites] = b end
    end
  end

  -- Readings that wait for a sub-type that wants them, each kept for the rest of the request.
  local noise : {integer : number} = {}
  local near : {integer : {number}} = {}      -- per candidate: homes, shops within NEAR_METRES
  local supplyValue : {integer : number} = {}
  local freightStops : {TownStopRecord} = nil
  local function nearbyCounts(i : integer) : {number}
    if near[i] == nil then
      local homes, shops = 0, 0
      local limit = config.NEAR_METRES ^ 2
      for _, b in ipairs(sites) do
        if (b.x - points[i].x) ^ 2 + (b.y - points[i].y) ^ 2 <= limit then
          if b.type == 1 then homes = homes + 1 elseif b.type == 2 then shops = shops + 1 end
        end
      end
      near[i] = { homes, shops }
    end
    return near[i]
  end
  -- 1 when the industry nearest to the site is being supplied or a freight station in reach carries what the town's industry needs.
  local function supplied(i : integer) : number
    if supplyValue[i] == nil then
      local read = readSupply(ctx, e, buildings)
      if freightStops == nil then
        freightStops = {}
        for _, rec in ipairs(stops) do
          for cargo, _ in pairs(rec.carries or {}) do
            if read.needed[cargo] then freightStops[#freightStops + 1] = rec; break end
          end
        end
      end
      local value = 0
      for _, rec in ipairs(freightStops) do
        if (rec.x - points[i].x) ^ 2 + (rec.y - points[i].y) ^ 2 <= config.FREIGHT_RANGE_METRES ^ 2 then value = 1; break end
      end
      if value == 0 then
        local best : number = math.huge
        for k, b in ipairs(sites) do
          local d = (b.x - points[i].x) ^ 2 + (b.y - points[i].y) ^ 2
          if b.type == 3 and d < best then best = d; value = read.supplied[siteBuildings[k] as integer] and 1 or 0 end
        end
      end
      supplyValue[i] = value
    end
    return supplyValue[i]
  end

  local traces : {Trace} = {}
  local function weigh(kind : integer, pool : {integer}) : function(integer) : number
    local sub = config.FALLBACK_SUB_TYPE
    if kind > 0 then sub = needs.drawSubType(config.SUB_TYPES, kind, #sites, config.TOWN_SMALL_BUILDINGS, config.TOWN_LARGE_BUILDINGS, math.random) end
    local wants = sub.wants
    local ranks : {integer : number} = {}
    if wants.quiet then
      -- Ranked among all candidates, not only the pool: "quieter than the town's other sites".
      local all : {integer} = {}
      for i = 1, #points do
        all[i] = i
        if noise[i] == nil then noise[i] = noiseAt(points[i]) end
      end
      ranks = needs.ranks(noise, all)
    end
    local values : {integer : TownSiteValues} = {}
    for _, i in ipairs(pool) do
      local v : TownSiteValues = { closeness = base[i].closeness, stop = base[i].stop, road = base[i].road, fastRoad = base[i].fastRoad }
      if wants.quiet then v.noiseRank = ranks[i] end
      if wants.shops or wants.homesNotShops then
        local counts = nearbyCounts(i)
        v.homes, v.shops = counts[1], counts[2]
      end
      if wants.supply then v.supply = supplied(i) end
      values[i] = v
    end
    -- TEST: read everything for every candidate of the pool, for the log, whatever the sub-type wants.
    local t0 = clock()
    requestNo = requestNo + 1
    local rec : {string} = {}
    local rankAll : {integer : number} = {}
    local every : {integer} = {}
    for i = 1, #points do
      every[i] = i
      if noise[i] == nil then noise[i] = noiseAt(points[i]) end
    end
    rankAll = needs.ranks(noise, every)
    for _, i in ipairs(pool) do
      local counts = nearbyCounts(i)
      local sup = supplied(i)
      local full : TownSiteValues = { closeness = base[i].closeness, stop = base[i].stop, road = base[i].road,
        fastRoad = base[i].fastRoad, noiseRank = rankAll[i], homes = counts[1], shops = counts[2], supply = sup }
      local fa = needs.factors(sub, full, params)
      local db = api.util.powerToDecibel(noise[i] > 0 and noise[i] or 0)
      local dist = math.sqrt((points[i].x - centre.x) ^ 2 + (points[i].y - centre.y) ^ 2)
      rec[#rec + 1] = string.format("TLOC cand req=%d i=%d x=%.0f y=%.0f dist=%.0f noise=%s noiseDb=%s noiseRank=%s stop=%s road=%s fastRoad=%s %s shops=%d homes=%d supply=%d | pull=%s stopF=%s roadF=%s shopsF=%s homesF=%s quietF=%s supplyF=%s odds=%s",
        requestNo, i, points[i].x, points[i].y, dist, string.format("%.3g", noise[i]), f(db), f(rankAll[i]), f(base[i].stop), f(base[i].road), f(base[i].fastRoad), roadReading(candidates[i] as Engine.Entity), counts[2], counts[1], sup,
        f(fa.pull), f(fa.stop), f(fa.road), f(fa.shops), f(fa.homes), f(fa.quiet), f(fa.supply), f(needs.odds(sub, values[i], params)))
    end
    traces[#traces + 1] = { no = requestNo, kind = kind, sub = sub.name, pool = #pool, lines = rec, readMs = (clock() - t0) * 1000 }
    return function(i : integer) : number return needs.odds(sub, values[i], params) end
  end
  local picks = steering.choose(steering.nearestTypes(points, sites), shortfall, wanted, math.random, weigh)
  local requests : {Pending} = {}
  for k, pick in ipairs(picks) do
    local t = traces[k]
    say(string.format("TLOC request req=%d type=%d sub=%s steered=%s pool=%d chosen=%d x=%.0f y=%.0f (reading the candidates for this log took %.1f ms)",
      t.no, pick.type, t.sub, tostring(pick.steered), t.pool, pick.site, points[pick.site].x, points[pick.site].y, t.readMs))
    for _, line in ipairs(t.lines) do
      local mark = line:find(" i=" .. pick.site .. " ", 1, true) and " CHOSEN" or ""
      say(line .. mark)
    end
    requests[#requests + 1] = { no = t.no, kind = pick.type, sub = t.sub, x = points[pick.site].x, y = points[pick.site].y }
  end
  lastVisit[e as integer] = requests
  say(string.format("TLOC visit-done town=%d requests=%d took %.1f ms", e as integer, #picks, (clock() - started) * 1000))
  return picks
end

-- ---- experience ------------------------------------------------------------------------------------------------

-- Passes on the experience worked out since the last visit, after checking that the last pass-on arrived.
-- If the base script does not take the event, logs once and stops passing experience on: the mod then keeps
-- growing toward the last target it worked out.
local function flushExperience(s : TownControlState, e : Engine.Entity, entry : TownControlEntry, vanilla : TownsGrowthState.TownData)
  if s.topUpBroken then entry.xpPending = 0; return end
  if entry.xpExpected ~= nil then
    local misses, broken = xp.checkTopUp(entry.xpExpected, vanilla.experience, entry.xpMisses or 0, config.TOP_UP_MISS_LIMIT)
    entry.xpMisses = misses
    if broken then
      s.topUpBroken = true
      entry.xpPending = 0
      problem("topup", "passing experience on does not work (the Towns event _debugAddExperience was not applied); towns keep growing toward their last target")
      return
    end
  end
  entry.xpExpected = nil
  if entry.xpPending >= 1 then
    local ok, err = pcall(function() : string sendExperience(e, entry.xpPending); return "" end)
    if not ok then
      -- The experience stays held, so the next visit (or a give-back) sends it; a failed send is not a missed top-up.
      problem("topup", "passing experience on failed: " .. tostring(err))
      return
    end
    entry.xpExpected = vanilla.experience + entry.xpPending
    entry.xpPending = 0
  end
end

local function addExperience(entry : TownControlEntry, e : Engine.Entity, amount : number, tier : integer)
  local raw = xp.rawXp(amount, tier)
  local whole, carry = xp.accrue(entry.xpCarry or 0, raw, town_util.getXpFactor(e))
  entry.xpCarry = carry
  entry.xpPending = (entry.xpPending or 0) + whole
end

-- ---- one visit -------------------------------------------------------------------------------------------------

local function visit(s : TownControlState, ctx : StepContext, e : Engine.Entity, entry : TownControlEntry)
  local town = ctx.towns[e]
  local vanilla = vanillaTownData(e)
  if vanilla == nil then return end   -- the base script has not seen this town yet; try again next step
  entry.lastMs = ctx.now
  if entry.landUse == nil then entry.landUse = currentLandUse(town) end   -- an entry rebuilt by migrate

  local buildingList = ctx.buildings[e] or {}
  local buildingsNow = #buildingList

  -- TEST: which buildings are new since the last visit, matched to the requests of that visit by nearest point.
  do
    local known = knownBuildings[e as integer]
    local now : {integer : boolean} = {}
    local fresh : {Engine.Entity} = {}
    for _, b in ipairs(buildingList) do
      now[b as integer] = true
      if known ~= nil and not known[b as integer] then fresh[#fresh + 1] = b end
    end
    local asked = lastVisit[e as integer]
    if known ~= nil and asked ~= nil then
      say(string.format("TLOC result town=%d requests=%d newBuildings=%d", e as integer, #asked, #fresh))
      local centre = entity_util.getPosition(e)
      local used : {integer : boolean} = {}
      for _, b in ipairs(fresh) do
        local site = siteOfBuilding(b)
        if site ~= nil then
          local best, bestD = nil as Pending, math.huge
          for _, r in ipairs(asked) do
            local d = math.sqrt((r.x - site.x) ^ 2 + (r.y - site.y) ^ 2)
            if not used[r.no] and d < bestD then best, bestD = r, d end
          end
          if best ~= nil then used[best.no] = true end
          say(string.format("TLOC built building=%d type=%d x=%.0f y=%.0f nearestRequest=%s (asked type %s, sub %s) %.0f m away, %.0f m from the centre",
            b as integer, site.type, site.x, site.y, best and tostring(best.no) or "none", best and tostring(best.kind) or "-", best and best.sub or "-", bestD == math.huge and -1 or bestD, math.sqrt((site.x - centre.x) ^ 2 + (site.y - centre.y) ^ 2)))
        end
      end
      for _, r in ipairs(asked) do
        if not used[r.no] then say(string.format("TLOC nobuilding req=%d type=%d sub=%s x=%.0f y=%.0f", r.no, r.kind, r.sub, r.x, r.y)) end
      end
    end
    knownBuildings[e as integer] = now
    lastVisit[e as integer] = nil
  end

  -- Did the last calls add buildings?
  if (entry.pendingCalls or 0) > 0 then
    local added, wasted = pace.settle(entry.pendingCalls, entry.buildingsAtCall, buildingsNow)
    entry.added = entry.added + added
    entry.empty = entry.empty + wasted
    entry.streak = pace.nextStreak(entry.streak, entry.pendingCalls, added)
    entry.pendingCalls = 0
  end

  flushExperience(s, e, entry, vanilla)

  -- Where the base script would aim now.
  local fake : TownsGrowthState = { townState = { [e] = vanilla } }
  local factor = town_cargo_util.getGrowthFactor(e, fake)
  if entry.initial == nil then
    -- Saved before the initial capacities were kept: the live ones were reset to what is built, so divide out the size factors.
    entry.initial = gstate.estimateInitial(town.initialLandUseCapacities as {number}, town.sizeFactors as {number})
    entry.initialEstimated = true
  end
  local due, newSum = target.growthDue(entry.initial, entry.landUse, factor)
  if due then
    local minWeight = api.res.getBaseConfig().economy.townDevelopment.townGrowthMinDistrictFraction
    local grown = target.step(entry.landUse, townUsage(e), ctx.world, minWeight, newSum)
    if grown then
      for i = 1, 3 do ctx.world[i] = ctx.world[i] + grown[i] - entry.landUse[i] end
      entry.landUse = grown
    end
  end

  -- Build while below it.
  local built = demand.totals(api.engine.util.town.computeActualTownBuildingCapacityPerType(e))
  local wanted = pace.callsNeeded(built as {number}, entry.landUse, buildingsNow, config.FALLBACK_BUILDING_CAPACITY,
    config.SPEED_MULTIPLIER, config.MAX_CALLS_PER_VISIT)
  -- The game's own target (and the town label) follow the mod's target, not what was built last.
  restoreInitial(e, entry.landUse, town.sizeFactors as {number})
  if not reported["tloc-first"] then
    reported["tloc-first"] = true
    say(string.format("TLOC first-visit town=%d wanted=%d buildings=%d", e as integer, wanted, buildingsNow))
  end
  if wanted <= 0 then return end

  local candidates = candidateEdges(ctx, e, entry)
  local made = 0
  local picks = chooseSites(ctx, s, e, candidates, wanted, buildingList, steering.shortfalls(entry.landUse, built as {number}))
  for _, pick in ipairs(picks) do
    local at = edgeMidpoint(candidates[pick.site])
    if at ~= nil then
      if pick.steered then entry.steered = entry.steered + 1 else entry.unsteered = entry.unsteered + 1 end
      api.cmd.sendCommand(api.cmd.makeTownDevelopAtCmd(at, config.DEVELOP_STREETS, config.UPGRADE_BUILDINGS))
      restoreInitial(e, entry.landUse, town.sizeFactors as {number})   -- each call resets the initial to what is built
      made = made + 1
    end
  end
  if made == 0 then
    -- It wants to grow and there is no road to build along: the signal for a later "needs more road" alert.
    entry.noRoad = entry.noRoad + 1
    entry.streak = entry.streak + 1
    return
  end
  entry.calls = entry.calls + made
  entry.pendingCalls = made
  entry.buildingsAtCall = buildingsNow
end

local function summary(ctx : StepContext, e : Engine.Entity, entry : TownControlEntry)
  local vanilla = vanillaTownData(e)
  local util = api.engine.util.town
  local fake : TownsGrowthState = { townState = { [e] = vanilla } }
  say(glog.summaryLine({
    date = api.util.formatDate(api.engine.util.getCalendarDate(ctx.now), api.type.enum.DateFormat.SHORT),
    name = api.engine.util.getEntityName(e),
    xp = vanilla and vanilla.experience or 0,
    level = vanilla and vanilla.level or 0,
    factor = vanilla and town_cargo_util.getGrowthFactor(e, fake) or 0,
    target = entry.landUse,
    built = demand.totals(util.computeActualTownBuildingCapacityPerType(e)) as {number},
    engineTarget = demand.totals(util.computeWeightedTargetTownBuildingCapacityPerType(e)) as {number},
    buildings = #(api.engine.system.townBuildingSystem.getTown2BuildingMap()[e] or {}),
    calls = entry.calls, added = entry.added, empty = entry.empty, streak = entry.streak,
    steered = entry.steered, unsteered = entry.unsteered, speed = config.SPEED_MULTIPLIER,
  }))
  entry.lastLogMs = ctx.now
end

-- ---- one step --------------------------------------------------------------------------------------------------

local function listTowns() : {Engine.Entity : Engine.Component.Town}
  local towns : {Engine.Entity : Engine.Component.Town} = {}
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    towns[e] = townOf(e)
  end, api.type.ComponentType.TOWN)
  return towns
end

local function runStep(state : GameScriptState<TownControlState>, now : number)
  local s = state:get()
  s = gstate.migrate(s, STATE_VERSION)
  if not sessionStarted then
    sessionStarted = true
    gstate.startSession(s)
  end

  if not readOption() then
    giveAllBack(s, "option is off")
    state:set(s)
    return
  end

  local towns = listTowns()
  local stepMs = config.STEP_DAYS * dayMs()

  -- Towns that were removed, or whose development someone else switched back on.
  local gone : {Engine.Entity} = {}
  for e, entry in pairs(s.towns) do
    local town = towns[e]
    if town == nil then
      gone[#gone + 1] = e
    elseif town.developmentActive then
      if entry.confirmedOff then
        gone[#gone + 1] = e
      elseif now - entry.takenAtMs > 4 * stepMs then
        problem("stayed-on", "development did not switch off for a town; taking it again")
        gone[#gone + 1] = e
      end
    else
      entry.confirmedOff = true
    end
  end
  for _, e in ipairs(gone) do s.towns[e] = nil end

  -- New towns, and towns not yet taken over (this includes a controlled town whose development someone switched back
  -- on: it is taken again). A town whose development is off and that is not in the list is left alone.
  -- The state is saved before the commands go out, so a failure later can still give these towns back.
  local taken : {Engine.Entity} = {}
  local count, leftOff = 0, 0
  for e, town in pairs(towns) do
    count = count + 1
    if s.towns[e] == nil and not town.developmentActive then leftOff = leftOff + 1 end
    -- TEST BUILD: towns that are off and not in the list are taken too. The test save lost the list (see docs/town-rci).
    if s.towns[e] == nil then
      s.towns[e] = {
        initial = copyNumbers(town.initialLandUseCapacities as {number}), landUse = currentLandUse(town), takenAtMs = now, confirmedOff = false,
        xpPending = 0, xpCarry = 0, xpMisses = 0, seedCursor = 0, pendingCalls = 0, buildingsAtCall = 0,
        calls = 0, added = 0, empty = 0, streak = 0, noRoad = 0, lastLogMs = now, steered = 0, unsteered = 0,
      }
      taken[#taken + 1] = e
    end
  end
  if not reported["tloc-start"] then
    reported["tloc-start"] = true
    say(string.format("TLOC start towns=%d off-not-listed=%d (this test build takes those over) taken=%d", count, leftOff, #taken))
  end
  if #taken > 0 then
    state:set(s)
    for _, e in ipairs(taken) do sendDevelopment(e, false) end
  end

  -- Stop usage, sampled by whichever copy of the script finds it due (the gate is in the saved state).
  usageFromMs = usageFromMs or now + config.USAGE_SKIP_MS
  if now >= usageFromMs and now - s.usageMs >= config.USAGE_SAMPLE_MS then
    local controlled : {Engine.Entity} = {}
    for e, entry in pairs(s.towns) do
      if entry.confirmedOff then controlled[#controlled + 1] = e end
    end
    if #controlled > 0 then
      table.sort(controlled, function(a : Engine.Entity, b : Engine.Entity) : boolean return (a as integer) < (b as integer) end)
      s.usageMs = now
      state:set(s)
      local all : {Engine.Entity} = {}
      for e, _ in pairs(towns) do all[#all + 1] = e end
      -- A failed reading must not give the towns back: the sites are then chosen with what was saved.
      local ok, err = pcall(function() : string reader.sample(s, now, controlled, all); return "" end)
      if not ok then problem("usage", "reading stop usage failed: " .. tostring(err)) end
    end
  end

  -- Experience from per-tick growth (the base value is 0, so normally nothing).
  if town_cargo_util.growthPerTick > 0 and ticks > 0 then
    gstate.saveOnError(s, function(saved : TownControlState) state:set(saved) end, function()
      for e, entry in pairs(s.towns) do
        if entry.confirmedOff then addExperience(entry, e, town_cargo_util.growthPerTick * ticks, 0) end
      end
    end)
  end
  ticks = 0

  -- The towns due for a visit.
  local visits : {TownPace.Visit} = {}
  for e, entry in pairs(s.towns) do
    if entry.confirmedOff then visits[#visits + 1] = { id = e as integer, lastMs = entry.lastMs } end
  end
  local due = pace.pickDue(visits, now, config.VISIT_DAYS * dayMs(), config.MAX_TOWNS_PER_STEP)

  local ctx : StepContext = {
    now = now, towns = towns, buildings = {}, node2edges = {}, world = {0, 0, 0},
  }
  if #due > 0 then
    -- Whole-world maps, fetched only when a town is visited.
    ctx.buildings = api.engine.system.townBuildingSystem.getTown2BuildingMap()
    ctx.node2edges = api.engine.system.streetSystem.getNode2StreetEdgeMap()
    for e, town in pairs(towns) do
      local lu = s.towns[e] and s.towns[e].landUse or currentLandUse(town)
      for i = 1, 3 do ctx.world[i] = ctx.world[i] + lu[i] end
    end
    gstate.saveOnError(s, function(saved : TownControlState) state:set(saved) end, function()
      for _, id in ipairs(due) do
        local e = id as Engine.Entity
        visit(s, ctx, e, s.towns[e])
      end
    end)
  end

  -- Saved before anything else can fail: experience the visits sent must not be sent again by a later give-back.
  state:set(s)

  -- A short summary per town now and then.
  for e, entry in pairs(s.towns) do
    if entry.confirmedOff and entry.landUse ~= nil and now - (entry.lastLogMs or 0) >= config.LOG_DAYS * dayMs() then summary(ctx, e, entry) end
  end
  state:set(s)
end

-- Something failed: log once, give every town back its development, and stay out of the way until the save is reloaded.
local function fail(state : GameScriptState<TownControlState>, err : any)
  stopped = true
  say(glog.problem("error, towns get their own development back: " .. tostring(err)))
  local ok, restoreErr = pcall(function() : string
    local s = gstate.migrate(state:get(), STATE_VERSION)
    giveAllBack(s, "after error")
    state:set(s)
    return ""
  end)
  if not ok then say(glog.problem("restoring development failed: " .. tostring(restoreErr))) end
end

local function subscribe(state : GameScriptState<TownControlState>)
  if subscribed then return end
  subscribed = true
  state:subscribeToEvent("OnCalcTicketPrice")
  state:subscribeToEvent("OnToArriveAtDestination")
  state:subscribeToEvent("addExperiencePercentage")
end

local ret : GameScript<TownControlState> = {
  update = function(_userParams : table, state : GameScriptState<TownControlState>, dt : number) : any
    if stopped then return end
    subscribe(state)
    if dt == 0.0 then return end
    ticks = ticks + 1
    local ok, err = pcall(function() : string
      local now = gameTimeMs()
      if now < nextStepMs then return "" end
      nextStepMs = now + config.STEP_DAYS * dayMs()
      runStep(state, now)
      return ""
    end)
    if not ok then fail(state, err) end
  end,

  -- Counts the experience the base script drops for towns with development off. Mirrors addExperience's own check:
  -- only a town whose development is off, and that this mod controls.
  handleEvent = function(_userParams : table, state : GameScriptState<TownControlState>, _src : string, id : string, name : string, param : any) : any
    if stopped then return nil end
    local relevant = (id == "TransportVehicleSystem" and name == "OnCalcTicketPrice")
      or (id == "SimPersonSystem" and name == "OnToArriveAtDestination")
      or (id == "Towns" and name == "addExperiencePercentage")
    if not relevant then return nil end
    local ok, err = pcall(function() : string
      local s = state:get()
      if s == nil or s.topUpBroken then return "" end
      local changed = false
      local function controlled(e : Engine.Entity) : TownControlEntry
        local entry = s.towns[e]
        if entry == nil or not entry.confirmedOff then return nil end
        if townOf(e).developmentActive then return nil end
        return entry
      end
      local growthConfig = api.res.genericRep.get(api.res.genericRep.find("::/game_mechanics/towns/town_growth_config.res")).data as TownGrowthConfig

      if name == "OnCalcTicketPrice" then
        for _, p in ipairs(param as {CalcTicketPriceCargoEvent}) do
          if p.stockListEntity >= 0 then
            local building = api.engine.getComponent(p.stockListEntity, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
            local entry = building and building.town >= 0 and controlled(building.town) or nil
            if entry then
              local simCargo = api.engine.getComponent(p.simEntity, api.type.ComponentType.SIM_CARGO) as Engine.Component.SimCargo
              -- The tier of a cargo type does not change during a session: looked up once per type.
              local tier = tierByCargo[simCargo.cargoType]
              if tier == nil then
                local cargoType = api.res.cargoTypeRep.get(simCargo.cargoType)
                local economy = api.res.economyRep.get(api.res.economyRep.find(api.res.getBaseConfig().economyId))
                local category = economy.cargoCategories[cargoType.category]
                tier = category and category.tier or -1
                tierByCargo[simCargo.cargoType] = tier
              end
              if tier >= 0 then
                addExperience(entry, building.town, growthConfig.expPerCargoItemToTown, tier)
                changed = true
              end
            end
          end
        end
      elseif name == "OnToArriveAtDestination" then
        local entities = (param as table).entities as {Engine.Entity}
        for _, entity in ipairs(entities) do
          local person = api.engine.getComponent(entity, api.type.ComponentType.SIM_PERSON) as Engine.Component.SimPerson
          if person.targetOrAtEntity >= 0 and person.lastMoveMode == api.type["enum"].MoveMode.LINES then
            local building = api.engine.getComponent(person.targetOrAtEntity, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
            local entry = building and building.town >= 0 and controlled(building.town) or nil
            if entry then
              local fromResidence = person.destinations[1] == person.targetOrAtEntity
              local fromEntity = fromResidence and person.destinations[(person.lastNonResType as integer) + 1] or person.destinations[1]
              local known = api.engine.entityExists(fromEntity)
              local from = known and api.engine.getComponent(fromEntity, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding or nil
              local sameTown = from ~= nil and from.town == building.town
              local neighbour = from ~= nil and not sameTown and api.engine.util.town.isNeighbourTown(from.town, building.town)
              local tier = xp.passengerTier(known, from ~= nil, sameTown, neighbour)
              if tier >= 0 then
                addExperience(entry, building.town, growthConfig.expPerPersonArriveAtTown, tier)
                changed = true
              end
            end
          end
        end
      else
        local p = param as {string : any}
        local townEntity = p.townEntity as Engine.Entity
        local entry = controlled(townEntity)
        local vanilla = entry and vanillaTownData(townEntity) or nil
        if entry and vanilla then
          local _, _, currentLevelExp, nextLevelExp = town_cargo_util.getLevelAndFraction(vanilla.experience)
          local amount = xp.percentageXp(currentLevelExp, nextLevelExp, p.amount as number)
          addExperience(entry, townEntity, amount, 0)
          changed = true
        end
      end
      if changed then state:set(s) end
      return ""
    end)
    if not ok then problem("event", "counting experience failed: " .. tostring(err)) end
    return nil
  end,
}

return ret
