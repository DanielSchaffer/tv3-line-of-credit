-- ENGINE: the delivery-probe test build (never merged). Read only: it sends no command. Log prefix TDLV.
-- Picks one town (the highest commercial supply among towns with a station whose cargo catchment holds a shop) and,
-- every READ_DAYS game days for READINGS readings, logs every candidate per-shop delivery reading side by side for a
-- sample of shops, a tally over all the town's shops (in and outside the catchments, and by distance to a station),
-- and the town-wide figures. Deliveries are also counted from the OnCalcTicketPrice event, for every town.
-- Pure part: delivery_probe.tl. State is shared by the copies of the script, so each reading is gated by saved state.
local probe = ug_require "danielschaffer_town_rci::/town_rci/delivery_probe.tl" as DeliveryProbe
local entity_util = ug_require "::/scripts/entity_util.tl" as EntityUtil

local READ_DAYS <const> = 7
local READINGS <const> = 16
local STATION_RADIUS <const> = 1500
local BAND_METRES <const> = 100
local BANDS <const> = 6
local SAMPLE_NEAR <const> = 6
local SAMPLE_FAR <const> = 3
local SAMPLE_OUT <const> = 4
local SAMPLE_MAX <const> = 20
local COMMIT <const> = "11db776"   -- the commit of the code (this line is the only change in the stamp commit on top of it)

local subscribed = false
local nextStepMs : number = 0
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

local function cargoName(id : integer) : string
  return api.res.cargoTypeRep.get(id as CargoTypeId).name
end

local function hasStockList(e : Engine.Entity) : boolean
  return e ~= nil and (e as integer) >= 0 and api.engine.getComponent(e, api.type.ComponentType.STOCK_LIST) ~= nil
end

