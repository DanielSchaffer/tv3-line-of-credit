-- Runs the real delivery-probe script (delivery_probe.script.tl) against a fake game API: one town with a shop inside a
-- station's catchment and one outside, deliveries arriving as OnCalcTicketPrice events. The fake has no api.cmd, so a
-- command would throw and show as an ERROR line.
local test, ok = T.test, T.ok
local SCRIPT = "town_rci/delivery_probe.script.tl"

local function setup()
  local C = { TOWN = "TOWN", GAME_TIME = "TIME", TOWN_BUILDING = "TB", PERSON_CAPACITY = "PC", STOCK_LIST = "SL", STATION = "ST", INDUSTRY = "IND", SIM_CARGO = "SC" }
  local w = { now = 0, log = {}, subs = {} }
  local positions = { [1] = { x = 0, y = 0 }, [11] = { x = 10, y = 0 }, [12] = { x = 400, y = 0 }, [50] = { x = 0, y = 0 } }
  local function stockList(freq)
    return { stocks = { { type = "IN", cargoType = 9 } }, stockDatas = { { consumeFrequency = freq } },
      rules = { { input = { { 1 } }, capacity = 10, consumptionFactor = 1 } }, ruleDatas = { { applyHistory = {} } }, thrownAwayCargo = 0 }
  end
  local comps = {
    TB = { [11] = { town = 1, stockList = 11, personCapacity = 111, level = 1 }, [12] = { town = 1, stockList = 12, personCapacity = 112, level = 2 } },
    PC = { [111] = { type = 1, capacity = 3 }, [112] = { type = 1, capacity = 4 } },
    SL = { [11] = stockList(2.5), [12] = stockList(0) },
    TIME = { [0] = {} },
  }
  _G.api = {
    type = { ComponentType = C, Vec2f = { new = function(x, y) return { x = x, y = y } end },
      enum = { LandUseType = { COMMERCIAL = 1 }, StockListType = { InputStock = "IN" }, DateFormat = { SHORT = 0 } } },
    util = { getDefaultDayDuration = function() return 1000 end, getDefaultYearDuration = function() return 365000 end,
      formatDate = function() return "date" end },
    res = { cargoTypeRep = { get = function() return { name = "Vegetables" } end } },
    engine = {
      util = {
        getWorld = function() return 0 end, getCalendarDate = function() return 0 end, getEntityName = function() return "Town" end,
        octree = { findEntitiesInCircle = function(_, _, kind) return kind == "ST" and { 50 } or {} end },
        town = { getTownDeliveriesStats = function() return { [-1] = { [-1] = { 0, 4 } } } end,
          getTownStockCargo = function() return { [9] = { 1, 10 } } end },
        stock = { getCargoDeliveredPerYear = function() return 0 end, getCargoTypeDeliveredPerYear = function() return 0 end,
          getCargoConsumedPerYear = function(e) return e == 11 and 7 or 0 end },
        cargo = { getCargoQualityDataForStock = function() error("quality not available", 0) end },
      },
      getComponent = function(e, kind)
        if kind == "TIME" then return { gameTime = w.now } end
        return comps[kind] and comps[kind][e]
      end,
      forEachEntityWithComponent = function(fn, kind) if kind == "TOWN" then fn(1) end end,
      system = {
        townBuildingSystem = { getTown2BuildingMap = function() return { [1] = { 11, 12 } } end,
          getCargoSupplyAndLimit = function() return { [9] = { 50, 100, 2 } } end },
        catchmentAreaSystem = { getStationCatchables = function() return { 11 } end },
        simEntityAtStockSystem = { getStockCount = function(e) return e == 11 and 1 or 0 end },
      },
    },
  }
  local realRequire, realPrint = _G.ug_require, _G.print
  _G.print = function(m) w.log[#w.log + 1] = tostring(m) end
  _G.ug_require = function(path)
    if path == "::/scripts/entity_util.tl" then return { getPosition = function(e) return positions[e] end } end
    return realRequire(path)
  end
  LOADER.loaded[SCRIPT] = nil
  local script = realRequire("danielschaffer_town_rci::/" .. SCRIPT)
  _G.ug_require = realRequire
  local saved
  local state = { get = function() return saved end, set = function(_, v) saved = v end,
    subscribeToEvent = function(_, name) w.subs[#w.subs + 1] = name end }
  w.update = function() script.update({}, state, 1) end
  w.deliver = function(entity, n)
    local items = {}
    for i = 1, n do items[i] = { stockListEntity = entity, simEntity = 0 } end
    script.handleEvent({}, state, "", "TransportVehicleSystem", "OnCalcTicketPrice", items)
  end
  w.restore = function() _G.print = realPrint; _G.api = nil end
  w.find = function(pattern) for _, l in ipairs(w.log) do if l:find(pattern) then return l end end end
  return w
end

test("delivery probe wiring: a full run logs every reading, counts the events and ends with a result, without errors", function()
  local w = setup()
  w.update()
  w.deliver(11, 3)
  for day = 1, 120 do w.now = day * 1000; w.update() end
  w.restore()
  ok(w.subs[1] == "OnCalcTicketPrice", "subscribed")
  ok(w.find("^TDLV TOWN picked town=1 "), "town picked")
  ok(w.find("^TDLV READING 16/16"), "sixteen readings")
  ok(w.find("^TDLV DONE after 16"), "done")
  ok(not w.find("^TDLV ERROR"), w.find("^TDLV ERROR") or "")
  ok(w.find("^TDLV SHOP town=1 id=11 .*inCatchment=yes .*events=3 stored=1 consumeFreq=2.5 consumeRating=0.25 consumedPerYear=7"), "shop line")
  ok(w.find("qualityCount=%-"), "a candidate that throws is shown as -")
  ok(w.find("^TDLV READERRORS .*qualityCount="), "and counted")
  ok(w.find("^TDLV CANDIDATE town=1 key=events nonzero: in catchment 1/1 %(sum 3%), outside 0/1"), "tally")
  ok(w.find("^TDLV EVENTS since start: batches=1 items=3 toTownBuildings=3"), "event totals")
  ok(w.find("^TDLV RESULT town=1 non%-zero: events%(1 shops%) stored%(1 shops%) consumeFreq%(1 shops%)"), w.find("RESULT") or "no result")
  local readings = 0
  for _, l in ipairs(w.log) do if l:find("^TDLV READING") then readings = readings + 1 end end
  ok(readings == 16, "no reading after DONE: " .. readings)
end)
