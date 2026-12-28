-- ENGINE: the upgrade-log test build (never merged). Logs, with prefix TUPG:
--   test 1 (buildings): every town building at the start of a phase, then each week the buildings that are new, gone, or
--     changed level, capacity or type, with distance from the town centre, and each town's target and built capacity;
--   test 2 (freight): for towns with a station whose cargo catchment holds a shop, each shop's deliveries, distance to
--     the station and whether it is in the catchment, beside the town-wide supply figures.
-- Phase A: development as the game has it. Phase B: development switched off, nothing else sent (no growth requests).
-- The phases run automatically: a year each (a mod option from earlier builds is ignored). State is shared by the copies of this script, so every
-- log line is gated by it: the copy that finds a thing due marks it done first and is the only one that logs it.
local ul = ug_require "danielschaffer_town_rci::/town_rci/upgrade_log.tl" as TownUpgradeLog
local demand = ug_require "danielschaffer_town_rci::/town_rci/demand.tl" as TownRciDemand
local entity_util = ug_require "::/scripts/entity_util.tl" as EntityUtil
local town_util = ug_require "::/game_mechanics/towns/town_util.tl" as TownUtil

local STEP_DAYS <const> = 0.5
local LOG_DAYS <const> = 7
local STATION_RADIUS <const> = 1200
local BAND_METRES <const> = 100
local BANDS <const> = 8
local COMMIT <const> = "57937bf"   -- the commit of the code (this line is the only change in the stamp commit on top of it)

local nextStepMs : number = 0
local typeByConstruction : {string : integer} = {}   -- cache only: a construction's land use does not change

local clock : function() : number = (os ~= nil and os.clock) or function() : number return 0 end

local function say(text : string)
  print(text)
end

local function gameTimeMs() : number
  return (api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME) as Engine.Component.GameTime).gameTime
end

local function dateOf(now : number) : string
  return api.util.formatDate(api.engine.util.getCalendarDate(now), api.type.enum.DateFormat.SHORT)
end

