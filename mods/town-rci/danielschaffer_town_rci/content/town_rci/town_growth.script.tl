-- ENGINE: town growth control. Switches each town's own development off and builds for it with
-- makeTownDevelopAtCmd(position, false, true), one building per call, so towns fill the roads that exist and add none.
-- Pure parts: town_target.tl (the size vanilla growth would aim for), xp.tl (experience the base script drops),
-- pace.tl, roads.tl. Settings: growth_config.tl; the on/off option is in mod.json "params" (growth_option.tl).
-- Never sends makeTownUpdateSizeCmd (it adds streets). Log prefix: TGROW.
-- Measuring (growth_measure.tl, log prefix TGMEAS) runs with the option on or off and only reads.
local config = ug_require "danielschaffer_town_rci::/town_rci/growth_config.tl" as TownControlConfig
local option = ug_require "danielschaffer_town_rci::/town_rci/growth_option.tl" as TownControlOption
local target = ug_require "danielschaffer_town_rci::/town_rci/town_target.tl" as TownTarget
local xp = ug_require "danielschaffer_town_rci::/town_rci/xp.tl" as TownXp
local pace = ug_require "danielschaffer_town_rci::/town_rci/pace.tl" as TownPace
local roads = ug_require "danielschaffer_town_rci::/town_rci/roads.tl" as TownRoads
local score = ug_require "danielschaffer_town_rci::/town_rci/site_score.tl" as TownSiteScore
local usage = ug_require "danielschaffer_town_rci::/town_rci/stop_usage.tl" as TownStopUsage
local reader = ug_require "danielschaffer_town_rci::/town_rci/transport_reader.tl" as TownTransportReader
local gstate = ug_require "danielschaffer_town_rci::/town_rci/growth_state.tl" as TownControlStateLogic
local glog = ug_require "danielschaffer_town_rci::/town_rci/growth_log.tl" as TownControlLog
local measure = ug_require "danielschaffer_town_rci::/town_rci/growth_measure.tl" as TownMeasureLogic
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
local optionLabel = "?"
local usageFromMs : number = nil   -- no stop readings before this game time (a minute after the first step of this copy)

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

-- TEST CODE (growth-measure): once per FULLEST_LOG_MS of game time, one copy lists the FULLEST_COUNT counted stops with the highest share of time full.
local FULLEST_LOG_MS <const> = 60000
local FULLEST_COUNT <const> = 8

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

-- ---- tracing (read only) ----------------------------------------------------------------------------------------
-- TGMEAS TRACE lines: the live growth numbers of one town at a moment, to see what resets initialLandUseCapacities.

-- Reads one town and logs it; `entry` is the mod's record of it, when there is one. Never throws.
local function trace(label : string, e : Engine.Entity, entry : TownControlEntry)
  local ok, err = pcall(function() : string
    if not api.engine.entityExists(e) then return "" end
    local town = townOf(e)
    local util = api.engine.util.town
    local vanilla = vanillaTownData(e)
    local now = gameTimeMs()
    say(measure.traceLine({
      label = label,
      date = api.util.formatDate(api.engine.util.getCalendarDate(now), api.type.enum.DateFormat.SHORT),
      day = now / dayMs(),
      name = api.engine.util.getEntityName(e),
      option = optionLabel,
      developmentActive = town.developmentActive,
      level = vanilla and vanilla.level or 0,
      initial = { town.initialLandUseCapacities[1], town.initialLandUseCapacities[2], town.initialLandUseCapacities[3] },
      sizes = { town.sizeFactors[1], town.sizeFactors[2], town.sizeFactors[3] },
      engineTarget = demand.totals(util.computeWeightedTargetTownBuildingCapacityPerType(e)) as {number},
      built = demand.totals(util.computeActualTownBuildingCapacityPerType(e)) as {number},
      buildings = #(api.engine.system.townBuildingSystem.getTown2BuildingMap()[e] or {}),
      modTarget = entry and entry.landUse or nil,
      takenInitial = entry and entry.initial or nil,
    }))
    return ""
  end)
  if not ok then say(measure.problem("trace " .. label .. " failed: " .. tostring(err))) end
end

-- Traces due later (in this Lua copy only): after a give-back the numbers are read again once the commands have applied.
local record LaterTrace
  label : string
  town : Engine.Entity
  dueMs : number
