-- Specs that run the real game script (town_growth.script.tl) in the fake game, with calls that throw.
-- The rule: whatever fails, and wherever, no town the mod switched off is left off with nothing recording it, and
-- experience is sent at most once.
local fake = require("fake_game")
local eq, ok = T.eq, T.ok
local KEY = (ug_require "/urban_development/growth_option.tl").KEY
local SCRIPT = "urban_development/town_growth.script.tl"

-- Adds the towns ([e] = whether development is on) to the world `g` and starts the script. Without `saved` it is a new
-- game. `noBase`: towns without a base experience record. `w.throwOn(kind, e, active)` says which commands throw.
local function setup(g, opts)
  for e, active in pairs(opts.towns) do g:addTown(e, { active = active, noExperience = opts.noBase and opts.noBase[e] }) end
  g:addSavedScript("trexarming_urban_development::/urban_development/depots.gs", function() return {} end)   -- never saved
  local w = { towns = {}, log = g.log }
  for e in pairs(opts.towns) do w.towns[e] = g.entities[e].TOWN end
  function w.option(on) g.modParams.trexarming_urban_development = { [KEY] = on and 1 or 0 } end
  w.option(opts.optionOn)
  w.throwOn = function() return false end
  g.refuse = function(kind, e, active) return w.throwOn(kind, e, active) end
  local s = g:start(SCRIPT, opts.saved)
  w.script = s
  function w.step() s:step(10000) end
  function w.state() return s.state.value end
  function w.count(kind, e) return #g:sentOf(kind, e) end
  function w.stopSearches()
    local n = 0
    for _, search in ipairs(g.searches) do if search.kind == "STATION" then n = n + 1 end end
    return n
  end
  return w
end

local function entry(extra)
  local e = { landUse = { 1, 2, 3 }, initial = { 10, 10, 10 }, takenAtMs = 0, confirmedOff = true, xpPending = 0, lastMs = 1e9 }
  for k, v in pairs(extra or {}) do e[k] = v end
  return e
end

fake.case("wiring: a town whose give-back throws before development is on stays recorded, and is retried", function(g)
  g.problemsExpected = true
  local w = setup(g, { optionOn = false, towns = { [1] = false, [2] = false, [3] = false }, saved = {
    version = 1, topUpBroken = false, towns = { [1] = entry(), [2] = entry(), [3] = entry({ xpPending = 5 }) },
  } })
  w.throwOn = function(kind, e, active) return kind == "development" and e == 3 and active == true end
  w.step()
  local s = w.state()
  eq(s.towns[1], nil, "town 1 was given back"); eq(s.towns[2], nil)
  ok(s.towns[3], "town 3 is still off in the engine, so it is still in the saved state")
  eq(s.towns[3].xpPending, 0, "its experience was sent and is recorded as sent")
  eq(w.count("_debugAddExperience", 3), 1)
  w.throwOn = function() return false end
  w.step()
  eq(w.state().towns[3], nil, "retried and given back")
  eq(w.towns[3].developmentActive, true)
  eq(w.count("_debugAddExperience", 3), 1, "experience sent once in total")
end)

fake.case("wiring: a throwing initial-capacity restore after development is on does not leave the town recorded as off", function(g)
  g.problemsExpected = true
  local w = setup(g, { optionOn = false, towns = { [1] = false }, saved = { version = 1, towns = { [1] = entry({ xpPending = 2 }) } } })
  w.throwOn = function(kind) return kind == "initial" end
  w.step()
  eq(w.towns[1].developmentActive, true)
  eq(w.state().towns[1], nil)
  eq(w.count("_debugAddExperience", 1), 1)
end)

fake.case("wiring: a malformed saved entry is kept by migrate and given back", function(g)
  local w = setup(g, { optionOn = false, towns = { [1] = false, [2] = false }, saved = {
    version = 1, towns = { [1] = "junk", [2] = entry() },
  } })
  w.step()
  eq(w.towns[1].developmentActive, true, "the malformed entry's town was given its development back")
  eq(w.towns[2].developmentActive, true)
  eq(next(w.state().towns), nil)
end)

