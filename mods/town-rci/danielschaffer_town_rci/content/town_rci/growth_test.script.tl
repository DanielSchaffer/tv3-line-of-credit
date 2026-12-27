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

-- Midpoints of the street segments within TOWN_RADIUS of the town centre, in a stable order.
local function townSegments(town : Engine.Entity) : {Vec2f}, integer
  local out : {Vec2f} = {}
  local centre = entity_util.getPosition(town)
  if centre == nil then return out, 0 end
  local radius2 = config.TOWN_RADIUS * config.TOWN_RADIUS
  local edges = api.engine.getEntitiesWithComponent(api.type.ComponentType.BASE_EDGE_STREET)
  table.sort(edges, function(a : Engine.Entity, b : Engine.Entity) : boolean return (a as integer) < (b as integer) end)
  for _, edge in ipairs(edges) do
    local e = api.engine.getComponent(edge, api.type.ComponentType.BASE_EDGE) as Engine.Component.BaseEdge
    if e then
      local x = (e.position0.x + e.position1.x) / 2
      local y = (e.position0.y + e.position1.y) / 2
      local dx, dy = x - centre.x, y - centre.y
      if dx * dx + dy * dy <= radius2 then out[#out + 1] = api.type.Vec2f.new(x, y) end
    end
  end
  return out, #out
end

local function buildingCount(town : Engine.Entity) : integer
  local list = api.engine.system.townBuildingSystem.getTown2BuildingMap()[town]
  return list and #list or 0
end

local function takeSample(s : TownGrowthTestState, town : Engine.Entity, segments : integer, kind : string, gameTime : number) : TownGrowthTest.Sample
  local util = api.engine.util.town
  local built = demand.totals(util.computeActualTownBuildingCapacityPerType(town))
  local target = demand.totals(util.computeWeightedTargetTownBuildingCapacityPerType(town))
  local component = townComponent(town)
  return {
    cycle = s.cycle,
    kind = kind,
    date = api.util.formatDate(api.engine.util.getCalendarDate(gameTime), api.type.enum.DateFormat.SHORT),
    segments = segments,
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

local ret : GameScript<TownGrowthTestState> = {
  update = function(_userParams : table, state : GameScriptState<TownGrowthTestState>, dt : number) : any
    if dt == 0.0 then return end

    local s = state:get()
    if s == nil or s.version ~= STATE_VERSION then
      s = { version = STATE_VERSION, cycle = 0, cursor = 0, developCalls = 0, sizeCalls = 0 }
    end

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
      return
    end

    local gameTime = (api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME) as Engine.Component.GameTime).gameTime
    local intervalMs = config.INTERVAL_DAYS * api.util.getDefaultDayDuration()
    if not growth.isDue(gameTime, s.lastRunMs, intervalMs) then return end

    local component = townComponent(wanted)

    -- Start, or follow a change of DEVELOPMENT_OFF.
    if s.townEntity == nil then
      s.townEntity = wanted
      s.townName = config.TOWN_NAME
      s.sizeStart = copy(component.sizeFactors)
      s.sizeNow = copy(component.sizeFactors)
      say(string.format("%s START %s mode=%s", growth.PREFIX, s.townName,
        config.DEVELOPMENT_OFF and "development OFF, DevelopAt only" or "development ON, DevelopAt added"))
    end
    if config.DEVELOPMENT_OFF and component.developmentActive then
      api.cmd.sendCommand(api.cmd.makeTownSetDevelopmentActiveCmd(wanted, false))
      s.developmentDisabledByUs = true
    elseif not config.DEVELOPMENT_OFF and s.developmentDisabledByUs then
      api.cmd.sendCommand(api.cmd.makeTownSetDevelopmentActiveCmd(wanted, true))
      s.developmentDisabledByUs = false
    end

    s.cycle = s.cycle + 1
    s.lastRunMs = gameTime
    local segmentPoints, segments = townSegments(wanted)
    local driveSize = config.DEVELOPMENT_OFF and config.DRIVE_SIZE
    local kind = growth.cycleKind(s.cycle, driveSize, config.SIZE_EVERY_N_CYCLES)

    -- Sampled before this cycle's calls: the effect of earlier calls shows up here.
    local sample = takeSample(s, wanted, segments, kind, gameTime)

    if kind == "size" then
      local nextSize, changed = growth.nextSizeFactors(s.sizeNow, s.sizeStart, config.SIZE_STEP, config.SIZE_MAX_GAIN)
      if changed then
        api.cmd.sendCommand(api.cmd.makeTownUpdateSizeCmd(wanted, nextSize, false))
        s.sizeNow = nextSize
        s.sizeDriven = true
        s.sizeCalls = s.sizeCalls + 1
      end
    else
      local picks, cursor = growth.pickBatch(#segmentPoints, s.cursor, config.BATCH_SIZE)
      for _, index in ipairs(picks) do
        api.cmd.sendCommand(api.cmd.makeTownDevelopAtCmd(segmentPoints[index], config.DEVELOP_STREETS, config.UPGRADE_BUILDINGS))
        s.developCalls = s.developCalls + 1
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
  end,

  handleEvent = function(_userParams : table, _state : GameScriptState<TownGrowthTestState>, _src : string, _id : string, _name : string, _param : any) : any
    return nil
  end,
}

return ret