local function listTowns() : {Engine.Entity}
  local towns : {Engine.Entity} = {}
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity) towns[#towns + 1] = e end, api.type.ComponentType.TOWN)
  table.sort(towns, function(a : Engine.Entity, b : Engine.Entity) : boolean return (a as integer) < (b as integer) end)
  return towns
end

local function townOf(e : Engine.Entity) : Engine.Component.Town
  return api.engine.getComponent(e, api.type.ComponentType.TOWN) as Engine.Component.Town
end

-- One building as it is now. The type is the land use of its construction (industry buildings may have no person
-- capacity); the position and distance are kept from `known` when the building was seen before.
local function readBuilding(id : integer, cx : number, cy : number, known : UpgradeBuilding) : UpgradeBuilding
  local tb = api.engine.getComponent(id as Engine.Entity, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
  local capacity = 0
  if tb.personCapacity ~= nil and (tb.personCapacity as integer) >= 0 then
    local pc = api.engine.getComponent(tb.personCapacity, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
    capacity = pc.capacity
  end
  local construction = api.engine.getComponent(tb.construction, api.type.ComponentType.CONSTRUCTION) as Engine.Component.Construction
  local kind = typeByConstruction[construction.fileName]
  if kind == nil then
    kind = api.res.constructionRep.get(api.res.constructionRep.find(construction.fileName)).townBuildingParams.landUseType as integer
    typeByConstruction[construction.fileName] = kind
  end
  local x, y, dist = 0, 0, 0
  if known then
    x, y, dist = known.x, known.y, known.dist
  else
    local at = entity_util.getPosition(id as Engine.Entity)
    x, y = math.floor(at.x + 0.5), math.floor(at.y + 0.5)
    dist = math.floor(math.sqrt((at.x - cx) ^ 2 + (at.y - cy) ^ 2) + 0.5)
  end
  return { type = kind, level = tb.level, capacity = math.floor(capacity + 0.5), x = x, y = y, dist = dist }
end

-- ---- test 1: buildings ---------------------------------------------------------------------------------------------

local function logTown(e : Engine.Entity, current : {integer : UpgradeBuilding}, count : integer)
  local town = townOf(e)
  local util = api.engine.util.town
  local target : {number} = {}
  for i = 1, 3 do target[i] = town.initialLandUseCapacities[i] * town.sizeFactors[i] end
  local built = demand.totals(util.computeActualTownBuildingCapacityPerType(e)) as {number}
  local engineTarget = demand.totals(util.computeWeightedTargetTownBuildingCapacityPerType(e)) as {number}
  local list : {UpgradeBuilding} = {}
  for _, b in pairs(current) do list[#list + 1] = b end
  say(string.format("%s TOWN town=%d name=%s buildings=%d development=%s target(homes,shops,industry)=%.0f/%.0f/%.0f engineTarget=%.0f/%.0f/%.0f built=%.0f/%.0f/%.0f",
    ul.PREFIX, e as integer, api.engine.util.getEntityName(e), count, tostring(town.developmentActive),
    target[1], target[2], target[3], engineTarget[1], engineTarget[2], engineTarget[3], built[1], built[2], built[3]))
  say(string.format("%s LEVELS town=%d by distance: %s", ul.PREFIX, e as integer, ul.bands(list, BAND_METRES, BANDS)))
end

-- Reads every building of every town, logs what changed since the last reading (or all of them when `dump`), and returns
-- the readings by town.
local function readBuildings(s : UpgradeLogState, towns : {Engine.Entity}) : {integer : {integer : UpgradeBuilding}}
  local map = api.engine.system.townBuildingSystem.getTown2BuildingMap()
  local out : {integer : {integer : UpgradeBuilding}} = {}
  for _, e in ipairs(towns) do
    local centre = entity_util.getPosition(e)
    local before = s.buildings[e as integer]
    local current : {integer : UpgradeBuilding} = {}
    local count = 0
    for _, b in ipairs(map[e] or {}) do
      local id = b as integer
      current[id] = readBuilding(id, centre.x, centre.y, before and before[id])
      count = count + 1
    end
    if before ~= nil then
      for _, c in ipairs(ul.diff(before, current)) do say(ul.changeLine(e as integer, c)) end
    end
    if before == nil or s.dump then
      local ids : {integer} = {}
      for id, _ in pairs(current) do ids[#ids + 1] = id end
      table.sort(ids)
      for _, id in ipairs(ids) do say(ul.buildingLine(e as integer, id, current[id])) end
    end
    logTown(e, current, count)
    out[e as integer] = current
  end
  return out
end

-- ---- test 2: freight coverage --------------------------------------------------------------------------------------

-- One town's freight reading. A shop whose stock list can't be read is skipped and counted; a town that fails does not
-- stop the others (see logFreight).
local function logTownFreight(e : Engine.Entity, now : number, readings : {integer : {integer : UpgradeBuilding}})
  local commercial = api.type["enum"].LandUseType.COMMERCIAL
  do
    local centre = entity_util.getPosition(e)
    local shops : {integer : UpgradeBuilding} = {}
    local shopCount = 0
    for id, b in pairs(readings[e as integer]) do
      if b.type == 1 then shops[id] = b; shopCount = shopCount + 1 end
    end
    -- Stations near the town whose cargo catchment holds at least one of its shops, by the building or by its stock list.
    local stationsByShop : {integer : {integer}} = {}
    local stations : {integer} = {}
    -- A shop's deliveries are read from its stock list (TOWN_BUILDING.stockList). The building itself has no STOCK_LIST
    -- component, so asking it throws; a shop without a usable list is skipped.
    local shopIds : {integer} = {}
    for id, _ in pairs(shops) do shopIds[#shopIds + 1] = id end
    table.sort(shopIds)
    local stockOf, skipped = ul.readEach(shopIds, function(id : integer) : any
      local tb = api.engine.getComponent(id as Engine.Entity, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
      local list = tb.stockList
      if list == nil or (list as integer) < 0 then return nil end
      if api.engine.getComponent(list, api.type.ComponentType.STOCK_LIST) == nil then return nil end
      return list as integer
    end) as ({integer : integer}, integer)
    local found = api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(centre.x, centre.y), STATION_RADIUS, api.type.ComponentType.STATION)
    local catchmentLines : {string} = {}
    for _, st in ipairs(found) do
      local items = api.engine.system.catchmentAreaSystem.getStationCatchables(st, true)
      local member : {integer : boolean} = {}
      for _, item in ipairs(items) do member[item as integer] = true end
      local inTown = 0
      for id, stock in pairs(stockOf) do
        if member[id] or member[stock] then
          inTown = inTown + 1
          stationsByShop[id] = stationsByShop[id] or {}
          table.insert(stationsByShop[id], st as integer)
        end
      end
      if inTown == 0 and #items > 0 then
        -- Nothing matched: what the catchables are, as the nearest usable thing to a shop match.
        local kinds : {string} = {}
        for i = 1, math.min(3, #items) do
          local tb = api.engine.getComponent(items[i], api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
          kinds[#kinds + 1] = string.format("%d(%s)", items[i] as integer, tb and ("building of town " .. tostring(tb.town as integer)) or "no TOWN_BUILDING")
        end
        say(string.format("%s CATCHABLES town=%d station=%d holds %d cargo catchables, none a shop of this town; first: %s", ul.PREFIX, e as integer, st as integer, #items, table.concat(kinds, " ")))
      end
      if inTown > 0 then
        stations[#stations + 1] = st as integer
        local at = entity_util.getPosition(st)
        catchmentLines[#catchmentLines + 1] = string.format("%s CATCHMENT town=%d station=%d at=(%.0f,%.0f) cargoCatchables=%d shopsOfTown=%d of %d shops",
          ul.PREFIX, e as integer, st as integer, at.x, at.y, #items, inTown, shopCount)
      end
    end

    if #stations > 0 then
      say(string.format("%s FREIGHT town=%d name=%s date=%s: %d stations catch shops", ul.PREFIX, e as integer, api.engine.util.getEntityName(e), dateOf(now), #stations))
      for _, line in ipairs(catchmentLines) do say(line) end
      local supply : {string} = {}
      local cargoIds : {integer} = {}
      for _, row in ipairs(town_util.getCargoSupplyDemandsLandUse(e, commercial)) do
        local id = row.cargoTypeId as integer
        cargoIds[#cargoIds + 1] = id
        supply[#supply + 1] = string.format("%s(%d) supply=%d demand=%d", api.res.cargoTypeRep.get(id as CargoTypeId).name, id, row.supply, row.demand)
      end
      say(string.format("%s TOWNSUPPLY town=%d commercial (getCargoSupplyAndLimit): %s", ul.PREFIX, e as integer, table.concat(supply, "; ")))

      -- Each shop that is in a catchment or has had deliveries; the rest are counted. Deliveries are the game's figures per year.
      local usable : {integer} = {}
      for _, id in ipairs(shopIds) do
        if stockOf[id] ~= nil then usable[#usable + 1] = id end
      end
      -- Each shop is read on its own: its line as text, or false when it is quiet.
      local lines, failed = ul.readEach(usable, function(id : integer) : any
        local stock = stockOf[id] as Engine.Entity
        local delivered = api.engine.util.stock.getCargoDeliveredPerYear(stock)
        local nearby = stationsByShop[id]
        if nearby == nil and delivered == 0 then
          return false
        else          local b = shops[id]
          local per : {string} = {}
          for _, cargo in ipairs(cargoIds) do
            local n = api.engine.util.stock.getCargoTypeDeliveredPerYear(stock, cargo as CargoTypeId)
            if n > 0 then per[#per + 1] = string.format("%d=%d", cargo, n) end
          end
          local far : {string} = {}
          for _, st in ipairs(stations) do
            local at = entity_util.getPosition(st as Engine.Entity)
            far[#far + 1] = string.format("%d:%.0fm", st, math.sqrt((at.x - b.x) ^ 2 + (at.y - b.y) ^ 2))
          end
          return string.format("%s SHOP town=%d id=%d at=(%d,%d) level=%d capacity=%d inCatchment=%s by=%s deliveredPerYear=%d byCargo=%s distanceToStations=%s",
            ul.PREFIX, e as integer, id, b.x, b.y, b.level, b.capacity, nearby and "yes" or "no",
            nearby and table.concat((function() : {string } local t : {string} = {}; for _, st in ipairs(nearby) do t[#t + 1] = tostring(st) end; return t end)(), ",") or "-",
            delivered, #per > 0 and table.concat(per, ",") or "none", table.concat(far, " "))
        end
      end) as ({integer : any}, integer)
      local quiet = 0
      for _, id in ipairs(usable) do
        local line = lines[id]
        if line == false then quiet = quiet + 1 elseif line ~= nil then say(line as string) end
      end
      say(string.format("%s SHOPS town=%d %d shops outside every catchment and without deliveries (not listed); %d of %d shops skipped (no readable stock list %d, read failed %d)",
        ul.PREFIX, e as integer, quiet, skipped + failed, shopCount, skipped, failed))
    end
  end
end

-- Each town on its own: one that throws is logged and the next is still read.
local function logFreight(towns : {Engine.Entity}, now : number, readings : {integer : {integer : UpgradeBuilding}})
  for _, e in ipairs(towns) do
    local ok, err = pcall(function() : string logTownFreight(e, now, readings); return "" end)
    if not ok then say(string.format("%s ERROR the freight reading of town=%d failed: %s", ul.PREFIX, e as integer, tostring(err))) end
  end
end

-- ---- phases and the weekly reading ---------------------------------------------------------------------------------

-- Development by phase (ul.developmentChanges): A turns it on for every town at its start, B switches it off, DONE puts
-- each town back as it was before the test. Logs how many towns each switch touched.
local function applyPhase(s : UpgradeLogState, towns : {Engine.Entity}, phase : string, changed : boolean)
  local current : {integer : boolean} = {}
  for _, e in ipairs(towns) do
    local active = townOf(e).developmentActive
    if s.original[e as integer] == nil then s.original[e as integer] = active end
    current[e as integer] = active
  end
  local wanted = ul.developmentChanges(phase, changed, current, s.original)
  local on, off = 0, 0
  for id, value in pairs(wanted) do
    api.cmd.sendCommand(api.cmd.makeTownSetDevelopmentActiveCmd(id as Engine.Entity, value))
    if value then on = on + 1 else off = off + 1 end
  end
  if changed or on > 0 or off > 0 then
    local wasOn = 0
    for _, active in pairs(current) do if active then wasOn = wasOn + 1 end end
    say(string.format("%s DEVELOPMENT phase=%s: switched on %d, switched off %d of %d towns (%d were on before)", ul.PREFIX, phase, on, off, #towns, wasOn))
  end
end

local function step(state : GameScriptState<UpgradeLogState>, now : number)
  local s = state:get()
  if s == nil or s.startMs == nil then
    s = { startMs = now, phase = "", nextLogMs = now, dump = true, original = {}, buildings = {} }
    state:set(s)
  end
  local phase = ul.phase(now - s.startMs, api.util.getDefaultYearDuration())
  local towns = listTowns()

  local changed = phase ~= s.phase
  if changed then
    -- The copy that gets here first marks the change and logs it; the others then see the same phase.
    say(string.format("%s PHASE %s -> %s at %s (game day %.0f) build=%s commit=%s",
      ul.PREFIX, s.phase == "" and "start" or s.phase, phase, dateOf(now), now / api.util.getDefaultDayDuration(), ul.BUILD, COMMIT))
    s.phase = phase
    s.dump = true
    s.nextLogMs = now
    state:set(s)
  end

  applyPhase(s, towns, phase, changed)
  if phase == "DONE" or now < s.nextLogMs then
    state:set(s)
    return
  end

  s.nextLogMs = now + LOG_DAYS * api.util.getDefaultDayDuration()
  local dump = s.dump
  state:set(s)
  local started = clock()
  local readings = readBuildings(s, towns)
  s.buildings = readings
  s.dump = false
  state:set(s)
  -- Test 2 reads engine calls not tried in game before; if one throws, the buildings log above still stands.
  local ok, err = pcall(function() : string logFreight(towns, now, readings); return "" end)
  if not ok then say(string.format("%s ERROR the freight reading failed: %s", ul.PREFIX, tostring(err))) end
  say(string.format("%s WEEK phase=%s date=%s read %d towns%s in %.0f ms", ul.PREFIX, phase, dateOf(now), #towns, dump and " (full listing)" or "", (clock() - started) * 1000))
end

local ret : GameScript<UpgradeLogState> = {
  update = function(_userParams : table, state : GameScriptState<UpgradeLogState>, dt : number) : any
    if dt == 0.0 then return end
    local now = gameTimeMs()
    if now < nextStepMs then return end
    nextStepMs = now + STEP_DAYS * api.util.getDefaultDayDuration()
    step(state, now)
  end,
  handleEvent = function() : any
    return nil
  end,
}

return ret
