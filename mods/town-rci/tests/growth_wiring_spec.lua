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

test("wiring: after an error in one copy, another copy of the module does not take the towns again", function()
  local worlds = {}
  local function make(o) local w = setup(o); worlds[#worlds + 1] = w; return w end
  local done, err = pcall(function()
    local w = make({ optionOn = true, towns = { [1] = true }, saved = nil })
    w.step()
    eq(w.towns[1].developmentActive, false, "taken")
    w.throwOn = function(kind) return kind == "init" end   -- makes the next step fail
    w.step()
    local s = w.state()
    eq(s.stopped, true, "the stop is saved")
    eq(w.towns[1].developmentActive, true, "given back")
    w.throwOn = function() return false end
    -- A second copy: same saved state, module-level variables fresh.
    local w2 = make({ optionOn = true, towns = { [1] = true }, saved = s })
    w2.step(); w2.step()
    eq(w2.towns[1].developmentActive, true, "left alone")
    eq(w2.count("dev", 1, false), 0, "no second take-over")
    -- Switching the option off clears the stop.
    local w3 = make({ optionOn = false, towns = { [1] = true }, saved = w2.state() })
    w3.step()
    eq(w3.state().stopped, false)
  end)
  for i = #worlds, 1, -1 do worlds[i].restore() end   -- each setup saved the previous override as "real"
  if not done then error(err, 0) end
end)
