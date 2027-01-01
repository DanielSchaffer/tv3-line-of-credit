-- ENGINE: town growth control. Switches each town's own development off and builds for it with
-- makeTownDevelopAtCmd(position, false, true), one building per call, so towns fill the roads that exist and add none.
-- Pure parts: town_target.tl (the size vanilla growth would aim for), xp.tl (experience the base script drops),
-- pace.tl, roads.tl. Settings: growth_config.tl; the on/off option is in mod.json "params" (growth_option.tl).
-- density.tl decides per call whether it may upgrade buildings.
-- Never sends makeTownUpdateSizeCmd (it adds streets). Log prefix: TGROW.
local config = ug_require "trexarming_urban_development::/urban_development/growth_config.tl" as TownControlConfig
local option = ug_require "trexarming_urban_development::/urban_development/growth_option.tl" as TownControlOption
local target = ug_require "trexarming_urban_development::/urban_development/town_target.tl" as TownTarget
local xp = ug_require "trexarming_urban_development::/urban_development/xp.tl" as TownXp
local pace = ug_require "trexarming_urban_development::/urban_development/pace.tl" as TownPace
local roads = ug_require "trexarming_urban_development::/urban_development/roads.tl" as TownRoads
local score = ug_require "trexarming_urban_development::/urban_development/site_score.tl" as TownSiteScore
local needs = ug_require "trexarming_urban_development::/urban_development/site_needs.tl" as TownSiteNeeds
local steering = ug_require "trexarming_urban_development::/urban_development/type_steering.tl" as TownTypeSteering
local districts = ug_require "trexarming_urban_development::/urban_development/districts.tl" as TownDistricts
local density = ug_require "trexarming_urban_development::/urban_development/density.tl" as TownDensity
local heldPlaces = ug_require "trexarming_urban_development::/urban_development/held_places.tl" as TownHeldPlaces
local roadLock = ug_require "trexarming_urban_development::/urban_development/road_lock.tl" as TownRoadLock
local districtSeeds = ug_require "trexarming_urban_development::/urban_development/district_seeds.tl" as TownDistrictSeeds
local reader = ug_require "trexarming_urban_development::/urban_development/transport_reader.tl" as TownTransportReader
local gstate = ug_require "trexarming_urban_development::/urban_development/growth_state.tl" as TownControlStateLogic
local glog = ug_require "trexarming_urban_development::/urban_development/growth_log.tl" as TownControlLog
local timing = ug_require "trexarming_urban_development::/urban_development/timing.tl" as TownTiming
local demand = ug_require "trexarming_urban_development::/urban_development/demand.tl" as TownRciDemand
local entity_util = ug_require "::/scripts/entity_util.tl" as EntityUtil
local town_util = ug_require "::/game_mechanics/towns/town_util.tl" as TownUtil
local town_cargo_util = ug_require "::/game_mechanics/towns/town_cargo_util.tl" as TownCargoUtil

