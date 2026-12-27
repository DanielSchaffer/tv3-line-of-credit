-- EXPERIMENT (town-growth-test), ENGINE: can one town keep gaining buildings with no new streets?
-- Turns the chosen town's own development off, then calls makeTownDevelopAtCmd(position, false, true) along its
-- existing streets. Settings: growth_config.tl. Decisions and log text: growth.tl. Log prefix: TGTEST.
-- Edits no road and touches no other town. ENABLED = false restores the town's development.
local config = ug_require "danielschaffer_town_rci::/town_rci/growth_config.tl" as TownGrowthTestConfig
local growth = ug_require "danielschaffer_town_rci::/town_rci/growth.tl" as TownGrowthTest
local demand = ug_require "danielschaffer_town_rci::/town_rci/demand.tl" as TownRciDemand
local entity_util = ug_require "::/scripts/entity_util.tl" as EntityUtil

local STATE_VERSION <const> = 1

-- Cache only: game scripts run in several Lua states, so durable data lives in the script state.
local announced = false
local stopped = false

local function say(text : string)
  print(text)
end

local function findTown(name : string) : Engine.Entity
  if name == "" then return nil end
  local found : Engine.Entity = nil
  api.engine.forEachEntityWithComponent(function(entity : Engine.Entity)
    if found == nil and api.engine.util.getEntityName(entity) == name then found = entity end
  end, api.type.ComponentType.TOWN)
  return found
end

local function townComponent(town : Engine.Entity) : Engine.Component.Town
  return api.engine.getComponent(town, api.type.ComponentType.TOWN) as Engine.Component.Town
end

local function copy(values : {number}) : {number}
  local out : {number} = {}
  for i, v in ipairs(values) do out[i] = v end
  return out
end

-- Street edges within `radius` of a point. Base example: api.engine.util.octree.findEntitiesInCircle(pos, radius,
-- BASE_EDGE) in mission/tutorial/tutorial_story_util.tl. Track edges are filtered out.
local function addStreetEdgesNear(x : number, y : number, radius : number, into : {Engine.Entity : boolean})
  local found = api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(x, y), radius, api.type.ComponentType.BASE_EDGE)
  for _, edge in ipairs(found) do
    local street : Engine.Component.BaseEdgeStreet = api.engine.getComponent(edge, api.type.ComponentType.BASE_EDGE_STREET)
    if street ~= nil then into[edge] = true end
  end
end

