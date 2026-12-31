-- Specs that run the real game script (town_growth.script.tl) against a fake game API in which calls can throw.
-- The rule: whatever fails, and wherever, no town the mod switched off is left off with nothing recording it, and
-- experience is sent at most once.
local test, eq, ok = T.test, T.eq, T.ok
local KEY = (ug_require "/urban_development/growth_option.tl").KEY
local SCRIPT = "urban_development/town_growth.script.tl"

-- Loads the script fresh (its session caches live in the module) with fake base-game modules and a fake `api`.
-- `world.towns[e]` = { developmentActive = bool }; `world.throwOn(kind, e, extra)` makes a call throw.
local function setup(opts)
  local world = {
    optionOn = opts.optionOn, now = 0, towns = {}, sent = {}, log = {}, throwOn = function() return false end,
    xpFactorThrows = false, growthPerTick = opts.growthPerTick or 0,
  }
  for e, active in pairs(opts.towns) do
    world.towns[e] = { developmentActive = active, initialLandUseCapacities = { 10, 10, 10 }, sizeFactors = { 1, 1, 1 } }
  end
  local TOWN, TIME, SCRIPTC = {}, {}, {}
  local scriptState = { townState = {} }
  for e in pairs(world.towns) do
    if not (opts.noBase and opts.noBase[e]) then scriptState.townState[e] = { experience = 0 } end
  end
  _G.api = {
    type = { Clock = { new = function() return { getTime = function() return 0 end } end }, ComponentType = { TOWN = TOWN, GAME_TIME = TIME, GAME_SCRIPT = SCRIPTC } },
    util = { getDefaultDayDuration = function() return 1000 end },
    res = { constructionRep = { find = function() return -1 end } },   -- the depot-test mod is not there
    engine = {
      config = { getModParams = function() return { trexarming_urban_development = { [KEY] = world.optionOn and 1 or 0 } } end },
      util = {
        getWorld = function() return 0 end, getEntityName = function(e) return "town" .. tostring(e) end,
        town = { computeActualTownBuildingCapacityPerType = function() return { { 5 }, { 5 }, { 5 } } end },
      },
      getComponent = function(e, kind)
        if kind == TIME then return { gameTime = world.now } end
        if kind == TOWN then return world.towns[e] end
        if kind == SCRIPTC then return { state = scriptState } end
      end,
      entityExists = function(e) return world.towns[e] ~= nil end,
      forEachEntityWithComponent = function(fn) for e in pairs(world.towns) do fn(e) end end,
      system = {
        gameScriptSystem = { getEntityForGameScript = function() return 99 end },
        streetSystem = { getNode2StreetEdgeMap = function() return {} end },
        townBuildingSystem = { getTown2BuildingMap = function() return {} end },
      },
    },
    cmd = {
      makeTownSetDevelopmentActiveCmd = function(e, active) return { kind = "dev", e = e, active = active } end,
      makeScriptingSendEventCmd = function(_, _, _, p) return { kind = "xp", e = p.entity, amount = p.amount } end,
      makeTownSetInitialLandUseCapacitiesCmd = function(e) return { kind = "init", e = e } end,
      sendCommand = function(cmd)
        if world.throwOn(cmd.kind, cmd.e, cmd.active) then error("engine refused " .. cmd.kind .. " " .. tostring(cmd.e), 0) end
        world.sent[#world.sent + 1] = cmd
        if cmd.kind == "dev" and world.towns[cmd.e] then world.towns[cmd.e].developmentActive = cmd.active end
      end,
    },
  }
  local realRequire, realPrint = _G.ug_require, _G.print
  _G.print = function(m) world.log[#world.log + 1] = tostring(m); if world.printThrows and tostring(m):find("back failed", 1, true) then error("print failed", 0) end end
  _G.ug_require = function(path)
    if path == "::/scripts/entity_util.tl" then return { getPosition = function(e) return world.positions and world.positions[e] end } end
    if path == "::/game_mechanics/towns/town_util.tl" then
      return { LineUsageRatingMultiplier = 1,
        externalGetTownState = function(e) return { town = e } end,
        getRatingSensitivity = function(_, name) return name == "traffic_congestion" and 1 or 0 end,
        getCargoSupplyDemands = function() return { industrial = world.industrialDemands or {} } end,
        getXpFactor = function(e)
        if world.xpFactorThrows then error("getXpFactor failed", 0) end
        return 1
      end }
    end
    if path == "::/game_mechanics/towns/town_cargo_util.tl" then return { growthPerTick = world.growthPerTick, getGrowthFactor = function() return 1 end } end
    return realRequire(path)
  end
  LOADER.loaded[SCRIPT] = nil
  local script = realRequire("trexarming_urban_development::/" .. SCRIPT)
  _G.ug_require = realRequire
  world.restore = function() _G.print = realPrint; _G.api = nil end

  local saved = opts.saved or {}   -- the game gives an empty table when nothing is saved
  local state = {
    get = function() return saved end,
    set = function(_, s) saved = s end,
    subscribeToEvent = function() end,
  }
  function world.step()
    world.now = world.now + 10000
    script.update({}, state, 1)
  end
  function world.state() return saved end
  function world.count(kind, e, active)
    local n = 0
    for _, c in ipairs(world.sent) do
      if c.kind == kind and (e == nil or c.e == e) and (active == nil or c.active == active) then n = n + 1 end
    end
    return n
  end
  return world
end

local function entry(extra)
  local e = { landUse = { 1, 2, 3 }, initial = { 10, 10, 10 }, takenAtMs = 0, confirmedOff = true, xpPending = 0, lastMs = 1e9 }
  for k, v in pairs(extra or {}) do e[k] = v end
  return e
end

test("wiring: a town whose give-back throws before development is on stays recorded, and is retried", function()
  local w = setup({ optionOn = false, towns = { [1] = false, [2] = false, [3] = false }, saved = {
    version = 1, topUpBroken = false, towns = { [1] = entry(), [2] = entry(), [3] = entry({ xpPending = 5 }) },
  } })
  w.throwOn = function(kind, e, active) return kind == "dev" and e == 3 and active == true end
  w.step()
  local s = w.state()
  eq(s.towns[1], nil, "town 1 was given back"); eq(s.towns[2], nil)
  ok(s.towns[3], "town 3 is still off in the engine, so it is still in the saved state")
  eq(s.towns[3].xpPending, 0, "its experience was sent and is recorded as sent")
  eq(w.count("xp", 3), 1)
  w.throwOn = function() return false end
  w.step()
  eq(w.state().towns[3], nil, "retried and given back")
  eq(w.towns[3].developmentActive, true)
  eq(w.count("xp", 3), 1, "experience sent once in total")
  w.restore()
end)

test("wiring: a throwing initial-capacity restore after development is on does not leave the town recorded as off", function()
  local w = setup({ optionOn = false, towns = { [1] = false }, saved = { version = 1, towns = { [1] = entry({ xpPending = 2 }) } } })
  w.throwOn = function(kind) return kind == "init" end
  w.step()
  eq(w.towns[1].developmentActive, true)
  eq(w.state().towns[1], nil)
  eq(w.count("xp", 1), 1)
  w.restore()
end)

test("wiring: a malformed saved entry is kept by migrate and given back", function()
  local w = setup({ optionOn = false, towns = { [1] = false, [2] = false }, saved = {
    version = 1, towns = { [1] = "junk", [2] = entry() },
  } })
  w.step()
  eq(w.towns[1].developmentActive, true, "the malformed entry's town was given its development back")
  eq(w.towns[2].developmentActive, true)
  eq(next(w.state().towns), nil)
  w.restore()
end)

test("wiring: a failure while taking towns over gives back every town the mod switched off", function()
  local w = setup({ optionOn = true, towns = { [1] = true, [2] = true }, saved = { version = 1, towns = {} } })
  w.throwOn = function(kind, e, active) return kind == "dev" and e == 2 and active == false end
  w.step()
  eq(w.towns[1].developmentActive, true); eq(w.towns[2].developmentActive, true)
  eq(next(w.state().towns), nil, "nothing is left recorded for a town that is on")
  w.restore()
end)

test("wiring: experience accrual throwing outside the visit loop gives the town back, experience sent once", function()
  local w = setup({ optionOn = true, growthPerTick = 1, towns = { [1] = false }, saved = {
    version = 1, towns = { [1] = entry({ xpPending = 3 }) },
  } })
  w.xpFactorThrows = true
  w.step()
  eq(w.towns[1].developmentActive, true, "given back after the error")
  eq(w.count("xp", 1), 1, "the 3 held were sent once")
  eq(w.state().towns[1], nil)
  w.restore()
end)

test("wiring: a minimal entry that is not visited does not stop the control (no landUse for the summary)", function()
  local w = setup({ optionOn = true, towns = { [1] = false }, noBase = { [1] = true }, saved = {
    version = 1, towns = { [1] = {} },
  } })
  w.now = 1e9   -- long enough since lastLogMs = 0 that the summary is due
  local stepped, err = pcall(w.step)
  if not stepped then w.restore(); error(err, 0) end
  eq(w.towns[1].developmentActive, false, "the control did not fail and give the town back: " .. table.concat(w.log, " | "))
  ok(w.state().towns[1], "the town is still ours")
  w.step()
  eq(w.towns[1].developmentActive, false, "nor on a later step")
  w.restore()
end)

test("wiring: a give-back whose experience send throws keeps the experience, and sends it once on the retry", function()
  local w = setup({ optionOn = false, towns = { [1] = false }, saved = {
    version = 1, towns = { [1] = entry({ xpPending = 4 }) },
  } })
  w.throwOn = function(kind) return kind == "xp" end
  w.step()
  ok(w.state().towns[1], "still recorded")
  eq(w.state().towns[1].xpPending, 4, "the held experience was not lost")
  eq(w.count("xp", 1), 0)
  w.throwOn = function() return false end
  w.step()
  eq(w.state().towns[1], nil, "given back on the retry")
  eq(w.count("xp", 1), 1, "sent once")
  w.restore()
end)

test("wiring: a log line that throws during give-back does not skip the save", function()
  local w = setup({ optionOn = false, towns = { [1] = false, [2] = false }, saved = {
    version = 1, towns = { [1] = entry({ xpPending = 3 }), [2] = entry() },
  } })
  w.throwOn = function(kind, e, active) return kind == "dev" and e == 2 and active == true end
  w.printThrows = true
  local stepped, err = pcall(w.step)
  w.printThrows = false
  w.restore()
  ok(stepped, "the step did not throw: " .. tostring(err))
  eq(w.state().towns[1], nil, "town 1 saved as given back")
  eq(w.count("xp", 1), 1)
  ok(w.state().towns[2], "town 2 still recorded")
end)

-- Stop usage is sampled by whichever copy finds it due: the gate is the game time saved in the state.
local function withStopApi(w)
  w.searches = 0
  _G.api.type.Vec2f = { new = function(x, y) return { x = x, y = y } end }
  _G.api.type.ComponentType.STATION = "STATION"
  _G.api.res.cargoTypeRep = { getPassengerCargoTypeId = function() return 0 end }
  w.positions = { [1] = { x = 0, y = 0 } }
  _G.api.engine.util.octree = { findEntitiesInCircle = function()
    w.searches = w.searches + 1
    if w.searchThrows then error("octree failed", 0) end
    return {}
  end }
end

test("wiring: stops are sampled no earlier than a minute after the first step, then once per interval", function()
  local w = setup({ optionOn = true, towns = { [1] = false }, saved = { version = 1, towns = { [1] = entry({ lastLogMs = 1e9 }) } } })
  withStopApi(w)
  for _ = 1, 6 do w.step() end
  eq(w.searches, 0, "nothing in the first minute (steps at 10 s to 60 s)")
  w.step()
  eq(w.searches, 1, "first sample at 70 s")
  w.step()
  eq(w.searches, 1, "10 s later is too soon")
  w.step()
  eq(w.searches, 2)
  eq(w.state().usageMs, 90000, "the time of the sample is saved, so another copy sees it")
  w.restore()
end)

test("wiring: a sample that another copy took a moment ago is not taken again", function()
  local w = setup({ optionOn = true, towns = { [1] = false }, saved = { version = 1, usageMs = 1e9, towns = { [1] = entry({ lastLogMs = 1e9 }) } } })
  withStopApi(w)
  for _ = 1, 12 do w.step() end
  eq(w.searches, 0)
  w.restore()
end)

test("wiring: a failing stop reading is logged once and does not give the town back", function()
  local w = setup({ optionOn = true, towns = { [1] = false }, saved = { version = 1, towns = { [1] = entry({ lastLogMs = 1e9 }) } } })
  withStopApi(w)
  w.searchThrows = true
  for _ = 1, 12 do w.step() end
  ok(w.searches >= 2, "it kept trying")
  eq(w.towns[1].developmentActive, false, "the town was not given back")
  ok(w.state().towns[1])
  local logged = 0
  for _, line in ipairs(w.log) do if line:find("reading stop usage failed", 1, true) then logged = logged + 1 end end
  eq(logged, 1)
  w.restore()
end)

-- A visit: the town needs one building and three segments are candidates; the one next to a free stop is drawn most.
-- Runs 300 steps with the given saved stops (and segment types, normal when not given) and returns the develop commands sent.
local function visits(stops, types)
  local w = setup({ optionOn = true, towns = { [1] = false }, saved = { version = 1, usageMs = 1e9, towns = { [1] = entry({
    lastMs = 0, lastLogMs = 1e9, landUse = { 5, 5, 11 }, initial = { 5, 5, 11 },
  }) }, stops = stops } })
  withStopApi(w)
  local ids = { [201] = { x = 300, y = 0 }, [202] = { x = -300, y = 0 }, [203] = { x = 0, y = 300 } }
  local COMP = _G.api.type.ComponentType
  COMP.BASE_EDGE, COMP.BASE_EDGE_STREET, COMP.TRANSPORT_NETWORK = "BE", "BES", "NET"
  local realGet = _G.api.engine.getComponent
  _G.api.engine.getComponent = function(e, kind)
    if kind == "BE" then
      local p = ids[e]
      return { node0 = e, node1 = e, type = types and types[e] or 0, roadDevelopmentLocked = false, position0 = { x = p.x, y = p.y }, position1 = { x = p.x, y = p.y } }
    end
    if kind == "BES" then return {} end
    if kind == "NET" then return { edges = {} } end
    return realGet(e, kind)
  end
  _G.api.engine.util.octree.findEntitiesInCircle = function(_, _, kind) if kind == "BE" then return { 201, 202, 203 } end return {} end
  _G.api.engine.util.town.computeActualTownBuildingCapacityPerType = function() return { { 5 }, { 5 }, { 5 } } end
  _G.api.res.getBaseConfig = function() return { economy = { townDevelopment = { townGrowthMinDistrictFraction = 0 } } } end
  _G.api.engine.system.townBuildingSystem.getTown2BuildingMap = function() return { [1] = {} } end
  _G.api.type["enum"] = { BaseEdgeType = { NORMAL = 0, BRIDGE = 1, TUNNEL = 2 }, TransportMode = { CAR = 1 } }
  local at = {}
  _G.api.cmd.makeTownDevelopAtCmd = function(p) return { kind = "develop", e = 1, x = p.x, y = p.y } end
  local realSend = _G.api.cmd.sendCommand
  _G.api.cmd.sendCommand = function(cmd) if cmd.kind == "develop" then at[#at + 1] = cmd else realSend(cmd) end end
  math.randomseed(11)
  for _ = 1, 300 do w.step() end
  w.restore()
  return at
end

local function share(at, x)
  local n = 0
  for _, c in ipairs(at) do if c.x == x then n = n + 1 end end
  return n / #at
end

test("wiring: a town builds more often on the segment next to a stop with room, and as many times as without scoring", function()
  local at = visits({ [50] = { x = 300, y = 10, working = true, room = 1, share = 0, classifiedMs = 0, sampledMs = 0 } })
  ok(#at >= 250, "it kept building: " .. #at)
  ok(share(at, 300) > 0.45, "next to the stop " .. share(at, 300))
  ok(share(at, 300) < 0.8, "the other segments were still drawn")
  eq(#visits({}), #at, "the number of calls does not depend on the scoring")
end)

test("wiring: a town builds less often next to an overcrowded stop than next to none, and still builds there", function()
  local none = share(visits({}), 300)
  local full = share(visits({ [50] = { x = 300, y = 10, working = true, room = 1, share = 1, classifiedMs = 0, sampledMs = 0 } }), 300)
  ok(full < none, "full stop " .. full .. ", none " .. none)
  ok(full > 0.1, "not ruled out: " .. full)
end)

test("wiring: tunnels and bridges are never asked to build along", function()
  local at = visits({}, { [201] = 2, [202] = 1 })
  ok(#at >= 250, "it kept building: " .. #at)
  eq(share(at, 0), 1, "every call goes to the street on the ground")
end)

-- The wiring to the engine: building types arrive as 0/1/2 (PERSON_CAPACITY.type) and the steering works on 1/2/3, and the
-- town's buildings are turned into sites. Homes, shops and industry stand apart, three segments each lie next to one of
-- them, and only shops are short: every call must go to the segment whose nearest building is a shop.
test("wiring: with only shops short, every call goes to the segment next to a shop", function()
  local w = setup({ optionOn = true, towns = { [1] = false }, saved = { version = 1, usageMs = 1e9, towns = { [1] = entry({
    lastMs = 0, lastLogMs = 1e9, landUse = { 5, 10, 5 }, initial = { 5, 10, 5 },
  }) } } })
  withStopApi(w)
  local edges = { [201] = { x = 300, y = 0 }, [202] = { x = -300, y = 0 }, [203] = { x = 0, y = 300 } }
  -- building id -> position and engine type (0 homes, 1 shops, 2 industry), each next to one segment
  local buildings = { [301] = { x = 290, y = 0, type = 0 }, [302] = { x = -290, y = 0, type = 1 }, [303] = { x = 0, y = 290, type = 2 } }
  w.positions = { [1] = { x = 0, y = 0 }, [301] = buildings[301], [302] = buildings[302], [303] = buildings[303] }
  local COMP = _G.api.type.ComponentType
  COMP.BASE_EDGE, COMP.BASE_EDGE_STREET, COMP.TRANSPORT_NETWORK, COMP.TOWN_BUILDING, COMP.PERSON_CAPACITY = "BE", "BES", "NET", "TB", "PC"
  local realGet = _G.api.engine.getComponent
  _G.api.engine.getComponent = function(e, kind)
    if kind == "BE" then
      local p = edges[e]
      return { node0 = e, node1 = e, type = 0, roadDevelopmentLocked = false, position0 = { x = p.x, y = p.y }, position1 = { x = p.x, y = p.y } }
    end
    if kind == "BES" then return {} end
    if kind == "NET" then return { edges = {} } end
    if kind == "TB" then return { personCapacity = e + 1000 } end
    if kind == "PC" then return { type = buildings[e - 1000].type } end
    return realGet(e, kind)
  end
  _G.api.engine.util.octree.findEntitiesInCircle = function(_, _, kind) if kind == "BE" then return { 201, 202, 203 } end return {} end
  _G.api.engine.util.town.computeActualTownBuildingCapacityPerType = function() return { { 5 }, { 5 }, { 5 } } end
  _G.api.res.getBaseConfig = function() return { economy = { townDevelopment = { townGrowthMinDistrictFraction = 0 } } } end
  _G.api.engine.system.townBuildingSystem.getTown2BuildingMap = function() return { [1] = { 301, 302, 303 } } end
  _G.api.type["enum"] = { BaseEdgeType = { NORMAL = 0, BRIDGE = 1, TUNNEL = 2 }, TransportMode = { CAR = 1 } }
  local at = {}
  _G.api.cmd.makeTownDevelopAtCmd = function(p) return { kind = "develop", e = 1, x = p.x, y = p.y } end
  local realSend = _G.api.cmd.sendCommand
  _G.api.cmd.sendCommand = function(cmd) if cmd.kind == "develop" then at[#at + 1] = cmd else realSend(cmd) end end
  math.randomseed(5)
  for _ = 1, 100 do w.step() end
  w.restore()
  ok(#at >= 10, "it kept building: " .. #at)
  for _, c in ipairs(at) do eq(c.x, -300, "the call went next to the shop") end
end)

-- A town with no freight at all: nothing supplies its industry and no station carries cargo. Industry is short, and every
-- call still goes to a segment next to an industry building: the supply want is neutral, never a reason to build nothing.
test("wiring: a town with no freight still builds industry, next to its industry", function()
  local w = setup({ optionOn = true, towns = { [1] = false }, saved = { version = 1, usageMs = 1e9, towns = { [1] = entry({
    lastMs = 0, lastLogMs = 1e9, landUse = { 5, 5, 10 }, initial = { 5, 5, 10 },
  }) } } })
  withStopApi(w)
  w.industrialDemands = { { cargoTypeId = 4, demand = 20, supply = 0 } }
  local edges = { [201] = { x = 300, y = 0 }, [202] = { x = -300, y = 0 }, [203] = { x = 0, y = 300 } }
  local buildings = { [301] = { x = 290, y = 0, type = 0 }, [302] = { x = -290, y = 0, type = 1 }, [303] = { x = 0, y = 290, type = 2 } }
  w.positions = { [1] = { x = 0, y = 0 }, [301] = buildings[301], [302] = buildings[302], [303] = buildings[303] }
  local COMP = _G.api.type.ComponentType
  COMP.BASE_EDGE, COMP.BASE_EDGE_STREET, COMP.TRANSPORT_NETWORK, COMP.TOWN_BUILDING, COMP.PERSON_CAPACITY, COMP.STOCK_LIST = "BE", "BES", "NET", "TB", "PC", "SL"
  local realGet = _G.api.engine.getComponent
  _G.api.engine.getComponent = function(e, kind)
    if kind == "BE" then
      local p = edges[e]
      return { node0 = e, node1 = e, type = 0, roadDevelopmentLocked = false, position0 = { x = p.x, y = p.y }, position1 = { x = p.x, y = p.y } }
    end
    if kind == "BES" then return {} end
    if kind == "NET" then return { edges = {} } end
    if kind == "TB" then return { personCapacity = e + 1000 } end
    if kind == "PC" then return { type = buildings[e - 1000].type } end
    if kind == "SL" then return { stocks = { { type = 0 } }, stockDatas = { { consumeFrequency = 0 } } } end
    return realGet(e, kind)
  end
  _G.api.engine.util.octree.findEntitiesInCircle = function(_, _, kind) if kind == "BE" then return { 201, 202, 203 } end return {} end
  _G.api.engine.util.town.computeActualTownBuildingCapacityPerType = function() return { { 5 }, { 5 }, { 5 } } end
  _G.api.res.getBaseConfig = function() return { economy = { townDevelopment = { townGrowthMinDistrictFraction = 0 } } } end
  _G.api.engine.system.townBuildingSystem.getTown2BuildingMap = function() return { [1] = { 301, 302, 303 } } end
  _G.api.type["enum"] = { BaseEdgeType = { NORMAL = 0, BRIDGE = 1, TUNNEL = 2 }, TransportMode = { CAR = 1 }, StockListType = { InputStock = 0 } }
  local at = {}
  _G.api.cmd.makeTownDevelopAtCmd = function(p) return { kind = "develop", e = 1, x = p.x, y = p.y } end
  local realSend = _G.api.cmd.sendCommand
  _G.api.cmd.sendCommand = function(cmd) if cmd.kind == "develop" then at[#at + 1] = cmd else realSend(cmd) end end
  math.randomseed(5)
  for _ = 1, 100 do w.step() end
  w.restore()
  ok(#at >= 10, "it kept building: " .. #at)
  for _, c in ipairs(at) do eq(c.y, 300, "the call went next to the industry") end
end)

-- Seen in game: a save kept development off in every town while the script state listing those towns was gone (the
-- save had been played with a build without this script).
test("wiring: towns already off and not in the list are taken over, and given back with the option off", function()
  local w = setup({ optionOn = true, towns = { [1] = false, [2] = false, [3] = true } })
  w.step()
  for e = 1, 3 do ok(w.state().towns[e], "town " .. e .. " is taken") end
  local said = 0
  for _, line in ipairs(w.log) do
    if line:find("took over 2 towns whose development was already off", 1, true) then said = said + 1 end
  end
  eq(said, 1)
  w.step()
  ok(w.state().towns[1].confirmedOff, "treated like any other")
  w.optionOn = false
  w.step()
  for e = 1, 3 do eq(w.towns[e].developmentActive, true, "town " .. e .. " has the game's growth") end
  eq(next(w.state().towns), nil)
  w.restore()
end)