fake.case("wiring: a failure while taking towns over gives back every town the mod switched off", function(g)
  g.problemsExpected = true
  local w = setup(g, { optionOn = true, towns = { [1] = true, [2] = true }, saved = { version = 1, towns = {} } })
  w.throwOn = function(kind, e, active) return kind == "development" and e == 2 and active == false end
  w.step()
  eq(w.towns[1].developmentActive, true); eq(w.towns[2].developmentActive, true)
  eq(next(w.state().towns), nil, "nothing is left recorded for a town that is on")
end)

fake.case("wiring: experience accrual throwing outside the visit loop gives the town back, experience sent once", function(g)
  g.problemsExpected = true
  g.modules["::/game_mechanics/towns/town_cargo_util.tl"].growthPerTick = 1
  local w = setup(g, { optionOn = true, towns = { [1] = false }, saved = {
    version = 1, towns = { [1] = entry({ xpPending = 3 }) },
  } })
  g.modules["::/game_mechanics/towns/town_util.tl"].getXpFactor = function() error("getXpFactor failed", 0) end
  w.step()
  eq(w.towns[1].developmentActive, true, "given back after the error")
  eq(w.count("_debugAddExperience", 1), 1, "the 3 held were sent once")
  eq(w.state().towns[1], nil)
end)

fake.case("wiring: a minimal entry that is not visited does not stop the control (no landUse for the summary)", function(g)
  local w = setup(g, { optionOn = true, towns = { [1] = false }, noBase = { [1] = true }, saved = {
    version = 1, towns = { [1] = {} },
  } })
  g.now = 1e9   -- long enough since lastLogMs = 0 that the summary is due
  w.step()
  eq(w.towns[1].developmentActive, false, "the control did not fail and give the town back: " .. table.concat(w.log, " | "))
  ok(w.state().towns[1], "the town is still ours")
  w.step()
  eq(w.towns[1].developmentActive, false, "nor on a later step")
end)

fake.case("wiring: a give-back whose experience send throws keeps the experience, and sends it once on the retry", function(g)
  g.problemsExpected = true
  local w = setup(g, { optionOn = false, towns = { [1] = false }, saved = {
    version = 1, towns = { [1] = entry({ xpPending = 4 }) },
  } })
  w.throwOn = function(kind) return kind == "event" end
  w.step()
  ok(w.state().towns[1], "still recorded")
  eq(w.state().towns[1].xpPending, 4, "the held experience was not lost")
  eq(w.count("_debugAddExperience", 1), 0)
  w.throwOn = function() return false end
  w.step()
  eq(w.state().towns[1], nil, "given back on the retry")
  eq(w.count("_debugAddExperience", 1), 1, "sent once")
end)

fake.case("wiring: a log line that throws during give-back does not skip the save", function(g)
  g.problemsExpected = true
  local w = setup(g, { optionOn = false, towns = { [1] = false, [2] = false }, saved = {
    version = 1, towns = { [1] = entry({ xpPending = 3 }), [2] = entry() },
  } })
  w.throwOn = function(kind, e, active) return kind == "development" and e == 2 and active == true end
  local realPrint = print
  _G.print = function(m) realPrint(m); if m:find("back failed", 1, true) then error("print failed", 0) end end
  local stepped, err = pcall(w.step)
  ok(stepped, "the step did not throw: " .. tostring(err))
  eq(w.state().towns[1], nil, "town 1 saved as given back")
  eq(w.count("_debugAddExperience", 1), 1)
  ok(w.state().towns[2], "town 2 still recorded")
end)