-- Shops of a town: id -> TOWN_BUILDING. Shops are the buildings whose PERSON_CAPACITY type is commercial (1).
local function shopsOf(town : Engine.Entity) : {integer : Engine.Component.TownBuilding}
  local map = api.engine.system.townBuildingSystem.getTown2BuildingMap()
  local out : {integer : Engine.Component.TownBuilding} = {}
  for _, b in ipairs(map[town] or {}) do
    local tb = api.engine.getComponent(b, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
    local pc = api.engine.getComponent(tb.personCapacity, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
    if pc ~= nil and pc.type == api.type["enum"].LandUseType.COMMERCIAL then out[b as integer] = tb end
  end
  return out
end

-- Stations near the town whose cargo catchment holds a shop of it (by the building or its stock list): the station
-- ids, and per shop the stations that catch it.
local function catchment(town : Engine.Entity, shops : {integer : Engine.Component.TownBuilding}) : {integer}, {integer : {integer}}
  local centre = entity_util.getPosition(town)
  local found = api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(centre.x, centre.y), STATION_RADIUS, api.type.ComponentType.STATION)
  local stations : {integer} = {}
  local byShop : {integer : {integer}} = {}
  for _, st in ipairs(found) do
    local member : {integer : boolean} = {}
    for _, item in ipairs(api.engine.system.catchmentAreaSystem.getStationCatchables(st, true)) do member[item as integer] = true end
    local any = false
    for id, tb in pairs(shops) do
      if member[id] or member[tb.stockList as integer] then
        any = true
        byShop[id] = byShop[id] or {}
        table.insert(byShop[id], st as integer)
      end
    end
    if any then stations[#stations + 1] = st as integer end
  end
  table.sort(stations)
  return stations, byShop
end

local function commercialSupply(town : Engine.Entity) : {CargoTypeId : {number, number, integer}}
  return api.engine.system.townBuildingSystem.getCargoSupplyAndLimit(town, api.type["enum"].LandUseType.COMMERCIAL)
end

-- The town to read: the highest summed commercial supply among towns with a station catching one of their shops.
local function pickTown() : integer
  local towns : {Engine.Entity} = {}
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity) towns[#towns + 1] = e end, api.type.ComponentType.TOWN)
  local supplyOf : {integer : number} = {}
  for _, e in ipairs(towns) do
    local sum = 0.0
    for _, row in pairs(commercialSupply(e)) do sum = sum + row[1] end
    supplyOf[e as integer] = sum
  end
  table.sort(towns, function(a : Engine.Entity, b : Engine.Entity) : boolean
    if supplyOf[a as integer] ~= supplyOf[b as integer] then return supplyOf[a as integer] > supplyOf[b as integer] end
    return (a as integer) < (b as integer)
  end)
  for _, e in ipairs(towns) do
    local stations = catchment(e, shopsOf(e))
    if #stations > 0 then
      say(string.format("%s TOWN picked town=%d name=%s commercialSupply=%.0f stations=%d", probe.PREFIX, e as integer,
        api.engine.util.getEntityName(e), supplyOf[e as integer], #stations))
      return e as integer
    end
  end
  return -1
end

-- Engine errors per candidate key since the script was loaded; logged with each reading. Cache only.
local readErrors : {string : integer} = {}

-- Every stock-list candidate read from one entity, keys suffixed with `suffix`. Each candidate is read on its own, so
-- one that throws is left out (logged as `-`) and the others still count.
local function readStock(e : Engine.Entity, suffix : string, values : {string : number})
  local stock = api.engine.util.stock
  local list = api.engine.getComponent(e, api.type.ComponentType.STOCK_LIST) as Engine.Component.StockList
  local input = api.type.enum.StockListType.InputStock
  local inputs : {integer} = {}          -- 1-based indices of the input stocks
  local cargos : {CargoTypeId} = {}
  for i, st in ipairs(list.stocks) do
    if st.type == input then inputs[#inputs + 1] = i; cargos[#cargos + 1] = st.cargoType end
  end
  local function put(key : string, fn : function() : number)
    local ok, v = pcall(fn)
    if ok then
      values[key .. suffix] = v as number
    else
      readErrors[key] = (readErrors[key] or 0) + 1
    end
  end
  local function overInputs(fn : function(i : integer) : number) : function() : number
    return function() : number
      local sum = 0.0
      for _, i in ipairs(inputs) do sum = sum + fn(i) end
      return sum
    end
  end
  local function overCargo(fn : function(c : CargoTypeId) : number) : function() : number
    return function() : number
      local sum = 0.0
      for _, c in ipairs(cargos) do sum = sum + fn(c) end
      return sum
    end
  end
  local consumeFreq = overInputs(function(i : integer) : number return list.stockDatas[i].consumeFrequency end)
  put("stored", overInputs(function(i : integer) : number return api.engine.system.simEntityAtStockSystem.getStockCount(e, (i - 1) as StockId) end))
  put("consumeFreq", consumeFreq)
  -- The shop window's "Consumption Rating": consumeFrequency over the rules' capacity x factor x input amount.
  put("consumeRating", function() : number
    local max = 0.0
    for _, rule in ipairs(list.rules) do
      for j, amount in ipairs(rule.input[1] or {}) do
        if amount > 0 and list.stocks[j].type == input then max = max + rule.capacity * rule.consumptionFactor * amount end
      end
    end
    return max > 0 and consumeFreq() / max or 0
  end)
  put("consumedPerYear", overCargo(function(c : CargoTypeId) : number return stock.getCargoConsumedPerYear(e, c) end))
  put("deliveredPerYear", function() : number return stock.getCargoDeliveredPerYear(e) end)
  put("typeDeliveredPerYear", overCargo(function(c : CargoTypeId) : number return stock.getCargoTypeDeliveredPerYear(e, c) end))
  put("qualityCount", overInputs(function(i : integer) : number return api.engine.util.cargo.getCargoQualityDataForStock(e, (i - 1) as StockId).countTotal end))
  put("ruleApplies", function() : number
    local n = 0
    for _, rd in ipairs(list.ruleDatas) do n = n + #rd.applyHistory end
    return n
  end)
  put("thrownAway", function() : number return list.thrownAwayCargo end)
end

local function distance(ax : number, ay : number, b : Engine.Entity) : integer
  local at = entity_util.getPosition(b)
  return math.floor(math.sqrt((at.x - ax) ^ 2 + (at.y - ay) ^ 2) + 0.5)
end

-- One shop's reading. Stock calls are made only on an entity that has STOCK_LIST (they throw otherwise).
local function readShop(id : integer, tb : Engine.Component.TownBuilding, stations : {integer}, byShop : {integer : {integer}},
    events : {integer : integer}) : DeliveryProbeShop
  local building = id as Engine.Entity
  local listId = tb.stockList as integer
  local onBuilding, onList = hasStockList(building), listId ~= id and hasStockList(tb.stockList)
  local values : {string : number} = {}
  values.events = (events[id] or 0) + (listId ~= id and events[listId] or 0)
  if onBuilding then readStock(building, "", values) end
  if onList then readStock(tb.stockList, onBuilding and "@list" or "", values) end
  local at = entity_util.getPosition(building)
  local near = byShop[id] or stations
  local dist = -1
  for _, st in ipairs(near) do
    local d = distance(at.x, at.y, st as Engine.Entity)
    if dist < 0 or d < dist then dist = d end
  end
  local pc = api.engine.getComponent(tb.personCapacity, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
  return {
    id = id,
    listInfo = string.format("%d(building:%s,list:%s)", listId, onBuilding and "yes" or "no", listId == id and "same" or (onList and "yes" or "no")),
    x = math.floor(at.x + 0.5), y = math.floor(at.y + 0.5), level = tb.level, capacity = math.floor(pc.capacity + 0.5),
    inCatchment = byShop[id] ~= nil, stationDist = dist, values = values,
  }
end

local function logTownFigures(town : Engine.Entity)
  local parts : {string} = {}
  for cargo, row in pairs(commercialSupply(town)) do
    parts[#parts + 1] = string.format("%s(%d) supply=%s limit=%s third=%s", cargoName(cargo as integer), cargo as integer, tostring(row[1]), tostring(row[2]), tostring(row[3]))
  end
  say(string.format("%s TOWNSUPPLY town=%d commercial getCargoSupplyAndLimit: %s", probe.PREFIX, town as integer, table.concat(parts, "; ")))
  local half = math.floor(api.util.getDefaultYearDuration() / 2 + 0.5)
  local stats = api.engine.util.town.getTownDeliveriesStats(town, half, false, true)
  local dparts : {string} = {}
  for line, byCargo in pairs(stats) do
    for cargo, lt in pairs(byCargo) do
      dparts[#dparts + 1] = string.format("line%d/cargo%d late=%d total=%d", line as integer, cargo as integer, lt[1], lt[2])
    end
  end
  say(string.format("%s TOWNDELIVERIES town=%d getTownDeliveriesStats(half year, per cargo): %s", probe.PREFIX, town as integer, #dparts > 0 and table.concat(dparts, "; ") or "empty"))
  local sparts : {string} = {}
  for cargo, sc in pairs(api.engine.util.town.getTownStockCargo(town)) do
    sparts[#sparts + 1] = string.format("%s(%d) stock=%d capacity=%d", cargoName(cargo as integer), cargo as integer, sc[1], sc[2])
  end
  say(string.format("%s TOWNSTOCK town=%d getTownStockCargo: %s", probe.PREFIX, town as integer, #sparts > 0 and table.concat(sparts, "; ") or "empty"))
end

local function logEvents(s : DeliveryProbeState)
  local t = s.totals
  say(string.format("%s EVENTS since start: batches=%d items=%d toTownBuildings=%d toIndustries=%d toOther=%d noStockList=%d",
    probe.PREFIX, t.batches or 0, t.items or 0, t.townBuilding or 0, t.industry or 0, t.other or 0, t.noStock or 0))
  local towns : {integer} = {}
  for town, _ in pairs(s.townItems) do towns[#towns + 1] = town end
  table.sort(towns)
  for _, town in ipairs(towns) do
    say(string.format("%s EVENTTOWN town=%d name=%s items=%d", probe.PREFIX, town, api.engine.util.getEntityName(town as Engine.Entity), s.townItems[town]))
  end
end

local function reading(s : DeliveryProbeState, now : number, final : boolean) : string
  local started = clock()
  local town = s.town as Engine.Entity
  local shops = shopsOf(town)
  local stations, byShop = catchment(town, shops)
  say(string.format("%s READING %d/%d town=%d date=%s shops=%d stationsCatchingShops=%s", probe.PREFIX, s.readings, READINGS,
    s.town, dateOf(now), (function() : integer local n = 0; for _ in pairs(shops) do n = n + 1 end; return n end)(),
    #stations > 0 and table.concat((function() : {string} local t : {string} = {}; for _, st in ipairs(stations) do t[#t + 1] = tostring(st) end; return t end)(), ",") or "none"))
  logTownFigures(town)
  local ids : {integer} = {}
  for id, _ in pairs(shops) do ids[#ids + 1] = id end
  table.sort(ids)
  local readings : {DeliveryProbeShop} = {}
  local byId : {integer : DeliveryProbeShop} = {}
  local failed = 0
  for _, id in ipairs(ids) do
    local ok, r = pcall(readShop, id, shops[id], stations, byShop, s.events)
    if ok then
      readings[#readings + 1] = r as DeliveryProbeShop
      byId[id] = r as DeliveryProbeShop
    else
      failed = failed + 1
      if failed <= 3 then say(string.format("%s ERROR shop=%d read failed: %s", probe.PREFIX, id, tostring(r))) end
    end
  end
  local keys = probe.keys(readings)
  for _, id in ipairs(probe.pickSample(readings, SAMPLE_NEAR, SAMPLE_FAR, SAMPLE_OUT, SAMPLE_MAX)) do
    say(probe.shopLine(s.town, byId[id], keys))
  end
  for _, line in ipairs(probe.tallyLines(s.town, readings)) do say(line) end
  for _, key in ipairs({ "events", "consumeFreq", "stored" }) do say(probe.distanceLine(s.town, key, readings, BAND_METRES, BANDS)) end
  logEvents(s)
  local errs : {string} = {}
  for _, key in ipairs(probe.CANDIDATES) do
    if readErrors[key] then errs[#errs + 1] = string.format("%s=%d", key, readErrors[key]) end
  end
  if #errs > 0 then say(string.format("%s READERRORS since load (candidate=reads that threw): %s", probe.PREFIX, table.concat(errs, " "))) end
  if final then say(probe.resultLine(s.town, readings)) end
  say(string.format("%s READ town=%d %d shops read, %d failed, in %.0f ms", probe.PREFIX, s.town, #readings, failed, (clock() - started) * 1000))
  return ""
end

local function step(state : GameScriptState<DeliveryProbeState>, now : number) : string
  local s = state:get()
  if s == nil or s.startMs == nil then
    say(string.format("%s START at %s build=%s commit=%s: %d readings, every %d game days; read only", probe.PREFIX, dateOf(now), probe.BUILD, COMMIT, READINGS, READ_DAYS))
    s = { startMs = now, nextLogMs = now, readings = 0, town = pickTown(), done = false, events = {}, townItems = {}, totals = {} }
    if s.town < 0 then
      say(string.format("%s DONE no town has a station whose cargo catchment holds one of its shops", probe.PREFIX))
      s.done = true
    end
    state:set(s)
  end
  if s.done or now < s.nextLogMs then return "" end
  -- The copy that finds the reading due marks it first, so only it logs.
  s.readings = s.readings + 1
  s.nextLogMs = now + READ_DAYS * api.util.getDefaultDayDuration()
  local final = s.readings >= READINGS
  s.done = final
  state:set(s)
  local ok, err = pcall(reading, s, now, final)
  if not ok then say(string.format("%s ERROR reading %d failed: %s", probe.PREFIX, s.readings, tostring(err))) end
  if final then say(string.format("%s DONE after %d readings; the mod can be removed", probe.PREFIX, s.readings)) end
  return ""
end

-- Counts each delivered item by the entity it was delivered to (OnCalcTicketPrice, one entry per item).
local function countDeliveries(state : GameScriptState<DeliveryProbeState>, param : {CalcTicketPriceCargoEvent}) : string
  local s = state:get()
  if s == nil or s.startMs == nil or s.done then return "" end
  local t = s.totals
  t.batches = (t.batches or 0) + 1
  for _, p in ipairs(param) do
    t.items = (t.items or 0) + 1
    local e = p.stockListEntity
    if e == nil or (e as integer) < 0 then
      t.noStock = (t.noStock or 0) + 1
    else
      local tb = api.engine.getComponent(e, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
      if tb ~= nil then
        t.townBuilding = (t.townBuilding or 0) + 1
        s.events[e as integer] = (s.events[e as integer] or 0) + 1
        s.townItems[tb.town as integer] = (s.townItems[tb.town as integer] or 0) + 1
      elseif api.engine.getComponent(e, api.type.ComponentType.INDUSTRY) ~= nil then
        t.industry = (t.industry or 0) + 1
      else
        t.other = (t.other or 0) + 1
      end
    end
  end
  state:set(s)
  return ""
end

local ret : GameScript<DeliveryProbeState> = {
  update = function(_userParams : table, state : GameScriptState<DeliveryProbeState>, dt : number) : any
    if not subscribed then
      subscribed = true
      state:subscribeToEvent("OnCalcTicketPrice")
    end
    if dt == 0.0 then return end
    local now = gameTimeMs()
    if now < nextStepMs then return end
    nextStepMs = now + 0.5 * api.util.getDefaultDayDuration()
    local ok, err = pcall(step, state, now)
    if not ok then say(string.format("%s ERROR step failed: %s", probe.PREFIX, tostring(err))) end
  end,
  handleEvent = function(_userParams : table, state : GameScriptState<DeliveryProbeState>, _src : string, id : string, name : string, param : any) : any
    if id ~= "TransportVehicleSystem" or name ~= "OnCalcTicketPrice" then return nil end
    local ok, err = pcall(countDeliveries, state, param as {CalcTicketPriceCargoEvent})
    if not ok then say(string.format("%s ERROR counting deliveries failed: %s", probe.PREFIX, tostring(err))) end
    return nil
  end,
}

return ret