end
local laterTraces : {LaterTrace} = {}
local firstRestoreSeen : {Engine.Entity : boolean} = {}
local firstDevelopAtSeen : {Engine.Entity : boolean} = {}

local function traceLater(label : string, e : Engine.Entity, dueMs : number)
  laterTraces[#laterTraces + 1] = { label = label, town = e, dueMs = dueMs }
end

local function runLaterTraces(now : number)
  if #laterTraces == 0 then return end
  local keep : {LaterTrace} = {}
  for _, t in ipairs(laterTraces) do
    if now >= t.dueMs then trace(t.label, t.town, nil) else keep[#keep + 1] = t end
  end
  laterTraces = keep
end

-- Gives one town its own development back. The town stays in the list until development is on again, so a failure
-- before that leaves it recorded and the next give-back tries again. Experience still held is passed on first and
-- zeroed before it is sent (the caller saves the state), so it is sent at most once.
local function giveBack(s : TownControlState, e : Engine.Entity)
  local entry = s.towns[e]
  if entry == nil then return end
  if not api.engine.entityExists(e) then s.towns[e] = nil; return end
  trace("giveback-before", e, entry)
  local gameNow = gameTimeMs()
  traceLater("giveback-after", e, gameNow + 0.02 * dayMs())
  traceLater("giveback-after-5d", e, gameNow + 5 * dayMs())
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

-- The segments a town may be asked to build along: those near its own buildings (a sample, taken in turn) and its
-- centre, then the connected segments from those, so a new empty road is found. Locked roads are not targets.
local function candidateEdges(ctx : StepContext, e : Engine.Entity, entry : TownControlEntry) : {integer}
  local seeds : {integer} = {}
  local seen : {integer : boolean} = {}
  local list = ctx.buildings[e] or {}
  local picks, cursor = pace.pickBatch(#list, entry.seedCursor, config.SEED_BUILDINGS)
  entry.seedCursor = cursor
  for _, index in ipairs(picks) do
    local at = entity_util.getPosition(list[index])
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

-- TEST CODE (growth-measure only): what the last chooseSites saw, for the TGMEAS SITE lines.
local clock : function() : number = (os ~= nil and os.clock) or function() : number return 0 end

local record SiteInfo
  x : number
  y : number
  dist : number
  stop : integer       -- id of the best counted stop in range, 0 when none
  stopScore : number
  stopShare : number   -- its share of time full, -1 when none
  low : number         -- lane speed ratios of the segment: lowest, fastest, mean (-1 when no car lane was read)
  fast : number
  mean : number
  road : number
  odds : number
end

-- A call whose result is not known yet: the SITE line is written at the town's next visit, when the new buildings are known
-- (the command returns nothing).
local record PendingSite
  info : SiteInfo
  average : number
  among : integer
  chooseMs : number
end

local lastSites : {SiteInfo} = {}
local lastAverage : number = 1
local lastChooseMs : number = 0
local pendingSites : {Engine.Entity : {PendingSite}} = {}

-- Which of the candidate segments to build on: `wanted` of them, drawn by odds (site_score.tl): closeness to the town
-- centre, raised by the best counted stop nearby (lowered when it is overcrowded) and by free-flowing roads (scaled by the town's Traffic Sensitivity). Every segment keeps some chance.
local function chooseSites(s : TownControlState, e : Engine.Entity, candidates : {integer}, wanted : integer) : {integer}
  local started = clock()
  local centre = entity_util.getPosition(e)
  local stops : {TownStopRecord} = {}
  local stopIds : {integer} = {}
  for id, rec in pairs(s.stops) do stops[#stops + 1] = rec; stopIds[#stops] = id end
  local roadBonus = score.roadBonus(config.ROAD_BONUS, town_util.getRatingSensitivity(town_util.externalGetTownState(e), "traffic_congestion"), config.ROAD_SENSITIVITY_CAP)
  local weights : {number} = {}
  local total : number = 0
  lastSites = {}
  for i, id in ipairs(candidates) do
    local at = edgeMidpoint(id)
    local distance = math.sqrt((at.x - centre.x) ^ 2 + (at.y - centre.y) ^ 2)
    local stopScore = score.bestStop(at.x, at.y, stops, config.STOP_RANGE_METRES, config.NO_ROOM_FACTOR)
    local low, fast, mean = reader.roadLanes(id as Engine.Entity)
    local roadValue = score.roadValue(low, config.FREE_FLOW_RATIO)
    weights[i] = score.odds(score.closeness(distance, config.CLOSENESS_HALF_METRES), stopScore, roadValue, config.STOP_BONUS, roadBonus, config.OVERCROWD_DIVISOR)
    total = total + weights[i]
    -- The best stop in range, as bestStop chose it, for the log.
    local bestId, bestShare : integer, number = 0, -1
    local bestScore : number = nil
    for k, rec in ipairs(stops) do
      if rec.working and math.sqrt((rec.x - at.x) ^ 2 + (rec.y - at.y) ^ 2) <= config.STOP_RANGE_METRES then
        local v = score.stopScore(rec.share, rec.room, config.NO_ROOM_FACTOR)
        if bestScore == nil or v > bestScore then bestScore, bestId, bestShare = v, stopIds[k], rec.share end
      end
    end
    lastSites[i] = { x = at.x, y = at.y, dist = distance, stop = bestId, stopScore = stopScore, stopShare = bestShare,
      low = low or -1, fast = fast or -1, mean = mean or -1, road = roadValue, odds = weights[i] }
  end
  lastAverage = #candidates > 0 and total / #candidates or 1
  local picked = score.pick(weights, wanted, math.random)
  lastChooseMs = (clock() - started) * 1000
  return picked
end

-- Remembers a call for its SITE line, with the buildings near the site now.
local function noteSite(e : Engine.Entity, index : integer)
  local site = lastSites[index]
  if site == nil then return end
  pendingSites[e] = pendingSites[e] or {}
  table.insert(pendingSites[e], { info = site, average = lastAverage, among = #lastSites, chooseMs = lastChooseMs })
end

-- Writes the SITE lines of the town's earlier calls: whether a new building (by id, so a replaced one counts) stands within
-- NEAR_BUILDING_RADIUS of the site, and how far the nearest new building is.
local function logSites(e : Engine.Entity, fresh : {TownMeasureBuilding})
  for _, p in ipairs(pendingSites[e] or {}) do
    local nearest : number = nil
    for _, b in ipairs(fresh) do
      local d = math.sqrt((b.x - p.info.x) ^ 2 + (b.y - p.info.y) ^ 2)
      if nearest == nil or d < nearest then nearest = d end
    end
    local added = (nearest ~= nil and nearest <= config.NEAR_BUILDING_RADIUS) and "yes" or "no"
    say(string.format("%s SITE town=%d at=(%.0f,%.0f) dist=%.0fm stop=%d stopScore=%.2f stopShare=%.2f lanes low=%.2f fast=%.2f mean=%.2f road=%.2f odds=%.2fx of average added=%s nearestNew=%s (choosing among %d took %.2f ms)",
      measure.PREFIX, e as integer, p.info.x, p.info.y, p.info.dist, p.info.stop, p.info.stopScore, p.info.stopShare,
      p.info.low, p.info.fast, p.info.mean, p.info.road, p.average > 0 and p.info.odds / p.average or 0, added,
      nearest and string.format("%.0fm", nearest) or "none", p.among, p.chooseMs))
  end
  pendingSites[e] = nil
end

-- TEST CODE (growth-measure only): where new buildings land. Kept in memory per script copy: a town's first visit in a copy only
-- takes the baseline, so a building is logged once, by the copy that saw it appear.
local knownBuildings : {Engine.Entity : {integer : TownMeasureBuilding}} = {}
local gapAtCall : {Engine.Entity : {number}} = {}   -- target minus built per type (R, C, I) when the town's last calls were made
local TYPE_LETTER <const> = { "R", "C", "I" }

-- One building's position, plot (parcels), level and capacity; nil when it cannot be read (for example it is gone).
local function readBuilding(id : integer) : TownMeasureBuilding
  local ok, result = pcall(function() : TownMeasureBuilding
    local tb = api.engine.getComponent(id as Engine.Entity, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
    if tb == nil then return nil end
    local at = entity_util.getPosition(id as Engine.Entity)
    if at == nil then return nil end
    local parcels : {integer} = {}
    for _, p in ipairs(tb.parcels or {}) do parcels[#parcels + 1] = p as integer end
    local landUse, capacity = 0, 0
    local kind = 0
    if tb.personCapacity ~= nil and (tb.personCapacity as integer) >= 0 then
      local pc = api.engine.getComponent(tb.personCapacity, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
      if pc ~= nil then landUse = (pc.type as integer) + 1; capacity = pc.capacity end   -- the game numbers types 0/1/2 (homes/shops/industry); we use 1..3, 0 = unreadable
    end
    -- The type from the building's own land use, which industry buildings without a person capacity also have.
    local construction = tb.construction ~= nil and (tb.construction as integer) >= 0
      and api.engine.getComponent(tb.construction, api.type.ComponentType.CONSTRUCTION) as Engine.Component.Construction or nil
    if construction ~= nil then
      kind = (api.res.constructionRep.get(api.res.constructionRep.find(construction.fileName)).townBuildingParams.landUseType as integer) + 1   -- 0/1/2 in the game, 1..3 here
    end
    return { id = id, x = at.x, y = at.y, parcels = parcels, level = tb.level or 0, landUse = landUse, capacity = capacity, type = kind }
  end)
  if not ok then
    problem("measure-read", "reading a building failed: " .. tostring(result))
    return nil
  end
  return result as TownMeasureBuilding
end

-- The buildings in `list` that are not known yet (empty on the first visit), and the known ones that are gone; updates the known set.
local function newBuildings(e : Engine.Entity, list : {integer}) : {TownMeasureBuilding}, {TownMeasureBuilding}, boolean
  local known = knownBuildings[e]
  local first = known == nil
  known = known or {}
  local present : {integer : boolean} = {}
  local fresh : {TownMeasureBuilding} = {}
  for _, id in ipairs(list) do
    present[id] = true
    if known[id] == nil then
      local b = readBuilding(id)
      if b ~= nil then known[id] = b; fresh[#fresh + 1] = b end
    end
  end
  local gone : {TownMeasureBuilding} = {}
  for id, b in pairs(known) do
    if not present[id] then gone[#gone + 1] = b; known[id] = nil end
  end
  knownBuildings[e] = known
  return fresh, gone, first
end

-- One PLACED line per new building: where it is against the town centre and the nearest site asked for since the last visit,
-- whether it replaces a building that is gone, the old buildings within 100 m by type, and the gap per type before the calls.
-- Each copy of the script keeps its own set of known buildings, so every copy would log the same building: the ids already logged are
-- kept in the saved state (placedLogged, dropped after PLACED_KEEP_DAYS), and a building is logged by the first copy that sees it.
local PLACED_KEEP_DAYS <const> = 60

local function logPlaced(s : TownControlState, now : number, e : Engine.Entity, fresh : {TownMeasureBuilding}, gone : {TownMeasureBuilding})
  for id, at in pairs(s.placedLogged) do
    if now - at > PLACED_KEEP_DAYS * dayMs() then s.placedLogged[id] = nil end
  end
  local centre = entity_util.getPosition(e)
  local asked = pendingSites[e] or {}
  local gap = gapAtCall[e]
  local used : {integer : boolean} = {}
  local todo : {TownMeasureBuilding} = {}
  for _, b in ipairs(fresh) do
    if s.placedLogged[b.id] == nil then
      s.placedLogged[b.id] = now
      todo[#todo + 1] = b
    end
  end
  for _, b in ipairs(todo) do
    local requested, requestedAt = "none", ""
    local best : number = nil
    for _, p in ipairs(asked) do
      local d = math.sqrt((b.x - p.info.x) ^ 2 + (b.y - p.info.y) ^ 2)
      if best == nil or d < best then best = d; requestedAt = string.format("(%.0f,%.0f)", p.info.x, p.info.y) end
    end
    if best ~= nil then requested = string.format("%s %.0fm of %d", requestedAt, best, #asked) end
    -- The gone building it replaces: sharing a parcel, else the nearest one within PLOT_TOLERANCE.
    local old : TownMeasureBuilding = nil
    local oldDist = config.PLOT_TOLERANCE
    for _, r in ipairs(gone) do
      if not used[r.id] then
        local shares = false
        for _, p in ipairs(b.parcels) do for _, q in ipairs(r.parcels) do if p == q then shares = true end end end
        local d = shares and 0 or math.sqrt((b.x - r.x) ^ 2 + (b.y - r.y) ^ 2)
        if d <= oldDist then old, oldDist = r, d end
      end
    end
    local kind = "new"
    if old ~= nil then
      used[old.id] = true
      kind = string.format("replaces %s level %d", TYPE_LETTER[old.type] or "?", old.level)
    end
    local around : {integer} = {0, 0, 0}
    for id, other in pairs(knownBuildings[e]) do
      if id ~= b.id and other.landUse >= 1 and other.landUse <= 3 and math.sqrt((b.x - other.x) ^ 2 + (b.y - other.y) ^ 2) <= 100 then
        around[other.landUse] = around[other.landUse] + 1
      end
    end
    say(string.format("%s PLACED town=%d building=%d type=%s level=%d at=(%.0f,%.0f) centre=%.0fm requested=%s %s near100m R=%d C=%d I=%d gapBeforeCalls R=%s C=%s I=%s",
      measure.PREFIX, e as integer, b.id, TYPE_LETTER[b.type] or "?", b.level, b.x, b.y, math.sqrt((b.x - centre.x) ^ 2 + (b.y - centre.y) ^ 2),
      requested, kind, around[1], around[2], around[3],
      gap and string.format("%.0f", gap[1]) or "?", gap and string.format("%.0f", gap[2]) or "?", gap and string.format("%.0f", gap[3]) or "?"))
  end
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

  local fresh, gone, firstSight = newBuildings(e, buildingList)
  if not firstSight then logPlaced(s, ctx.now, e, fresh, gone) end
  logSites(e, firstSight and {} or fresh)

  -- Did the last calls add buildings?
  if (entry.pendingCalls or 0) > 0 then
    local added, wasted = pace.settle(entry.pendingCalls, entry.buildingsAtCall, buildingsNow)
    entry.added = entry.added + added
    entry.empty = entry.empty + wasted
    entry.streak = pace.nextStreak(entry.streak, entry.pendingCalls, added)
    entry.pendingCalls = 0
    if not firstDevelopAtSeen[e] then
      firstDevelopAtSeen[e] = true
      trace("after-first-developat", e, entry)
    end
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
  if wanted <= 0 then return end

  gapAtCall[e] = { entry.landUse[1] - built[1], entry.landUse[2] - built[2], entry.landUse[3] - built[3] }
  local candidates = candidateEdges(ctx, e, entry)
  local made = 0
  for _, index in ipairs(chooseSites(s, e, candidates, wanted)) do
    local at = edgeMidpoint(candidates[index])
    if at ~= nil then
      api.cmd.sendCommand(api.cmd.makeTownDevelopAtCmd(at, config.DEVELOP_STREETS, config.UPGRADE_BUILDINGS))
      noteSite(e, index)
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
  -- TGMEAS: the live initial a moment after the last queued restore, once per town and session (compare with
  -- "after-first-developat", which reads it at the next visit): shows whether the restore ran after the calls.
  if not firstRestoreSeen[e] then
    firstRestoreSeen[e] = true
    traceLater("restore-after", e, ctx.now + 0.02 * dayMs())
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
    speed = config.SPEED_MULTIPLIER,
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

  local on = readOption()
  optionLabel = on and "on" or "off"
  if not on then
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
      if not entry.confirmedOff then trace("dev-off-seen", e, entry) end
      entry.confirmedOff = true
    end
  end
  for _, e in ipairs(gone) do s.towns[e] = nil end

  -- New towns, and towns not yet taken over (this includes a controlled town whose development someone switched back
  -- on: it is taken again). A town whose development is off and that is not in the list is left alone.
  -- The state is saved before the commands go out, so a failure later can still give these towns back.
  local taken : {Engine.Entity} = {}
  for e, town in pairs(towns) do
    if s.towns[e] == nil and town.developmentActive then
      s.towns[e] = {
        initial = copyNumbers(town.initialLandUseCapacities as {number}), landUse = currentLandUse(town), takenAtMs = now, confirmedOff = false,
        xpPending = 0, xpCarry = 0, xpMisses = 0, seedCursor = 0, pendingCalls = 0, buildingsAtCall = 0,
        calls = 0, added = 0, empty = 0, streak = 0, noRoad = 0, lastLogMs = now,
      }
      taken[#taken + 1] = e
    end
  end
  if #taken > 0 then
    state:set(s)
    for _, e in ipairs(taken) do
      trace("takeover-before", e, s.towns[e])
      sendDevelopment(e, false)
    end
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
      local logFullest = now - s.fullLogMs >= FULLEST_LOG_MS
      if logFullest then s.fullLogMs = now end
      state:set(s)
      local all : {Engine.Entity} = {}
      for e, _ in pairs(towns) do all[#all + 1] = e end
      -- A failed reading must not give the towns back: the sites are then chosen with what was saved.
      local started = clock()
      local ok, err = pcall(function() : string reader.sample(s, now, controlled, all); return "" end)
      local timing = reader.timing
      say(string.format("%s USAGE sample of %d stops took %.2f ms (station search %.2f ms found %d; getLineProblems %.2f ms, %d lines classified)", measure.PREFIX,
        (function() : integer local n = 0; for _ in pairs(s.stops) do n = n + 1 end; return n end)(), (clock() - started) * 1000,
        timing.searchMs, timing.found, timing.problemsMs, timing.classified))
      if not ok then problem("usage", "reading stop usage failed: " .. tostring(err)) end
      if logFullest then
        local parts : {string} = {}
        for _, id in ipairs(usage.fullest(s.stops, FULLEST_COUNT)) do
          local rec = s.stops[id]
          parts[#parts + 1] = string.format("%d share=%.2f room=%.2f at=(%.0f,%.0f)", id, rec.share, rec.room, rec.x, rec.y)
        end
        local counted = 0
        for _, rec in pairs(s.stops) do if rec.working then counted = counted + 1 end end
        say(string.format("%s FULLEST of %d counted stops, highest share of time full: %s", measure.PREFIX, counted, #parts > 0 and table.concat(parts, "; ") or "none read yet"))
      end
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

-- ---- measuring (read only) ---------------------------------------------------------------------------------------
-- Every MEASURE_DAYS a town is read again, a few hundred buildings per measuring step, and one TGMEAS line is logged.
-- Kept in memory only, so a reload starts with new baselines.

local record MeasuredTown
  lastMs : number
  buildings : {integer : TownMeasureBuilding}
end

local record MeasureJob
  town : Engine.Entity
  ids : {integer}
  index : integer
  startMs : number
  cx : number
  cy : number
  found : {integer : TownMeasureBuilding}
  recovered : integer
  recoveredCapacity : {number}
end

local measured : {Engine.Entity : MeasuredTown} = {}
local job : MeasureJob = nil
local nextMeasureMs : number = 0
local measureStopped = false

-- Distances from (cx, cy) of the street segments within `radius`.
local function streetDistances(cx : number, cy : number, radius : number) : {number}
  local out : {number} = {}
  local found = api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(cx, cy), radius, api.type.ComponentType.BASE_EDGE)
  for _, edge in ipairs(found) do
    if api.engine.getComponent(edge, api.type.ComponentType.BASE_EDGE_STREET) ~= nil then
      local base = api.engine.getComponent(edge, api.type.ComponentType.BASE_EDGE) as Engine.Component.BaseEdge
      if base ~= nil then
        local mx = (base.position0.x + base.position1.x) / 2
        local my = (base.position0.y + base.position1.y) / 2
        out[#out + 1] = math.sqrt((mx - cx) ^ 2 + (my - cy) ^ 2)
      end
    end
  end
  return out
end

local function finishJob(j : MeasureJob, now : number, ours : TownControlEntry)
  local e = j.town
  if not api.engine.entityExists(e) then return end
  local town = townOf(e)
  local util = api.engine.util.town
  local vanilla = vanillaTownData(e)
  local fake : TownsGrowthState = { townState = { [e] = vanilla } }
  local previous = measured[e]
  local near, far = config.STREET_RADIUS_NEAR, config.STREET_RADIUS_FAR
  local streets = streetDistances(j.cx, j.cy, far)
  local sample : TownMeasureSample = {
    date = api.util.formatDate(api.engine.util.getCalendarDate(now), api.type.enum.DateFormat.SHORT),
    day = now / dayMs(),
    name = api.engine.util.getEntityName(e),
    option = optionLabel,
    sinceDays = previous and (j.startMs - previous.lastMs) / dayMs() or 0,
    level = vanilla and vanilla.level or 0,
    xp = vanilla and vanilla.experience or 0,
    factor = vanilla and town_cargo_util.getGrowthFactor(e, fake) or 0,
    developmentActive = town.developmentActive,
    target = currentLandUse(town),
    built = demand.totals(util.computeActualTownBuildingCapacityPerType(e)) as {number},
    engineTarget = demand.totals(util.computeWeightedTargetTownBuildingCapacityPerType(e)) as {number},
    initial = { town.initialLandUseCapacities[1], town.initialLandUseCapacities[2], town.initialLandUseCapacities[3] },
    sizes = { town.sizeFactors[1], town.sizeFactors[2], town.sizeFactors[3] },
    buildings = #j.ids,
    streets = { measure.countWithin(streets, near), #streets },
    radii = { near, far },
    change = previous and measure.compare(previous.buildings, j.found, j.cx, j.cy, config.PLOT_TOLERANCE) or nil,
    allDist = measure.allDistances(j.found, j.cx, j.cy),
    controlled = ours ~= nil,
    modTarget = ours and ours.landUse or nil,
    takenInitial = ours and ours.initial or nil,
  }
  if sample.change ~= nil then
    sample.change.recovered = j.recovered
    sample.change.recoveredCapacity = j.recoveredCapacity
  end
  say(measure.line(sample))
  measured[e] = { lastMs = j.startMs, buildings = j.found }
end

local function measureStep(now : number, entries : {Engine.Entity : TownControlEntry})
  if job == nil then
    local towns = listTowns()
    local visits : {TownPace.Visit} = {}
    for e, _ in pairs(towns) do
      visits[#visits + 1] = { id = e as integer, lastMs = measured[e] and measured[e].lastMs or nil }
    end
    local due = pace.pickDue(visits, now, config.MEASURE_DAYS * dayMs(), 1)
    if #due == 0 then return end
    local e = due[1] as Engine.Entity
    local centre = entity_util.getPosition(e)
    local list = api.engine.system.townBuildingSystem.getTown2BuildingMap()[e] or {}
    local ids : {integer} = {}
    for i, id in ipairs(list) do ids[i] = id as integer end
    if centre == nil then
      -- Nothing to measure distances from: skip this town for a period rather than guess.
      problem("measure-centre", "a town has no readable centre; not measured")
      measured[e] = { lastMs = now, buildings = {} }
      return
    end
    job = { town = e, ids = ids, index = 1, startMs = now, cx = centre.x, cy = centre.y, found = {}, recovered = 0, recoveredCapacity = { 0, 0, 0 } }
  end

  local j = job
  local known = measured[j.town] and measured[j.town].buildings or {}
  local reads = 0
  while j.index <= #j.ids and reads < config.MEASURE_READS_PER_STEP do
    local id = j.ids[j.index]
    j.index = j.index + 1
    -- A building keeps its position, plot and capacity for as long as its id exists, so known ones are not read again.
    -- One whose capacity could not be read (landUse 0) is read again, since the engine may have it by now.
    local b = known[id]
    if b == nil then
      b = readBuilding(id)
      reads = reads + 1
    elseif b.landUse < 1 then
      local again = readBuilding(id)
      reads = reads + 1
      if again ~= nil and again.landUse >= 1 and again.landUse <= 3 then
        j.recovered = j.recovered + 1
        j.recoveredCapacity[again.landUse] = j.recoveredCapacity[again.landUse] + again.capacity
        b = again
      end
    end
    if b ~= nil then j.found[id] = b end
  end
  if j.index > #j.ids then
    job = nil
    finishJob(j, now, entries[j.town])
  end
end

local function runMeasure(now : number, state : GameScriptState<TownControlState>)
  if measureStopped or now < nextMeasureMs then return end
  nextMeasureMs = now + config.MEASURE_STEP_DAYS * dayMs()
  local ok, err = pcall(function() : string
    local saved = state:get()
    measureStep(now, saved and saved.towns or {})
    return ""
  end)
  if not ok then
    measureStopped = true
    say(measure.problem("measuring stopped: " .. tostring(err)))
  end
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
    if not stopped then subscribe(state) end
    if dt == 0.0 then return end
    ticks = ticks + 1
    local timeOk, now = pcall(gameTimeMs)
    if not timeOk then return end
    if not stopped then
      local ok, err = pcall(function() : string
        if (now as number) < nextStepMs then return "" end
        nextStepMs = (now as number) + config.STEP_DAYS * dayMs()
        runStep(state, now as number)
        return ""
      end)
      if not ok then fail(state, err) end
    end
    local at = now as number
    pcall(runLaterTraces, at)
    runMeasure(at, state)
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
