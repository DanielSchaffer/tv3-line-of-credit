-- Runs the real site-reading script (site_reading.script.tl) against a fake game API: one town with an industry
-- building inside a freight station's catchment and one outside, a shop, a home, one street and one working rail line.
-- The fake has no api.cmd, so a command would throw and show as an ERROR line.
local test, ok = T.test, T.ok
local SCRIPT = "town_rci/site_reading.script.tl"

local function setup()
  local C = { TOWN = "TOWN", GAME_TIME = "TIME", TOWN_BUILDING = "TB", PERSON_CAPACITY = "PC", STOCK_LIST = "SL", STATION = "ST",
    BASE_EDGE = "BE", BASE_EDGE_STREET = "BES", LINE = "LINE", TRANSPORT_VEHICLE = "TV" }
  local w = { now = 0, log = {}, subs = {} }
  local positions = { [1] = { x = 0, y = 0 }, [11] = { x = 30, y = 30 }, [12] = { x = 400, y = 0 }, [13] = { x = -60, y = 0 },
    [14] = { x = 0, y = -60 }, [50] = { x = 100, y = 0 } }
  local function stockList(freq)
    return { stocks = { { type = "IN", cargoType = 9 } }, stockDatas = { { consumeFrequency = freq } } }
  end
  local comps = {
    TB = { [11] = { stockList = 11, personCapacity = 111 }, [12] = { stockList = 12, personCapacity = 112 },
      [13] = { stockList = 13, personCapacity = 113 }, [14] = { stockList = 14, personCapacity = 114 } },
    PC = { [111] = { type = 2, capacity = 3 }, [112] = { type = 2, capacity = 4 }, [113] = { type = 1, capacity = 5 },
      [114] = { type = 0, capacity = 6 } },
    SL = { [11] = stockList(2.5), [12] = stockList(0), [13] = stockList(1) },
    BE = { [70] = { position0 = { x = -100, y = 0 }, position1 = { x = 100, y = 0 } } },
    BES = { [70] = {} },
    LINE = { [80] = { stops = { {}, {} }, vehicleInfo = { transportModes = { [8] = true } } } },
    TV = { [90] = { userStopped = false } },
    TIME = { [0] = {} },
  }
  _G.api = {
    type = { ComponentType = C, Vec2f = { new = function(x, y) return { x = x, y = y } end },
      EmissionGrid = { Type = { Noise = 0, Pollution = 1 } },
      enum = { LandUseType = { COMMERCIAL = 1, INDUSTRIAL = 2 }, StockListType = { InputStock = "IN" }, DateFormat = { SHORT = 0 },
        TransportMode = { BUS = 3, TRAIN = 8 }, LineProblem = { NO_PATH = 1 } } },
    util = { getDefaultDayDuration = function() return 1000 end, formatDate = function() return "date" end,
      powerToDecibel = function(p) return 10 * math.log(p) / math.log(10) end },
    res = { cargoTypeRep = { get = function(id) return { name = id == 0 and "Passengers" or "Goods" } end,
      getPassengerCargoTypeId = function() return 0 end } },
    engine = {
      util = {
        getWorld = function() return 0 end, getCalendarDate = function() return 0 end,
        getEntityName = function(e) return "name" .. e end,
        octree = { findEntitiesInCircle = function(_, _, kind) return kind == "ST" and { 50 } or { 70 } end },
        town = { getTownEmissionDB = function() return { noise = 60, pollution = 50 } end },
        line = { getLineProblems = function() return {} end,
          getLineCapacityUsages = function() return { [10] = { used = 2, capacity = 20 } } end },
        station = { calculateStationUsage = function() return { terminalCapacity = 0 } end },
      },
      getComponent = function(e, kind)
        if kind == "TIME" then return { gameTime = w.now } end
        return comps[kind] and comps[kind][e]
      end,
      forEachEntityWithComponent = function(fn, kind) if kind == "TOWN" then fn(1) end end,
      system = {
        townBuildingSystem = { getTown2BuildingMap = function() return { [1] = { 11, 12, 13, 14 } } end,
          getCargoSupplyAndLimit = function() return { [9] = { 50, 100, 2 } } end },
        catchmentAreaSystem = { getStationCatchables = function(_, cargo) return cargo and { 11 } or { 14 } end,
          getEdge2stationsMap = function() return { [{ entity = 70, index = 0 }] = { { 50, 120 } } } end },
        lineSystem = { getLineStopsForStation = function() return { { 80, 0 } } end },
        transportVehicleSystem = { getLineVehicles = function() return { 90 } end },
        simEntityAtStockSystem = { getStockCount = function(e) return e == 11 and 1 or 0 end },
        -- Noise grows with x; no pollution anywhere.
        emissionGridSystem = { getInterpolatedEmission = function(p, _, kind) return kind == 0 and 1e6 * (1 + math.abs(p.x)) or 0 end },
      },
    },
  }
  local fakes = {
    ["::/scripts/entity_util.tl"] = { getPosition = function(e) return positions[e] end },
    ["::/game_mechanics/towns/town_util.tl"] = {
      externalGetTownState = function() return { cachedRatings = { noise = { value = 0.75 } } } end,
      getRatingSensitivity = function(_, name) return name == "pollution" and 0 or 1 end },
    ["::/game_mechanics/emission/emission_config.tl"] = { noiseLowerBoundDB = 63, noiseUpperBoundDB = 85, noiseNumSteps = 12 },
  }
  local realRequire, realPrint = _G.ug_require, _G.print
  _G.print = function(m) w.log[#w.log + 1] = tostring(m) end
  _G.ug_require = function(path) return fakes[path] or realRequire(path) end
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

test("site reading wiring: a full run logs every kind of reading and ends, without errors", function()
  local w = setup()
  w.update()
  w.deliver(11, 3)
  for day = 1, 70 do w.now = day * 1000; w.update() end
  w.restore()
  ok(not w.find("^TSITE ERROR"), w.find("^TSITE ERROR") or "")
  ok(w.subs[1] == "OnCalcTicketPrice", "subscribed")
  for _, pattern in ipairs({
    "^TSITE TOWN picked town=1 ",
    "^TSITE READING 1/8 full", "^TSITE READING 8/8 full", "^TSITE DONE after 8",
    "^TSITE SETTINGS town=1 noiseSensitivity=1%(shift 0%.0 dB%) pollutionSensitivity=0%(shift off dB%)",
    "^TSITE TOWNRATING .*cachedRating noise=0%.75 pollution=none",
    "^TSITE NOISE at=buildings metric=noiseAvg n=4 ",
    "^TSITE NOISE at=sites metric=pollAvg .*noEmission=2",
    "^TSITE NEARALL sites homes within 300 m",
    "^TSITE SITE 1 quietRank=1/2 .*stationsReachingStreet=50:120",
    "^TSITE STATION town=1 station=50 .*workingFreightLine=yes cargoCatches%(homes/shops/industry%)=0/0/1 passengerCatches=1/0/0 lines=80",
    "^TSITE LINE line=80 name=name80 modes=TRAIN stops=2 vehicles=1 running=1 problems=none working=yes carries=Goods:2/20",
    "^TSITE BUILDING type=industry id=11 .*servedCatchment consumeFrequency=2%.50 stored=1 events=3 inputs=Goods",
    "^TSITE TALLY town=1 type=industry servedCatchment: buildings=1 consuming=1 stored=1 gotItems=1 .*outside: buildings=1 consuming=0",
    "^TSITE TOWNSUPPLY town=1 .*Goods=50/100",
    "^TSITE COST noise%+pollution at sites",
  }) do ok(w.find(pattern), "missing line " .. pattern) end
  local readings = 0
  for _, l in ipairs(w.log) do if l:find("^TSITE READING") then readings = readings + 1 end end
  ok(readings == 8, "no reading after DONE: " .. readings)
end)