local function sortedKeys(set : {Engine.Entity : boolean}) : {Engine.Entity}
  local out : {Engine.Entity} = {}
  for edge, _ in pairs(set) do out[#out + 1] = edge end
  table.sort(out, function(a : Engine.Entity, b : Engine.Entity) : boolean return (a as integer) < (b as integer) end)
  return out
end

local function midpoint(edge : Engine.Entity) : Vec2f
  local e = api.engine.getComponent(edge, api.type.ComponentType.BASE_EDGE) as Engine.Component.BaseEdge
  if e == nil then return nil end
  return api.type.Vec2f.new((e.position0.x + e.position1.x) / 2, (e.position0.y + e.position1.y) / 2)
end

-- The town's own street segments: those within NEAR_BUILDING_RADIUS of one of its buildings
-- (townBuildingSystem.getTown2BuildingMap, as in gui/hud/marketing_display.script.tl). Also returns how many
-- street segments lie within TOWN_RADIUS of the town centre, which includes streets that have no building yet.
local function townStreets(town : Engine.Entity) : {Engine.Entity}, integer
  local own : {Engine.Entity : boolean} = {}
  for _, building in ipairs(api.engine.system.townBuildingSystem.getTown2BuildingMap()[town] or {}) do
    local at = entity_util.getPosition(building)
    if at ~= nil then addStreetEdgesNear(at.x, at.y, config.NEAR_BUILDING_RADIUS, own) end
  end
  local inRadius : {Engine.Entity : boolean} = {}
  local centre = entity_util.getPosition(town)
  if centre ~= nil then addStreetEdgesNear(centre.x, centre.y, config.TOWN_RADIUS, inRadius) end
  local count = 0
  for _ in pairs(inRadius) do count = count + 1 end
  local list = sortedKeys(own)
  if #list == 0 then list = sortedKeys(inRadius) end
  return list, count
end

local function buildingCount(town : Engine.Entity) : integer
  local list = api.engine.system.townBuildingSystem.getTown2BuildingMap()[town]
  return list and #list or 0
end

local function takeSample(s : TownGrowthTestState, town : Engine.Entity, segments : integer, radiusSegments : integer, kind : string, gameTime : number) : TownGrowthTest.Sample
  local util = api.engine.util.town
  local built = demand.totals(util.computeActualTownBuildingCapacityPerType(town))
  local target = demand.totals(util.computeWeightedTargetTownBuildingCapacityPerType(town))
  local component = townComponent(town)
  return {
    cycle = s.cycle,
    kind = kind,
    date = api.util.formatDate(api.engine.util.getCalendarDate(gameTime), api.type.enum.DateFormat.SHORT),
    segments = segments,
    radiusSegments = radiusSegments,
    buildings = buildingCount(town),
    target = target,
    built = built,
    size = copy(component.sizeFactors),
    developmentActive = component.developmentActive,
    developCalls = s.developCalls,
    sizeCalls = s.sizeCalls,
  }
end

-- Puts the town back as the experiment found it. Returns a cleared state.
local function restore(s : TownGrowthTestState, why : string) : TownGrowthTestState
  local town = s.townEntity
  if town ~= nil and api.engine.entityExists(town) then
    if s.developmentDisabledByUs then
      api.cmd.sendCommand(api.cmd.makeTownSetDevelopmentActiveCmd(town, true))
    end
    if s.sizeDriven and s.sizeStart then
      api.cmd.sendCommand(api.cmd.makeTownUpdateSizeCmd(town, s.sizeStart, false))
    end
  end
  say(string.format("%s RESTORED %s: development back on=%s, size back to start=%s (%s)",
    growth.PREFIX, s.townName or "?", tostring(s.developmentDisabledByUs == true), tostring(s.sizeDriven == true), why))
  return { version = STATE_VERSION, cycle = 0, cursor = 0, developCalls = 0, sizeCalls = 0 }
end

-- One cycle. Raises on an engine error; the caller stops the experiment.
local function runCycle(s : TownGrowthTestState, state : GameScriptState<TownGrowthTestState>, wanted : Engine.Entity)
  local gameTime = (api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME) as Engine.Component.GameTime).gameTime
  local intervalMs = config.INTERVAL_DAYS * api.util.getDefaultDayDuration()
  if not growth.isDue(gameTime, s.lastRunMs, intervalMs) then return end

  local component = townComponent(wanted)

  -- Start. Every engine read that can fail comes before the first command, and the state is saved right after it.
  s.cycle = s.cycle + 1
  local streets, radiusSegments = townStreets(wanted)
  local driveSize = config.DEVELOPMENT_OFF and config.DRIVE_SIZE
  local kind = growth.cycleKind(s.cycle, driveSize, config.SIZE_EVERY_N_CYCLES)
  -- Sampled before this cycle's calls: the effect of earlier calls shows up here.
  local sample = takeSample(s, wanted, #streets, radiusSegments, kind, gameTime)

  if s.townEntity == nil then
    s.townEntity = wanted
    s.townName = config.TOWN_NAME
    s.sizeStart = copy(component.sizeFactors)
    s.sizeNow = copy(component.sizeFactors)
    say(string.format("%s START %s mode=%s", growth.PREFIX, s.townName,
      config.DEVELOPMENT_OFF and "development OFF, DevelopAt only" or "development ON, DevelopAt added"))
  end
  if config.DEVELOPMENT_OFF and component.developmentActive then
    s.developmentDisabledByUs = true
    state:set(s)
    api.cmd.sendCommand(api.cmd.makeTownSetDevelopmentActiveCmd(wanted, false))
  elseif not config.DEVELOPMENT_OFF and s.developmentDisabledByUs then
    api.cmd.sendCommand(api.cmd.makeTownSetDevelopmentActiveCmd(wanted, true))
    s.developmentDisabledByUs = false
  end
  s.lastRunMs = gameTime

  if kind == "size" then
    local nextSize, changed = growth.nextSizeFactors(s.sizeNow, s.sizeStart, config.SIZE_STEP, config.SIZE_MAX_GAIN)
    if changed then
      s.sizeDriven = true
      state:set(s)
      api.cmd.sendCommand(api.cmd.makeTownUpdateSizeCmd(wanted, nextSize, false))
      s.sizeNow = nextSize
      s.sizeCalls = s.sizeCalls + 1
    end
  else
    local picks, cursor = growth.pickBatch(#streets, s.cursor, config.BATCH_SIZE)
    for _, index in ipairs(picks) do
      local at = midpoint(streets[index])
      if at ~= nil then
        api.cmd.sendCommand(api.cmd.makeTownDevelopAtCmd(at, config.DEVELOP_STREETS, config.UPGRADE_BUILDINGS))
        s.developCalls = s.developCalls + 1
      end
    end
    s.cursor = cursor
  end

  -- The first sample is the "before"; its call counts are zero.
  if s.first == nil then
    local before : TownGrowthTest.Sample = {}
    for k, v in pairs(sample as table) do (before as table)[k] = v end
    s.first = before
  end
  sample.developCalls, sample.sizeCalls = s.developCalls, s.sizeCalls
  say(growth.sampleLine(sample))
  say(growth.summaryLine(s.first, sample))
  state:set(s)
end

local ret : GameScript<TownGrowthTestState> = {
  update = function(_userParams : table, state : GameScriptState<TownGrowthTestState>, dt : number) : any
    if dt == 0.0 or stopped then return end

    local s = state:get()
    if s == nil or s.version ~= STATE_VERSION then
      s = { version = STATE_VERSION, cycle = 0, cursor = 0, developCalls = 0, sizeCalls = 0 }
    end

    local ok, err = pcall(function() : string
      local wanted = config.ENABLED and findTown(config.TOWN_NAME) or nil
      if s.townEntity ~= nil and s.townEntity ~= wanted then
        s = restore(s, config.ENABLED and "town changed or missing" or "ENABLED is false")
        state:set(s)
      end
      if wanted == nil then
        if not announced then
          announced = true
          say(string.format("%s idle: ENABLED=%s TOWN_NAME=%q", growth.PREFIX, tostring(config.ENABLED), config.TOWN_NAME))
        end
        return ""
      end
      runCycle(s, state, wanted)
      return ""
    end)
    if not ok then
      -- Stop for this session (until the save is reloaded) rather than raising on every update.
      stopped = true
      say(string.format("%s ERROR %s: %s. Experiment stopped for this session.", growth.PREFIX, s.townName or config.TOWN_NAME, tostring(err)))
      local restored, restoreErr = pcall(function() : string state:set(restore(s, "after error")); return "" end)
      if not restored then say(string.format("%s ERROR restore failed: %s", growth.PREFIX, tostring(restoreErr))) end
    end
  end,

  handleEvent = function(_userParams : table, _state : GameScriptState<TownGrowthTestState>, _src : string, _id : string, _name : string, _param : any) : any
    return nil
  end,
}

return ret