-- Stop usage is sampled by whichever copy finds it due: the gate is the game time saved in the state.
fake.case("wiring: stops are sampled no earlier than a minute after the first step, then once per interval", function(g)
  local w = setup(g, { optionOn = true, towns = { [1] = false }, saved = { version = 1, towns = { [1] = entry({ lastLogMs = 1e9 }) } } })
  for _ = 1, 6 do w.step() end
  eq(w.stopSearches(), 0, "nothing in the first minute (steps at 10 s to 60 s)")
  w.step()
  eq(w.stopSearches(), 1, "first sample at 70 s")
  w.step()
  eq(w.stopSearches(), 1, "10 s later is too soon")
  w.step()
  eq(w.stopSearches(), 2)
  eq(w.state().usageMs, 90000, "the time of the sample is saved, so another copy sees it")
end)

fake.case("wiring: a sample that another copy took a moment ago is not taken again", function(g)
  local w = setup(g, { optionOn = true, towns = { [1] = false }, saved = { version = 1, usageMs = 1e9, towns = { [1] = entry({ lastLogMs = 1e9 }) } } })
  for _ = 1, 12 do w.step() end
  eq(w.stopSearches(), 0)
end)

fake.case("wiring: a failing stop reading is logged once and does not give the town back", function(g)
  g.problemsExpected = true
  local w = setup(g, { optionOn = true, towns = { [1] = false }, saved = { version = 1, towns = { [1] = entry({ lastLogMs = 1e9 }) } } })
  local tries = 0
  _G.api.engine.util.octree.findEntitiesInCircle = function() tries = tries + 1; error("octree failed", 0) end
  for _ = 1, 12 do w.step() end
  ok(tries >= 2, "it kept trying")
  eq(w.towns[1].developmentActive, false, "the town was not given back")
  ok(w.state().towns[1])
  local logged = 0
  for _, line in ipairs(w.log) do if line:find("reading stop usage failed", 1, true) then logged = logged + 1 end end
  eq(logged, 1)
end)

-- A town with a road segment 300 m east, west and north of its centre and one building next to each, of the types given in
-- that order (0 homes, 1 shops, 2 industry). Its targets are `landUse`, and it has 5 built of each.
local function builtTown(g, landUse, types, stops)
  local w = setup(g, { optionOn = true, towns = { [1] = false }, saved = { version = 1, usageMs = 1e9, stops = stops, towns = {
    [1] = entry({ lastMs = 0, lastLogMs = 1e9, landUse = landUse, initial = landUse }),
  } } })
  for i, at in ipairs({ { 300, 0 }, { -300, 0 }, { 0, 300 } }) do
    g:addEdge(200 + i, at[1], at[2])
    g:addBuilding(300 + i, { town = 1, x = at[1] * 29 / 30, y = at[2] * 29 / 30, type = types[i] })
  end
  return w
end

-- The town needs homes and three segments beside homes are candidates; the one next to a free stop is drawn most. Runs 300
-- steps with the given saved stops (and segment types, normal when not given) and returns the develop commands sent.
local function visits(stops, types)
  local g = fake.new()
  local w = builtTown(g, { 11, 5, 5 }, { 0, 0, 0 }, stops)
  for e, kind in pairs(types or {}) do g.entities[e].BASE_EDGE.type = kind end
  math.randomseed(11)
  for _ = 1, 300 do w.step() end
  g:restore()
  eq(g:logged("PROBLEM"), nil); eq(g.unknown, nil)
  return g:sentOf("develop")
end

local function share(at, x)
  local n = 0
  for _, c in ipairs(at) do if c.x == x then n = n + 1 end end
  return n / #at
end