local MOD_ID <const> = "trexarming_urban_development"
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
local buildingSites : {integer : TownBuildingSite} = {}   -- position and type per building, read once (only a seed's type changes; runStep drops those)
local supplyRead : {integer : SupplyRead} = {}   -- per town: what was read about its industry, refreshed once a game week
local densityOn = true   -- the density option, read at every step
local seedWaits = false   -- a swap this copy knows of has not been read back yet: it is looked at on every update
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
  densityOn = option.isDensityOn(mine and (mine as {string : any})[option.DENSITY_KEY])
  if not reported["density-read"] then
    reported["density-read"] = true
    say(string.format("%s option %s = %s: the rule is %s", density.PREFIX, option.DENSITY_KEY,
      tostring(mine and (mine as {string : any})[option.DENSITY_KEY]), densityOn and "on" or "off"))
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

local function unlockRoads(s : TownControlState)
  local ok, err = pcall(function() : string
    local sent, failure = roadLock.unlock(s.lockedRoads)
    if sent > 0 then say(string.format("%s ROADS unlocked %d country road sections", glog.PREFIX, sent)) end
    if failure then problem("unlock", "unlocking a country road failed: " .. failure) end
    return ""
  end)
  if not ok then problem("unlock", "unlocking country roads failed: " .. tostring(err)) end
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
  districts : {TownDistrict}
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
-- centre, then the connected segments from those, so a new empty road is found. Locked roads, tunnels and bridges are not
-- targets: a tunnel under a building (a tram's, say) is found like the street beside it.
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
    return base ~= nil and base.type == api.type["enum"].BaseEdgeType.NORMAL and not base.roadDevelopmentLocked
  end
  return roads.collect(seeds, neighbours, usable, config.MAX_HOPS, config.MAX_CANDIDATES)
end

local function edgeMidpoint(id : integer) : Vec2f
  local base = api.engine.getComponent(id as Engine.Entity, api.type.ComponentType.BASE_EDGE) as Engine.Component.BaseEdge
  if base == nil then return nil end
  return api.type.Vec2f.new((base.position0.x + base.position1.x) / 2, (base.position0.y + base.position1.y) / 2)
end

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

-- Average noise (power; the rank is all that is used) at a point, as the game's noise overlay and building window show it.
local function noiseAt(at : Vec2f) : number
  return api.engine.system.emissionGridSystem.getInterpolatedEmission(at, true, api.type.EmissionGrid.Type.Noise)
end

-- What one pick was drawn from: the candidate segments and their odds.
local record SiteDraw
  pool : {integer}
  odds : function(integer) : number
end

-- Logs a pick of a site for shops or industry when any segment of the town, whatever it would become, is in the catchment of a
-- market or a depot.
local function logChoice(ctx : StepContext, e : Engine.Entity, pick : TownPick, draw : SiteDraw, points : {Vec2f}, p : TownDistricts.Params)
  local reached = false
  for _, at in ipairs(points) do
    local _, from = districts.factor(ctx.districts, pick.type, at.x, at.y, p)
    if from ~= nil then reached = true; break end
  end
  if not reached then return end
  local total, inside : number, number = 0, 0
  local count = 0
  for _, i in ipairs(draw.pool) do
    local odds = draw.odds(i)
    total = total + odds
    local _, from = districts.factor(ctx.districts, pick.type, points[i].x, points[i].y, p)
    if from ~= nil then inside = inside + odds; count = count + 1 end
  end
  local at = points[pick.site]
  local factor, from = districts.factor(ctx.districts, pick.type, at.x, at.y, p)
  say(string.format("%s CHOICE %s %s at (%.0f,%.0f): %s; %d of %d sites are in a catchment, with %.0f%% of the odds", districts.PREFIX,
    api.engine.util.getEntityName(e), pick.type == 2 and "shops" or "industry", at.x, at.y,
    from and string.format("IN the catchment of %s %d (%d delivered, odds x%.1f)", from.kind, from.entity, from.delivered, factor) or "OUTSIDE",
    count, #draw.pool, 100 * inside / total))
end

-- Which of the candidate segments to build on: `wanted` of them. For each call a type is drawn by how far it is below its
-- target (type_steering.tl) and then a sub-type of it by share (growth_config.tl, SUB_TYPES); only segments whose nearest building
-- of the town is of that type are drawn from, by the odds the sub-type gives them (site_needs.tl): closeness to the town centre, a
-- stop with room, free-flowing roads (scaled by the town's Traffic Sensitivity) and what the sub-type wants besides, times the bonus of
-- a depot (industry) or market (shops) in reach (districts.tl). Every segment keeps some chance. What a want needs is read for the candidates only when a sub-type with that want is drawn, and once per request.
-- Returns the picks (index into `candidates`, type, whether it was aimed at a type, whether the call may upgrade buildings).
-- With the density rule (density.tl) a pick may be held back: its call is sent with upgrades off. Such a call often does
-- nothing, so sites are drawn by the same odds until `wanted` of them may upgrade, `most` at the most.
local function chooseSites(ctx : StepContext, s : TownControlState, e : Engine.Entity, entry : TownControlEntry, candidates : {integer}, wanted : integer, most : integer, buildings : {Engine.Entity}, shortfall : {number}) : {TownPick}
  local centre = entity_util.getPosition(e)
  local stops : {TownStopRecord} = {}
  for _, rec in pairs(s.stops) do stops[#stops + 1] = rec end
  local townState = town_util.externalGetTownState(e)
  local params : TownNeedsParams = {
    roadBonus = score.roadBonus(config.ROAD_BONUS, town_util.getRatingSensitivity(townState, "traffic_congestion"), config.ROAD_SENSITIVITY_CAP),
    shopsFull = config.NEAR_SHOPS_FULL, homesFull = config.NEAR_HOMES_FULL,
    noiseSensitivity = town_util.getRatingSensitivity(townState, "noise"), noiseCap = config.NOISE_CAP,
  }
  local since = timing.ms()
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
  timing.slow("visit-site-values", since, e)
  since = timing.ms()
  local sites : {TownBuildingSite} = {}
  local siteBuildings : {Engine.Entity} = {}   -- the building of each entry of `sites`
  if shortfall[1] > 0 or shortfall[2] > 0 or shortfall[3] > 0 then
    for _, b in ipairs(buildings) do
      local site = siteOfBuilding(b)
      if site ~= nil then sites[#sites + 1] = site; siteBuildings[#sites] = b end
    end
  end

  timing.slow("visit-building-scan", since, e)

  -- Readings that wait for a sub-type that wants them, each kept for the rest of the request.
  local noise : {integer : number} = {}
  local near : {integer : {number}} = {}      -- per candidate: homes, shops within NEAR_METRES
  local supplyValue : {integer : number} = {}
  local freightStops : {TownStopRecord} = nil
  local function nearbyCounts(i : integer) : {number}
    if near[i] == nil then
      local homes, shops = 0, 0
      local limit = config.NEAR_METRES ^ 2
      local x, y = points[i].x, points[i].y
      for _, b in ipairs(sites) do
        local dx, dy = b.x - x, b.y - y
        if dx * dx + dy * dy <= limit then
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
      local x, y = points[i].x, points[i].y
      for _, rec in ipairs(freightStops) do
        local dx, dy = rec.x - x, rec.y - y
        if dx * dx + dy * dy <= config.FREIGHT_RANGE_METRES ^ 2 then value = 1; break end
      end
      if value == 0 then
        local best : number = math.huge
        for k, b in ipairs(sites) do
          local dx, dy = b.x - x, b.y - y
          local d = dx * dx + dy * dy
          if b.type == 3 and d < best then best = d; value = read.supplied[siteBuildings[k] as integer] and 1 or 0 end
        end
      end
      supplyValue[i] = value
    end
    return supplyValue[i]
  end

  local near300 : TownDistricts.Params = {
    radius = config.DISTRICT_RADIUS, bonusMin = config.DISTRICT_BONUS_MIN, bonusMax = config.DISTRICT_BONUS_MAX, busy = config.DISTRICT_BUSY_ITEMS,
  }
  local draws : {SiteDraw} = {}   -- one per pick, in order: steering.choose asks for the weights once per pick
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
    local function odds(i : integer) : number
      return needs.odds(sub, values[i], params) * (districts.factor(ctx.districts, kind, points[i].x, points[i].y, near300))
    end
    draws[#draws + 1] = { pool = pool, odds = odds }
    return odds
  end
  since = timing.ms()
  local siteTypes = steering.nearestTypes(points, sites)
  timing.slow("visit-nearest-types", since, e)

  -- The density rule: what is in reach of a site and what the site lacks for it. Levels change in place, so they are read here.
  local ruled = densityOn and #buildings >= config.DENSITY_MIN_BUILDINGS
  local function levelOf(b : Engine.Entity) : integer
    return (api.engine.getComponent(b, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding).level
  end
  local function inReach(i : integer) : {TownDensity.Building}
    local out : {TownDensity.Building} = {}
    local x, y = points[i].x, points[i].y
    for k, b in ipairs(sites) do
      local dx, dy = b.x - x, b.y - y
      if dx * dx + dy * dy <= config.DENSITY_REACH_METRES ^ 2 then out[#out + 1] = { type = b.type, level = levelOf(siteBuildings[k]) } end
    end
    return out
  end
  local function missingAt(i : integer, reach : {TownDensity.Building}) : {string}
    return density.missing(reach, function(need : string) : boolean
      if need == "stop" then return base[i].stop > config.DENSITY_STOP_SCORE end
      if need == "shops" then return nearbyCounts(i)[2] >= config.DENSITY_SHOPS end
      if need == "freight" then return supplied(i) == 1 end
      return districts.served(ctx.districts, need, points[i].x, points[i].y, config.DISTRICT_RADIUS, config.DENSITY_DELIVERED)
    end)
  end

  since = timing.ms()
  local allowed = 0
  local seen : {TownHeldPlaces.Place} = {}   -- what this visit learned about its places, for the list of held-back places
  local picks = steering.choose(siteTypes, shortfall, ruled and most or wanted, math.random, weigh, function(pick : TownPick) : boolean
    pick.upgrades = true
    if ruled then
      local reach = inReach(pick.site)
      local missing = missingAt(pick.site, reach)
      pick.upgrades = #missing == 0
      seen[#seen + 1] = { x = points[pick.site].x, y = points[pick.site].y, type = siteTypes[pick.site], missing = missing }
      say(density.requestLine(api.engine.util.getEntityName(e), pick.type, points[pick.site].x, points[pick.site].y, reach, missing))
    end
    if pick.upgrades then allowed = allowed + 1 end
    return allowed >= wanted
  end)
  timing.slow("visit-picks", since, e)
  for n, pick in ipairs(picks) do logChoice(ctx, e, pick, draws[n], points, near300) end

  -- Also at the first visit of a save without a list, so the window does not stay empty until the next line is due.
  if densityOn and (entry.heldPlaces == nil or ctx.now - entry.lastDensityMs >= config.LOG_DAYS * dayMs()) then
    since = timing.ms()
    entry.lastDensityMs = ctx.now
    if ruled then
      local levels : {integer} = {}
      for k, b in ipairs(siteBuildings) do levels[k] = levelOf(b) end
      local perSite : {{string}} = {}
      seen = {}
      for i = 1, #points do
        perSite[i] = missingAt(i, inReach(i))
        seen[i] = { x = points[i].x, y = points[i].y, type = siteTypes[i], missing = perSite[i] }
      end
      entry.heldPlaces = ""   -- the sample replaces the list
      say(density.townLine(api.engine.util.getEntityName(e), levels, perSite))
    else
      say(string.format("%s TOWN %s: exempt, %d buildings (the rule starts at %d)", density.PREFIX, api.engine.util.getEntityName(e), #buildings, config.DENSITY_MIN_BUILDINGS))
    end
    timing.slow("visit-density-log", since, e)
  end
  entry.heldPlaces = ruled and heldPlaces.update(entry.heldPlaces, seen) or ""
  return picks
end

-- ---- country roads ---------------------------------------------------------------------------------------------

-- Locks the country roads around a town once, before the first call for it. True when locks were sent: the town is
-- then built for from its next visit. That visit logs how many are still open.
local function lockRoads(state : GameScriptState<TownControlState>, s : TownControlState, e : Engine.Entity, entry : TownControlEntry) : boolean
  if entry.roads == 2 then return false end
  local at = entity_util.getPosition(e)
  local name = api.engine.util.getEntityName(e)
  if entry.roads == 1 then
    entry.roads = 2
    say(string.format("%s ROADS %s: %d country road sections still unlocked", glog.PREFIX, name, #roadLock.open(at.x, at.y, config.ROAD_LOCK_RADIUS)))
    return false
  end
  entry.roads = 1
  local sent, failure = roadLock.lock(at.x, at.y, config.ROAD_LOCK_RADIUS, s.lockedRoads, function() timing.set(state, s) end)
  say(string.format("%s ROADS %s: locked %d country road sections", glog.PREFIX, name, sent))
  if failure then problem("lock", "locking a country road failed: " .. failure) end
  return sent > 0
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

local function visit(state : GameScriptState<TownControlState>, s : TownControlState, ctx : StepContext, e : Engine.Entity, entry : TownControlEntry)
  local town = ctx.towns[e]
  local vanilla = vanillaTownData(e)
  if vanilla == nil then return end   -- the base script has not seen this town yet; try again next step
  entry.lastMs = ctx.now
  if entry.landUse == nil then entry.landUse = currentLandUse(town) end   -- an entry rebuilt by migrate
  if lockRoads(state, s, e, entry) then return end

  local buildingList = ctx.buildings[e] or {}
  local buildingsNow = #buildingList

  -- Did the last calls add buildings?
  if (entry.pendingCalls or 0) > 0 then
    local added, wasted = pace.settle(entry.pendingCalls, entry.buildingsAtCall, buildingsNow, entry.pendingHeld)
    entry.added = entry.added + added
    entry.empty = entry.empty + wasted
    entry.streak = pace.nextStreak(entry.streak, entry.pendingCalls - entry.pendingHeld, added)
    entry.pendingCalls = 0
    entry.pendingHeld = 0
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

  -- A seed counts towards what the town has, and swaps a home, so it needs no room under the total target. Nothing is
  -- built at the same visit: a call could change the home that is being swapped.
  local shortfall = steering.shortfalls(entry.landUse, built as {number})
  if districtSeeds.visit({ s = s, now = ctx.now, town = e, list = ctx.districts, buildings = buildingList, allBuildings = ctx.buildings,
      shortfall = shortfall, siteOf = siteOfBuilding }) then
    seedWaits = true
    restoreInitial(e, entry.landUse, town.sizeFactors as {number})
    return
  end
  if wanted <= 0 then return end
  -- With calls held back by the density rule more may go out, but never more than the buildings the town is short of.
  local most = pace.callsNeeded(built as {number}, entry.landUse, buildingsNow, config.FALLBACK_BUILDING_CAPACITY,
    config.SPEED_MULTIPLIER, config.MAX_CALLS_PER_VISIT + config.DENSITY_EXTRA_CALLS)

  local since = timing.ms()
  local candidates = candidateEdges(ctx, e, entry)
  timing.slow("visit-candidates", since, e)
  local made, held = 0, 0
  local picks = chooseSites(ctx, s, e, entry, candidates, wanted, most, buildingList, shortfall)
  for _, pick in ipairs(picks) do
    local at = edgeMidpoint(candidates[pick.site])
    if at ~= nil then
      if pick.steered then entry.steered = entry.steered + 1 else entry.unsteered = entry.unsteered + 1 end
      api.cmd.sendCommand(api.cmd.makeTownDevelopAtCmd(at, config.DEVELOP_STREETS, config.UPGRADE_BUILDINGS and pick.upgrades))
      restoreInitial(e, entry.landUse, town.sizeFactors as {number})   -- each call resets the initial to what is built
      made = made + 1
      if not pick.upgrades then held = held + 1 end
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
  entry.held = entry.held + held
  entry.pendingHeld = held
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
    steered = entry.steered, unsteered = entry.unsteered, held = entry.held, speed = config.SPEED_MULTIPLIER,
  }))
  entry.lastLogMs = ctx.now
end

-- Reads back the swaps that were sent.
local function followSeeds(s : TownControlState, now : number)
  seedWaits = districtSeeds.follow(s, now, function(town : integer)
    local entry = s.towns[town as Engine.Entity]
    if entry ~= nil and entry.landUse ~= nil then
      restoreInitial(town as Engine.Entity, entry.landUse, townOf(town as Engine.Entity).sizeFactors as {number})
    end
  end)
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
  local s = timing.get(state)
  s = gstate.migrate(s, STATE_VERSION)
  if not sessionStarted then
    sessionStarted = true
    gstate.startSession(s)
  end

  if not readOption() then
    unlockRoads(s)
    giveAllBack(s, "option is off")
    timing.set(state, s)
    return
  end

  local since = timing.ms()
  local towns = listTowns()
  timing.slow("list-towns", since)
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
  -- on: it is taken again). A town already switched off is taken too: if the list was lost, nothing else would ever
  -- switch the towns the mod froze back on.
  -- The state is saved before the commands go out, so a failure later can still give these towns back.
  local taken : {Engine.Entity} = {}
  local wereOff = 0
  for e, town in pairs(towns) do
    if s.towns[e] == nil then
      if not town.developmentActive then wereOff = wereOff + 1 end
      s.towns[e] = {
        initial = copyNumbers(town.initialLandUseCapacities as {number}), landUse = currentLandUse(town), takenAtMs = now, confirmedOff = false,
        xpPending = 0, xpCarry = 0, xpMisses = 0, seedCursor = 0, pendingCalls = 0, buildingsAtCall = 0,
        calls = 0, added = 0, empty = 0, streak = 0, noRoad = 0, lastLogMs = now, steered = 0, unsteered = 0,
        pendingHeld = 0, held = 0, lastDensityMs = 0, roads = 0,
      }
      taken[#taken + 1] = e
    end
  end
  if #taken > 0 then
    timing.set(state, s)
    for _, e in ipairs(taken) do sendDevelopment(e, false) end
    if wereOff > 0 then say(string.format("%s took over %d towns whose development was already off", glog.PREFIX, wereOff)) end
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
      timing.set(state, s)
      local all : {Engine.Entity} = {}
      for e, _ in pairs(towns) do all[#all + 1] = e end
      -- A failed reading must not give the towns back: the sites are then chosen with what was saved.
      since = timing.ms()
      local ok, err = pcall(function() : string reader.sample(s, now, controlled, all); return "" end)
      timing.slow("stop-sample", since)
      if not ok then problem("usage", "reading stop usage failed: " .. tostring(err)) end
    end
  end

  -- Experience from per-tick growth (the base value is 0, so normally nothing).
  if town_cargo_util.growthPerTick > 0 and ticks > 0 then
    gstate.saveOnError(s, function(saved : TownControlState) timing.set(state, saved) end, function()
      for e, entry in pairs(s.towns) do
        if entry.confirmedOff then addExperience(entry, e, town_cargo_util.growthPerTick * ticks, 0) end
      end
    end)
  end
  ticks = 0

  followSeeds(s, now)
  for _, seed in pairs(s.districts.seeds) do
    local c = api.engine.entityExists(seed.con as Engine.Entity)
      and api.engine.getComponent(seed.con as Engine.Entity, api.type.ComponentType.CONSTRUCTION) as Engine.Component.Construction or nil
    if c ~= nil and c.townBuildings[1] ~= nil then buildingSites[c.townBuildings[1] as integer] = nil end
  end

  -- The towns due for a visit.
  local visits : {TownPace.Visit} = {}
  for e, entry in pairs(s.towns) do
    if entry.confirmedOff then visits[#visits + 1] = { id = e as integer, lastMs = entry.lastMs } end
  end
  local due = pace.pickDue(visits, now, config.VISIT_DAYS * dayMs(), config.MAX_TOWNS_PER_STEP)

  local ctx : StepContext = {
    now = now, towns = towns, buildings = {}, node2edges = {}, world = {0, 0, 0}, districts = {},
  }
  if #due > 0 then
    -- Whole-world maps, fetched only when a town is visited.
    since = timing.ms()
    ctx.buildings = api.engine.system.townBuildingSystem.getTown2BuildingMap()
    timing.slow("town-building-map", since)
    since = timing.ms()
    ctx.node2edges = api.engine.system.streetSystem.getNode2StreetEdgeMap()
    timing.slow("street-map", since)
    for e, town in pairs(towns) do
      local lu = s.towns[e] and s.towns[e].landUse or currentLandUse(town)
      for i = 1, 3 do ctx.world[i] = ctx.world[i] + lu[i] end
    end
    gstate.saveOnError(s, function(saved : TownControlState) timing.set(state, saved) end, function()
      ctx.districts = districtSeeds.read()
      districtSeeds.notePlaced(s, ctx.districts, ctx.buildings, siteOfBuilding)
      for _, id in ipairs(due) do
        local e = id as Engine.Entity
        since = timing.ms()
        visit(state, s, ctx, e, s.towns[e])
        timing.slow("visit", since, e)
      end
    end)
  end

  -- Saved before anything else can fail: experience the visits sent must not be sent again by a later give-back.
  timing.set(state, s)

  -- A short summary per town now and then.
  since = timing.ms()
  for e, entry in pairs(s.towns) do
    if entry.confirmedOff and entry.landUse ~= nil and now - (entry.lastLogMs or 0) >= config.LOG_DAYS * dayMs() then summary(ctx, e, entry) end
  end
  timing.slow("summaries", since)
  timing.set(state, s)
end

-- Something failed: log once, give every town back its development, and stay out of the way until the save is reloaded.
local function fail(state : GameScriptState<TownControlState>, err : any)
  stopped = true
  say(glog.problem("error, towns get their own development back: " .. tostring(err)))
  local ok, restoreErr = pcall(function() : string
    local s = gstate.migrate(timing.get(state), STATE_VERSION)
    giveAllBack(s, "after error")
    timing.set(state, s)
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
    local since = timing.ms()
    local ok, err = pcall(function() : string
      local now = gameTimeMs()
      if now < nextStepMs then
        if seedWaits then
          local s = state:get()
          followSeeds(s, now)
          timing.set(state, s)
        end
        return ""
      end
      nextStepMs = now + config.STEP_DAYS * dayMs()
      runStep(state, now)
      return ""
    end)
    if not ok then fail(state, err) end
    timing.slow("update", since)
  end,

  -- Counts the experience the base script drops for towns with development off. Mirrors addExperience's own check:
  -- only a town whose development is off, and that this mod controls.
  handleEvent = function(_userParams : table, state : GameScriptState<TownControlState>, _src : string, id : string, name : string, param : any) : any
    if stopped then return nil end
    local relevant = (id == "TransportVehicleSystem" and name == "OnCalcTicketPrice")
      or (id == "SimPersonSystem" and name == "OnToArriveAtDestination")
      or (id == "Towns" and name == "addExperiencePercentage")
    if not relevant then return nil end
    local since = timing.ms()
    local ok, err = pcall(function() : string
      local s = timing.get(state)
      -- The game gives a script that has saved nothing yet an empty table, not nil (docs/api/game-script-lifecycle.md).
      if s.towns == nil or s.topUpBroken then return "" end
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
      if changed then timing.set(state, s) end
      return ""
    end)
    if not ok then problem("event", "counting experience failed: " .. tostring(err)) end
    timing.slow("handleEvent " .. name, since)
    return nil
  end,
}

return ret
