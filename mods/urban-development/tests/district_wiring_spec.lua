-- Specs that run the real growth script with a depot in reach, against a fake game API that carries out the swap.
-- The rules: one seed per depot, only when the town is short of industry, and the mod's own targets put back after it.
local test, eq, ok = T.test, T.eq, T.ok
local KEY = (ug_require "/urban_development/growth_option.tl").KEY
local SCRIPT = "urban_development/town_growth.script.tl"
local TOWN, DEPOT = 1, 70
local HOUSE, FACTORY = "x::/buildings/home_1.con", "x::/buildings/ind_1.con"

-- Buildings 301 and 302 are homes in the catchment; 303 is industry far outside it. Each has a road segment beside it.
local function setup(opts)
  local w = { now = 0, sent = {}, log = {}, develops = {}, balance = 1000 }
  local buildings = {
    [301] = { x = 100, y = 0, type = 0, level = 1, file = HOUSE },
    [302] = { x = 50, y = 0, type = 0, level = 2, file = HOUSE },
    [303] = { x = -900, y = 0, type = 2, level = 1, file = FACTORY },
  }
  if opts.industryInside then buildings[303].x = -200 end
  for e, b in pairs(opts.change or {}) do for k, v in pairs(b) do buildings[e][k] = v end end
  local ids = { 301, 302, 303 }
  for i = 1, opts.extraHomes or 0 do   -- far away, only to make the town bigger
    ids[#ids + 1] = 303 + i
    buildings[303 + i] = { x = 9000, y = 0, type = 0, level = 1, file = HOUSE }
  end
  w.buildings = buildings
  local town = { developmentActive = false, initialLandUseCapacities = { 10, 10, 10 }, sizeFactors = { 1, 1, 1 },
    cargoNeeds = { { { 1, 0 } }, { { 2, 0 } }, { { 3, 0 }, { 4, 0 } } } }
  local files = { [1] = HOUSE, [2] = FACTORY, [3] = not opts.noDepotMod and "danielschaffer_depot_test::/depot_test/depot.con" or nil }
  local descs = {}
  for id, landUse in pairs({ 0, 2 }) do
    descs[id] = { townBuildingParams = { level = 1, landUseType = landUse, parcelSize = { x = 1, y = 2 } }, availability = { yearFrom = 0, yearTo = 0 } }
  end
  local C = setmetatable({}, { __index = function(_, k) return k end })
  local get = {
    TOWN = function() return town end,
    GAME_TIME = function() return { gameTime = w.now } end,
    GAME_SCRIPT = function() return { state = { townState = { [TOWN] = { experience = 0 } }, districts = opts.districts } } end,
    TOWN_BUILDING = function(e) return { town = TOWN, level = buildings[e].level, personCapacity = e + 1000, stockList = -1, construction = e + 2000 } end,
    PERSON_CAPACITY = function(e) return { type = buildings[e - 1000].type, capacity = 5 } end,
    CONSTRUCTION = function(e)
      local b = buildings[e - 2000]
      return { fileName = b.file, params = {}, townBuildings = { e - 2000 }, transf = { [13] = b.x, [14] = b.y } }
    end,
    BASE_EDGE = function(e)
      local p = { x = buildings[e - 100].x, y = 10 }
      return { node0 = e, node1 = e, type = 0, roadDevelopmentLocked = false, position0 = p, position1 = p }
    end,
    BASE_EDGE_STREET = function() return {} end,
    TRANSPORT_NETWORK = function() return { edges = {} } end,
    STOCK_LIST = function() return nil end,
  }
  _G.api = {
    type = { ComponentType = C, Vec2f = { new = function(x, y) return { x = x, y = y } end }, enum = { BaseEdgeType = { NORMAL = 0 }, TransportMode = { CAR = 1 }, StockListType = { InputStock = 0 } },
      EmissionGrid = { Type = { Noise = 0 } } },
    util = { getDefaultDayDuration = function() return 1000 end, powerToDecibel = function(v) return v end },
    res = {
      cargoTypeRep = { getName = function(id) return "cargo" .. id end },
      getBaseConfig = function() return { economy = { townDevelopment = { townGrowthMinDistrictFraction = 0 } } } end,
      constructionRep = {
        find = function(name) for id, f in pairs(files) do if f == name then return id end end return -1 end,
        get = function(id) return descs[id] end,
        getAll = function() return files end,
      },
    },
    engine = {
      config = { getModParams = function() return { trexarming_urban_development = { [KEY] = 1, town_density_needs = opts.densityOption } } end },
      util = {
        getWorld = function() return 0 end, getPlayer = function() return 5 end, getEntityName = function() return "Bootle" end,
        finance = { getPlayersBalance = function() return w.balance end },
        octree = { findEntitiesInCircle = function(_, _, kind) return kind == "BASE_EDGE" and { 401, 402, 403 } or {} end },
        proposal = {
          refreshConstruction = function(con, file) return { con = con, file = file } end,
          makeProposalData = function() return { errorState = { critical = true, messages = { "Collision" }, warnings = {} } } end,
        },
        town = { getTownLineUsage = function() return 0 end, computeActualTownBuildingCapacityPerType = function()
          return { { 5 }, { 5 }, { 5 } }
        end },
      },
      getComponent = function(e, kind) return get[kind](e) end,
      entityExists = function() return true end,
      forEachEntityWithComponent = function(fn, kind) if kind == "TOWN" then fn(TOWN) end end,
      system = {
        gameScriptSystem = { getEntityForGameScript = function() return 99 end },
        streetSystem = { getNode2StreetEdgeMap = function() return {} end },
        townBuildingSystem = { getTown2BuildingMap = function() return { [TOWN] = ids } end },
        emissionGridSystem = { getInterpolatedEmission = function() return 1 end },
      },
    },
    cmd = {
      makeTownSetDevelopmentActiveCmd = function(_, active) return { kind = "dev", active = active } end,
      makeTownSetInitialLandUseCapacitiesCmd = function(_, v) return { kind = "init", v = v } end,
      makeTownDevelopAtCmd = function(p, streets, upgrades) return { kind = "develop", x = p.x, streets = streets, upgrades = upgrades } end,
      makeTownUpdateCargoNeedsCmd = function(_, needs, update) return { kind = "needs", needs = needs, update = update } end,
      makeWorldBuildProposalCmd = function(p) return { kind = "swap", p = p } end,
      sendCommand = function(cmd)
        w.sent[#w.sent + 1] = cmd
        if cmd.kind == "swap" and not opts.refuse then
          local b = buildings[cmd.p.con - 2000]
          b.file, b.type = cmd.p.file:gsub("%.lua$", ""), 2
          w.balance = w.balance - 100
        end
      end,
    },
  }
  local realRequire, realPrint = _G.ug_require, _G.print
  _G.print = function(m) w.log[#w.log + 1] = tostring(m) end
  _G.ug_require = function(path)
    if path == "::/scripts/entity_util.tl" then return { getPosition = function(e) return buildings[e] or { x = 0, y = 0 } end } end
    if path == "::/game_mechanics/towns/town_util.tl" then
      return { LineUsageRatingMultiplier = 1, externalGetTownState = function() return {} end, getRatingSensitivity = function() return 0 end,
        getCargoSupplyDemands = function() return { industrial = {} } end, getXpFactor = function() return 1 end }
    end
    if path == "::/game_mechanics/towns/town_cargo_util.tl" then return { growthPerTick = 0, getGrowthFactor = function() return 1 end } end
    return realRequire(path)
  end
  LOADER.loaded[SCRIPT] = nil
  local script = realRequire("trexarming_urban_development::/" .. SCRIPT)
  _G.ug_require = realRequire
  local saved = { version = 1, usageMs = 1e9, stops = opts.stops or {}, towns = { [TOWN] = {
    landUse = opts.landUse, initial = opts.landUse, takenAtMs = 0, confirmedOff = true, xpPending = 0, xpCarry = 0, xpMisses = 0,
    seedCursor = 0, pendingCalls = 0, buildingsAtCall = 0, calls = 0, added = 0, empty = 0, streak = 0, noRoad = 0,
    lastMs = 0, lastLogMs = 1e9, steered = 0, unsteered = 0,
  } } }
  local state = { get = function() return saved end, set = function(_, s) saved = s end, subscribeToEvent = function() end }
  function w.step(ms) w.now = w.now + (ms or 10000); script.update({}, state, 1) end
  function w.state() return saved end
  function w.count(kind)
    local n = 0
    for _, c in ipairs(w.sent) do if c.kind == kind then n = n + 1 end end
    return n
  end
  function w.logged(text)
    for _, m in ipairs(w.log) do if m:find(text, 1, true) then return m end end
    return nil
  end
  function w.restore() _G.print = realPrint; _G.api = nil end
  return w
end

local function near(delivered) return { { entity = DEPOT, kind = "depot", x = 0, y = 0, delivered = delivered or 0 } } end
local SHORT_OF_INDUSTRY, FULL = { 5, 5, 10 }, { 5, 5, 5 }

test("district wiring: a depot turns one level 1 home into industry, once, and the targets are put back", function()
  local w = setup({ districts = near(), landUse = SHORT_OF_INDUSTRY })
  w.step()
  eq(w.logged("PROBLEM"), nil)
  eq(w.count("swap"), 1)
  eq(w.count("develop"), 0, "nothing is built at the visit that seeds")
  local swapAt
  for i, c in ipairs(w.sent) do if c.kind == "swap" then swapAt = i; eq(c.p.con, 2301, "the level 1 home, not the nearer level 2") end end
  eq(w.sent[swapAt].p.file, FACTORY .. ".lua")
  eq(w.sent[swapAt + 1].kind, "init", "the targets go back right after the swap")
  eq(w.sent[swapAt + 1].v[3], 10)

  w.step(1)
  eq(w.count("needs"), 1, "read back on the next update, without waiting for the next step")
  for i, c in ipairs(w.sent) do
    if c.kind == "needs" then
      eq(c.update, true); eq(#c.needs[3], 2); eq(c.needs[3][1], 3)
      eq(w.sent[i + 1].kind, "init", "and again after the cargo needs")
    end
  end
  ok(w.logged("balance 1000 -> 900 (change -100)"), "the cost is logged")

  for _ = 1, 30 do w.step() end
  eq(w.logged("PROBLEM"), nil)
  eq(w.count("swap"), 1, "one seed per depot")
  eq(w.count("needs"), 1)
  ok(w.logged("NEEDS depot 70"))
  ok(w.logged("LATER depot 70 seed:"))
  eq(w.state().districts.seeds["70"].phase, "placed")
  for _, c in ipairs(w.sent) do if c.kind == "init" then eq(c.v[3], 10, "the target never moved") end end
  w.restore()
end)

test("district wiring: no seed while the town wants no industry, or when some stands in the catchment", function()
  local w = setup({ districts = near(), landUse = FULL })
  for _ = 1, 5 do w.step() end
  eq(w.count("swap"), 0)
  ok(w.logged("NOT SEEDED depot 70 in Bootle: waiting"))
  local n = 0
  for _, m in ipairs(w.log) do if m:find("NOT SEEDED", 1, true) then n = n + 1 end end
  eq(n, 1, "logged once, not at every visit")
  w.state().towns[TOWN].landUse = SHORT_OF_INDUSTRY
  w.state().towns[TOWN].initial = SHORT_OF_INDUSTRY
  w.step()
  eq(w.count("swap"), 1, "seeded once the town wants some")
  w.restore()

  w = setup({ districts = near(), landUse = SHORT_OF_INDUSTRY, industryInside = true })
  for _ = 1, 5 do w.step() end
  eq(w.count("swap"), 0)
  ok(w.logged("already has a building of its type"))
  ok(w.logged("CHOICE Bootle industry at (-200,10): IN the catchment of depot 70 (0 delivered, odds x2.0)"))
  w.restore()
end)

test("district wiring: a refused swap is logged with the reason and not tried again", function()
  local w = setup({ districts = near(), landUse = SHORT_OF_INDUSTRY, refuse = true })
  for _ = 1, 10 do w.step() end
  eq(w.count("swap"), 1)
  ok(w.logged("FAILED"):find("Collision", 1, true))
  ok(w.count("develop") > 0, "the town goes on building")
  w.restore()
end)

test("district wiring: without depots or markets nothing is swapped or logged", function()
  local w = setup({ districts = nil, landUse = SHORT_OF_INDUSTRY })
  for _ = 1, 10 do w.step() end
  eq(w.count("swap"), 0)
  eq(w.logged("TDIST"), nil)
  ok(w.count("develop") > 0)
  w.restore()
end)

-- The density rule (density.tl) through the real script. The segments beside 301 (x=100) and 302 (x=50) each have one building
-- in reach; 100 far homes put the town over the size where the rule starts.
local SHORT_OF_HOMES, SHORT_OF_SHOPS = { 10, 5, 5 }, { 5, 10, 5 }
local STOP = { [50] = { x = 100, y = 10, working = true, room = 1, share = 0, classifiedMs = 0, sampledMs = 0 } }

-- Runs some visits and returns the fake world and, per segment x, the upgrade argument its requests had ("mixed" if it changed).
local function upgradesAt(opts)
  opts.extraHomes = opts.extraHomes or 100
  local w = setup(opts)
  for _ = 1, 10 do w.step() end
  w.restore()
  eq(w.logged("PROBLEM"), nil)
  local by = {}
  for _, c in ipairs(w.sent) do
    if c.kind == "develop" then
      eq(c.streets, false)
      if by[c.x] == nil or by[c.x] == c.upgrades then by[c.x] = c.upgrades else by[c.x] = "mixed" end
    end
  end
  return w, by
end

test("density wiring: without a stop homes are held back, still get requests, and the town is not seen as stalled", function()
  local w, by = upgradesAt({ landUse = SHORT_OF_HOMES })
  eq(by[100], false); eq(by[50], false)
  ok(w.logged("TDENSITY REQUEST Bootle homes at (100,10): in reach homes L1=1 L2=0 L3=0 L4=0; HELD BACK, missing stop"))
  ok(w.logged("TDENSITY REQUEST Bootle homes at (50,10): in reach homes L1=0 L2=1 L3=0 L4=0; HELD BACK, missing stop+shops"))
  ok(w.logged("TDENSITY TOWN Bootle: buildings L1=102 L2=1 L3=0 L4=0; 3 of 3 sites held back, missing stop=2 shops=1 market=0 freight=1 depot=0"))
  local entry = w.state().towns[TOWN]
  ok(entry.held > 0); eq(entry.held, entry.calls)
  eq(entry.empty, 0); eq(entry.streak, 0)
end)

test("density wiring: a stop with room frees level 2; level 3 also needs shops", function()
  local w, by = upgradesAt({ landUse = SHORT_OF_HOMES, stops = STOP })
  eq(by[100], true); eq(by[50], false)
  ok(w.logged("at (100,10): in reach homes L1=1 L2=0 L3=0 L4=0; upgrades ALLOWED"))
  ok(w.logged("HELD BACK, missing shops"))
end)

-- Where each held-back place of the town is and what it lacks, from the saved state (held_places.tl).
local function heldAt(w)
  local by = {}
  for _, p in ipairs((ug_require "/urban_development/held_places.tl").decode(w.state().towns[TOWN].heldPlaces)) do by[p.x] = table.concat(p.missing, "+") end
  return by
end

test("density wiring: held-back places are saved for the window, sampled ones too, and go when freed", function()
  local by = heldAt((upgradesAt({ landUse = SHORT_OF_HOMES })))
  eq(by[100], "stop"); eq(by[50], "stop+shops")
  eq(by[-900], "freight", "never requested, only sampled for the TOWN line")
  by = heldAt((upgradesAt({ landUse = SHORT_OF_HOMES, stops = STOP })))
  eq(by[100], nil); eq(by[50], "shops")
  eq(next(heldAt((upgradesAt({ landUse = SHORT_OF_HOMES, extraHomes = 0 })))), nil, "an exempt town has none")
end)

test("density wiring: a small town is exempt, and the setting turns the rule off", function()
  local w, by = upgradesAt({ landUse = SHORT_OF_HOMES, extraHomes = 0 })
  eq(by[100], true); eq(by[50], true)
  eq(w.logged("TDENSITY REQUEST"), nil)
  ok(w.logged("TDENSITY TOWN Bootle: exempt, 3 buildings"))
  w, by = upgradesAt({ landUse = SHORT_OF_HOMES, densityOption = 0 })
  eq(by[100], true); eq(by[50], true)
  eq(w.logged("TDENSITY REQUEST"), nil); eq(w.logged("TDENSITY TOWN"), nil)
  ok(w.logged("the rule is off"))
end)

test("density wiring: shops need a supplied market for level 3, except where no market can be built", function()
  local function market(delivered) return { { entity = DEPOT, kind = "market", x = 0, y = 0, delivered = delivered } } end
  local shop = { [301] = { type = 1, level = 2 } }
  local w, by = upgradesAt({ landUse = SHORT_OF_SHOPS, stops = STOP, change = shop })
  eq(by[100], false)
  ok(w.logged("HELD BACK, missing market"))
  local _
  _, by = upgradesAt({ landUse = SHORT_OF_SHOPS, stops = STOP, change = shop, districts = market(0) })
  eq(by[100], false, "nothing delivered")
  _, by = upgradesAt({ landUse = SHORT_OF_SHOPS, stops = STOP, change = shop, districts = market(3) })
  eq(by[100], true)
  _, by = upgradesAt({ landUse = SHORT_OF_SHOPS, stops = STOP, change = shop, noDepotMod = true })
  eq(by[100], true)
end)
