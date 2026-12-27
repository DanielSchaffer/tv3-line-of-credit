-- Specs that run the real game script (town_growth.script.tl) against a fake game API in which calls can throw.
-- The rule: whatever fails, and wherever, no town the mod switched off is left off with nothing recording it, and
-- experience is sent at most once.
local test, eq, ok = T.test, T.eq, T.ok
local KEY = (ug_require "/town_rci/growth_option.tl").KEY
local SCRIPT = "town_rci/town_growth.script.tl"

-- Loads the script fresh (its session caches live in the module) with fake base-game modules and a fake `api`.
-- `world.towns[e]` = { developmentActive = bool }; `world.throwOn(kind, e, extra)` makes a call throw.
local function setup(opts)
  local world = {
    optionOn = opts.optionOn, now = 0, towns = {}, sent = {}, throwOn = function() return false end,
    xpFactorThrows = false, growthPerTick = opts.growthPerTick or 0,
  }
  for e, active in pairs(opts.towns) do
    world.towns[e] = { developmentActive = active, initialLandUseCapacities = { 10, 10, 10 }, sizeFactors = { 1, 1, 1 } }
  end
  local TOWN, TIME, SCRIPTC = {}, {}, {}
  local scriptState = { townState = {} }
  for e in pairs(world.towns) do scriptState.townState[e] = { experience = 0 } end
  _G.api = {
    type = { ComponentType = { TOWN = TOWN, GAME_TIME = TIME, GAME_SCRIPT = SCRIPTC } },
    util = { getDefaultDayDuration = function() return 1000 end },
    res = {},
    engine = {
      config = { getModParams = function() return { danielschaffer_town_rci = { [KEY] = world.optionOn and 1 or 0 } } end },
      util = {
        getWorld = function() return 0 end,
        town = { computeActualTownBuildingCapacityPerType = function() return { { 5 }, { 5 }, { 5 } } end },
      },
      getComponent = function(e, kind)
        if kind == TIME then return { gameTime = world.now } end
        if kind == TOWN then return world.towns[e] end
        if kind == SCRIPTC then return { state = scriptState } end
      end,
      entityExists = function(e) return world.towns[e] ~= nil end,
      forEachEntityWithComponent = function(fn) for e in pairs(world.towns) do fn(e) end end,
      system = { gameScriptSystem = { getEntityForGameScript = function() return 99 end } },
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
  _G.print = function() end
  _G.ug_require = function(path)
    if path == "::/scripts/entity_util.tl" then return {} end
    if path == "::/game_mechanics/towns/town_util.tl" then
      return { LineUsageRatingMultiplier = 1, getXpFactor = function(e)
        if world.xpFactorThrows then error("getXpFactor failed", 0) end
        return 1
      end }
    end
    if path == "::/game_mechanics/towns/town_cargo_util.tl" then return { growthPerTick = world.growthPerTick } end
    return realRequire(path)
  end
  LOADER.loaded[SCRIPT] = nil
  local script = realRequire("danielschaffer_town_rci::/" .. SCRIPT)
  _G.ug_require = realRequire
  world.restore = function() _G.print = realPrint; _G.api = nil end

  local saved = opts.saved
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