fake.case("wiring: a town builds more often on the segment next to a stop with room, and as many times as without scoring", function(g)
  local at = visits({ [50] = { x = 300, y = 10, working = true, room = 1, share = 0, classifiedMs = 0, sampledMs = 0 } })
  ok(#at >= 250, "it kept building: " .. #at)
  ok(share(at, 300) > 0.45, "next to the stop " .. share(at, 300))
  ok(share(at, 300) < 0.8, "the other segments were still drawn")
  eq(#visits({}), #at, "the number of calls does not depend on the scoring")
end)

fake.case("wiring: a town builds less often next to an overcrowded stop than next to none, and still builds there", function(g)
  local none = share(visits({}), 300)
  local full = share(visits({ [50] = { x = 300, y = 10, working = true, room = 1, share = 1, classifiedMs = 0, sampledMs = 0 } }), 300)
  ok(full < none, "full stop " .. full .. ", none " .. none)
  ok(full > 0.1, "not ruled out: " .. full)
end)

fake.case("wiring: tunnels and bridges are never asked to build along", function(g)
  local at = visits({}, { [201] = 2, [202] = 1 })
  ok(#at >= 250, "it kept building: " .. #at)
  eq(share(at, 0), 1, "every call goes to the street on the ground")
end)

-- The wiring to the engine: building types arrive as 0/1/2 (PERSON_CAPACITY.type) and the steering works on 1/2/3, and the
-- town's buildings are turned into sites. Homes, shops and industry stand apart, and only shops are short: every call must
-- go to the segment whose nearest building is a shop.
fake.case("wiring: with only shops short, every call goes to the segment next to a shop", function(g)
  local w = builtTown(g, { 5, 10, 5 }, { 0, 1, 2 })
  math.randomseed(5)
  for _ = 1, 100 do w.step() end
  local at = g:sentOf("develop")
  ok(#at >= 10, "it kept building: " .. #at)
  for _, c in ipairs(at) do eq(c.x, -300, "the call went next to the shop") end
end)

-- A town with no freight at all: nothing supplies its industry and no station carries cargo. Industry is short, and every
-- call still goes to a segment next to an industry building: the supply want is neutral, never a reason to build nothing.
fake.case("wiring: a town with no freight still builds industry, next to its industry", function(g)
  local w = builtTown(g, { 5, 5, 10 }, { 0, 1, 2 })
  g.entities[1].demands = { { cargoTypeId = 4, demand = 20, supply = 0 } }
  g:add(700, { STOCK_LIST = { stocks = { { cargoType = 4, type = 0 } }, stockDatas = { { consumeFrequency = 0 } } }, stockCounts = {} })
  g.entities[303].TOWN_BUILDING.stockList = 700
  math.randomseed(5)
  for _ = 1, 100 do w.step() end
  local at = g:sentOf("develop")
  ok(#at >= 10, "it kept building: " .. #at)
  for _, c in ipairs(at) do eq(c.y, 300, "the call went next to the industry") end
end)

-- The three standard cases (AGENTS.md, Tests).
fake.case("wiring: a new game takes the towns over and builds without errors", function(g)
  local w = setup(g, { optionOn = true, towns = { [1] = true, [2] = true } })
  g:addEdge(201, 0, 10)
  for _ = 1, 100 do w.step() end
  for e = 1, 2 do
    ok(w.state().towns[e], "town " .. e .. " is taken")
    eq(w.towns[e].developmentActive, false)
  end
end)

fake.case("wiring: events before the first update are ignored, and the update after them starts the state", function(g)
  local w = setup(g, { optionOn = true, towns = { [1] = true } })
  g:addBuilding(301, { town = 1, x = 0, y = 0, type = 0 })
  g:addBuilding(302, { town = 1, x = 50, y = 0, type = 1 })
  w.script:deliver(302, 4)
  w.script:arrive(302, 301)
  w.script:event("Towns", "addExperiencePercentage", { townEntity = 1, amount = 0.1 })
  eq(next(w.state()), nil, "nothing is saved")
  w.step()
  ok(w.state().towns[1])
end)

fake.case("wiring: a building, a street, a line and a stop removed between steps do not stop the control", function(g)
  local w = builtTown(g, { 5, 10, 5 }, { 0, 1, 2 })
  w.state().usageMs = nil   -- sample the stops
  local MODE = fake.ENUM.TransportMode
  g:add(901, { TRANSPORT_VEHICLE = { userStopped = false } })
  g:addLine(800, { modes = { [MODE.BUS] = true }, stops = 2, vehicles = { 901 }, usage = { [0] = { 5, 50 } } })
  g:addStation(50, { x = 100, y = 0, lines = { 800 }, overflow = 0, capacity = 10 })
  g:addStation(51, { x = -100, y = 0, lines = { 800 }, overflow = 0, capacity = 10 })
  for _ = 1, 30 do w.step() end
  ok(w.state().stops[50], "the stop was found"); ok(w.state().stops[51])
  g:removeBuilding(301); g:remove(201); g:remove(50); g:remove(800)
  g.entities[51].lines = {}
  w.script:deliver(302, 4)
  for _ = 1, 30 do w.step() end
  eq(w.state().stops[50], nil); ok(w.state().stops[51])
  eq(w.towns[1].developmentActive, false, "the town is still ours")
end)

fake.case("wiring: deliveries, arrivals and experience events count for a town the mod controls", function(g)
  local w = builtTown(g, { 5, 5, 5 }, { 0, 1, 2 })
  local function pending() return w.state().towns[1].xpPending + (w.state().towns[1].xpCarry or 0) end
  local before = pending()
  for _, send in ipairs({
    function() w.script:deliver(302, 4) end,
    function() w.script:arrive(302, 301) end,
    function() w.script:event("Towns", "addExperiencePercentage", { townEntity = 1, amount = 0.5 }) end,
  }) do
    send()
    ok(pending() > before, "counted")
    before = pending()
  end
end)

-- Seen in game: a save kept development off in every town while the script state listing those towns was gone (the
-- save had been played with a build without this script).
fake.case("wiring: towns already off and not in the list are taken over, and given back with the option off", function(g)
  local w = setup(g, { optionOn = true, towns = { [1] = false, [2] = false, [3] = true } })
  w.step()
  for e = 1, 3 do ok(w.state().towns[e], "town " .. e .. " is taken") end
  local said = 0
  for _, line in ipairs(w.log) do
    if line:find("took over 2 towns whose development was already off", 1, true) then said = said + 1 end
  end
  eq(said, 1)
  w.step()
  ok(w.state().towns[1].confirmedOff, "treated like any other")
  w.option(false)
  w.step()
  for e = 1, 3 do eq(w.towns[e].developmentActive, true, "town " .. e .. " has the game's growth") end
  eq(next(w.state().towns), nil)
end)

-- The town card's "Earned Last Year" reads the town's log book, so what is passed on is logged there too.
local function arrivals(g, n)
  local w = setup(g, { optionOn = true, towns = { [1] = true } })
  g:addBuilding(100, { town = 1, x = 0, y = 0, type = 0 })
  g:addBuilding(101, { town = 1, x = 10, y = 0, type = 0 })
  w.step(); w.step()   -- taken over, then seen to be off
  for _ = 1, n do w.script:arrive(100, 101) end
  return w
end

local function logged(g)
  local out = {}
  for _, c in ipairs(g:sentOf("journal", 1)) do
    for _, item in ipairs(c.entries) do out[item[1]] = (out[item[1]] or 0) + item[2] end
  end
  return out
end

fake.case("wiring: passenger experience is written to the town's log book once, when it is passed on", function(g)
  local w = arrivals(g, 10)
  eq(w.count("journal"), 0, "nothing before the next step")
  w.step()
  local log = logged(g)
  ok(log.experience_raw_0_passenger and log.experience_raw_0_passenger > 0, "raw amount logged")
  eq(log.experience_gain_0_passenger, g:sentOf("_debugAddExperience", 1)[1].param.amount, "the gain is what was passed on")
  w.step()
  eq(w.count("journal"), 1, "written once")
end)

fake.case("wiring: a log book write that throws is logged and the town stays managed", function(g)
  g.problemsExpected = true
  local w = arrivals(g, 10)
  w.throwOn = function(kind) return kind == "journal" end
  w.step()
  ok(g:logged("writing the town card's experience failed"))
  eq(w.towns[1].developmentActive, false)
  eq(w.count("_debugAddExperience", 1), 1, "the experience was still passed on")
end)
