-- Specs for where a town builds: site_score.tl (the odds), stop_usage.tl (share of time full), the saved stop records
-- (growth_state.tl) and transport_reader.tl against a fake game API.
local test, eq, ok = T.test, T.eq, T.ok
local score = ug_require "/urban_development/site_score.tl"
local usage = ug_require "/urban_development/stop_usage.tl"
local gstate = ug_require "/urban_development/growth_state.tl"
local config = ug_require "/urban_development/growth_config.tl"

local function near(a, b, tol, msg)
  if math.abs(a - b) > (tol or 1e-9) then error((msg or "") .. " expected " .. tostring(b) .. " got " .. tostring(a), 2) end
end

-- ---- site_score -------------------------------------------------------------------------------------------------

test("score: closeness is 1 at the centre, half at the scale, and never 0", function()
  eq(score.closeness(0, 300), 1)
  near(score.closeness(300, 300), 0.5)
  ok(score.closeness(100000, 300) > 0)
  ok(score.closeness(100, 300) > score.closeness(200, 300))
end)

test("score: a stop's score is 1 at never full, 0 at half, -1 at always full; the room only lowers the good side", function()
  eq(score.stopScore(0, 1, 0.3), 1)
  near(score.stopScore(0.25, 1, 0.3), 0.5)
  near(score.stopScore(0, 0, 0.3), 0.3)
  near(score.stopScore(0.25, 0.5, 0.3), 0.5 * 0.65)
  eq(score.stopScore(0.5, 1, 0.3), 0)
  near(score.stopScore(0.75, 1, 0.3), -0.5)
  eq(score.stopScore(1, 1, 0.3), -1)
  eq(score.stopScore(1, 0, 0.3), -1, "no room never makes it worse than overcrowded")
  near(score.stopScore(0.75, 0, 0.3), -0.5)
end)

test("score: bestStop takes the best counted stop in range and ignores the rest", function()
  local stops = {
    { x = 0, y = 0, share = 0.8, room = 1, working = true },     -- near, mostly full
    { x = 100, y = 0, share = 0.1, room = 1, working = true },   -- in range, usually free: best
    { x = 10, y = 0, share = 0, room = 1, working = false },     -- no working line
    { x = 900, y = 0, share = 0, room = 1, working = true },     -- out of range
  }
  near(score.bestStop(0, 0, stops, 250, 0.3), 0.8)
  eq(score.bestStop(5000, 0, stops, 250, 0.3), 0, "no stop in range")
  near(score.bestStop(0, 0, { stops[1] }, 250, 0.3), -0.6, 1e-9, "only a bad stop: negative")
end)

test("score: a stop whose lines have no room is worth less than one with room, at the same fullness", function()
  local roomy = score.bestStop(0, 0, { { x = 0, y = 0, share = 0.2, room = 0.9, working = true } }, 250, 0.3)
  local packed = score.bestStop(0, 0, { { x = 0, y = 0, share = 0.2, room = 0, working = true } }, 250, 0.3)
  ok(roomy > packed and packed > 0)
end)

test("score: road value is the lowest ratio over the free-flow ratio, from 0 to 1", function()
  eq(score.roadValue(nil, 0.67), 0)
  eq(score.roadValue(0, 0.67), 0)
  near(score.roadValue(0.335, 0.67), 0.5)
  eq(score.roadValue(0.67, 0.67), 1)
  eq(score.roadValue(0.9, 0.67), 1)
end)

test("score: the Traffic Sensitivity scales the road bonus, Off removes it, and the scale is capped", function()
  local cap = config.ROAD_SENSITIVITY_CAP
  eq(score.roadBonus(1, 0, cap), 0, "Off: roads make no difference")
  near(score.roadBonus(1, 0.5, cap), 0.5)
  eq(score.roadBonus(1, 1, cap), 1, "Normal is as before")
  eq(score.roadBonus(1, 3, cap), cap, "Extreme is capped")
end)

test("score: a site next to a free stop beats an equally close one without, but the far one is still drawn", function()
  local needs = ug_require "/urban_development/site_needs.tl"
  local params = { roadBonus = config.ROAD_BONUS, shopsFull = config.NEAR_SHOPS_FULL, homesFull = 30, noiseSensitivity = 1, noiseCap = 5 }
  local function odds(distance, stop) return needs.odds(config.FALLBACK_SUB_TYPE, { closeness = score.closeness(distance, 300), stop = stop, road = 0 }, params) end
  local near_, nearStop, far = odds(100, 0), odds(100, 0.9), odds(900, 0)
  ok(nearStop > near_ and near_ > far)
  math.randomseed(7)
  local farDrawn = 0
  for _ = 1, 4000 do
    if score.pick({ nearStop, far }, 1, math.random)[1] == 2 then farDrawn = farDrawn + 1 end
  end
  ok(farDrawn > 100, "the far site is drawn now and then (" .. farDrawn .. " of 4000)")
  ok(farDrawn < 2000, "but the site by the stop is drawn more often")
end)

test("score: pick draws different indices by weight, and fewer when there are fewer", function()
  eq(score.pick({ 1, 1, 2 }, 1, function() return 0 end)[1], 1)
  eq(score.pick({ 1, 1, 2 }, 1, function() return 0.99 end)[1], 3)
  eq(score.pick({ 1, 1, 2 }, 1, function() return 0.3 end)[1], 2)
  local two = score.pick({ 1, 1, 2 }, 2, function() return 0.99 end)
  eq(#two, 2); eq(two[1], 3); eq(two[2], 2)
  eq(#score.pick({ 1, 1 }, 5, math.random), 2)
  eq(#score.pick({}, 3, math.random), 0)
  math.randomseed(3)
  local count = { 0, 0 }
  for _ = 1, 10000 do local i = score.pick({ 1, 9 }, 1, math.random)[1]; count[i] = count[i] + 1 end
  ok(count[1] > 800 and count[1] < 1200, "weight 1 of 10 is drawn about a tenth of the time: " .. count[1])
end)

-- ---- stop_usage -------------------------------------------------------------------------------------------------

test("usage: the first reading is the share; later ones fade old readings by the half-life", function()
  local rec = { share = 0 }
  usage.observe(rec, 1000, true, 600000)
  eq(rec.share, 1); eq(rec.sampledMs, 1000)
  usage.observe(rec, 1000 + 600000, false, 600000)
  near(rec.share, 0.5, 1e-9, "one half-life after")
  usage.observe(rec, 1000 + 1200000, false, 600000)
  near(rec.share, 0.25, 1e-9, "two half-lives")
end)

test("usage: the share does not depend on how often it is sampled", function()
  local a, b = { share = 0 }, { share = 0 }
  usage.observe(a, 0, true, 600000); usage.observe(b, 0, true, 600000)
  usage.observe(a, 600000, false, 600000)
  for t = 60000, 600000, 60000 do usage.observe(b, t, false, 600000) end
  near(a.share, b.share, 1e-9)
end)

test("usage: a stop full 40 % of the time (in spikes) weighs more than one that is full 90 % of the time", function()
  local spiky, chronic = { share = 0 }, { share = 0 }
  local t = 0
  for i = 1, 3000 do
    t = t + 12000
    usage.observe(spiky, t, (i % 50) < 20, 600000)     -- full for 20 of every 50 samples (10 minutes)
    usage.observe(chronic, t, (i % 50) < 45, 600000)
  end
  ok(spiky.share > 0.2 and spiky.share < 0.6, "spiky " .. spiky.share)
  ok(chronic.share > 0.7, "chronic " .. chronic.share)
  ok(1 - spiky.share > 1 - chronic.share)
end)

test("usage: pickRead takes counted stops only, the unread first and then the longest unread", function()
  local stops = {
    [1] = { working = true, sampledMs = 500 }, [2] = { working = true, sampledMs = 100 },
    [3] = { working = false }, [4] = { working = true }, [5] = { working = true, sampledMs = 300 },
  }
  local picked = usage.pickRead(stops, 3)
  eq(#picked, 3); eq(picked[1], 4); eq(picked[2], 2); eq(picked[3], 5)
  eq(#usage.pickRead(stops, 10), 4)
end)

test("usage: pickClassify takes the stops never looked at first, then those due again, within the limit", function()
  local stops = {
    [1] = { classifiedMs = 1000 }, [2] = { classifiedMs = 50000 }, [3] = {}, [4] = { classifiedMs = 0 },
  }
  local picked = usage.pickClassify(stops, 70000, 60000, 3)
  eq(#picked, 3); eq(picked[1], 3); eq(picked[2], 4); eq(picked[3], 1)
  eq(#usage.pickClassify(stops, 70000, 60000, 10), 3, "stop 2 is not due yet")
end)

test("usage: a stop that stops working loses its history and starts again when it works again", function()
  local rec = { share = 0.8, sampledMs = 5, working = true, room = 1 }
  usage.classified(rec, 100, false, 0)
  eq(rec.working, false); eq(rec.share, 0); eq(rec.sampledMs, nil); eq(rec.classifiedMs, 100)
  usage.classified(rec, 200, true, 0.5)
  eq(rec.working, true); eq(rec.room, 0.5)
  usage.observe(rec, 300, false, 600000)
  eq(rec.share, 0)
end)

-- ---- saved state ------------------------------------------------------------------------------------------------

test("state: a state saved without stop records gets empty ones, and keeps its towns", function()
  local s = gstate.migrate({ version = 1, towns = { [7] = { landUse = { 1, 2, 3 } } } }, 1)
  eq(next(s.stops), nil); eq(s.usageMs, 0); eq(s.searchCursor, 0)
  ok(s.towns[7])
end)

test("state: stop records are kept as saved", function()
  local s = gstate.migrate({ version = 1, towns = {}, usageMs = 5000, searchCursor = 2, stops = {
    [10] = { x = 1, y = 2, working = true, room = 0.5, share = 0.25, sampledMs = 99, classifiedMs = 80 },
  } }, 1)
  eq(s.usageMs, 5000); eq(s.searchCursor, 2)
  eq(s.stops[10].share, 0.25); eq(s.stops[10].sampledMs, 99); eq(s.stops[10].working, true)
end)

-- ---- transport_reader in the fake game --------------------------------------------------------------------------

local fake = require("fake_game")
local MODE, PROBLEM = fake.ENUM.TransportMode, fake.ENUM.LineProblem

local function load(g) return g:load("urban_development/transport_reader.tl") end

-- A world with town 1 at (0,0), town 2 at (5000,0), a running vehicle 901 and a stopped one 902.
local function readerCase(name, run)
  fake.case(name, function(g)
    g:addTown(1, { x = 0, y = 0 })
    g:addTown(2, { x = 5000, y = 0 })
    g:add(901, { TRANSPORT_VEHICLE = { userStopped = false } })
    g:add(902, { TRANSPORT_VEHICLE = { userStopped = true } })
    run(g)
  end)
end

local function state() return gstate.fresh(1) end

local BUS = { [MODE.BUS] = true }
local TRAIN = { [MODE.TRAIN] = true, [MODE.ELECTRIC_TRAIN] = true }

readerCase("reader: finds stops near a controlled town, counts those with a working local line and reads whether they are full", function(g)
  g:addStation(10, { x = 10, y = 0, lines = { 100 }, overflow = 3, capacity = 100 })
  g:addStation(11, { x = 20, y = 0, lines = {}, overflow = 0, capacity = 100 })
  g:addLine(100, { modes = BUS, stops = 3, vehicles = { 901 }, usage = { [0] = { 30, 120 } } })
  local reader = load(g)
  local s = state()
  reader.sample(s, 5000, { 1 }, { 1, 2 })
  ok(s.stops[10] and s.stops[11])
  eq(s.stops[10].working, true); near(s.stops[10].room, 0.75)
  eq(s.stops[11].working, false)
  eq(s.stops[10].share, 1, "over capacity counts as full")
  eq(s.stops[11].sampledMs, nil, "a stop with no line is not read")
end)

readerCase("reader: trams count, trucks do not, a train counts only when one town is all it serves", function(g)
  g:addStation(10, { x = 0, y = 0, lines = { 100 }, overflow = 0, capacity = 100 })   -- light rail (tram mode)
  g:addStation(11, { x = 0, y = 0, lines = { 101 }, overflow = 0, capacity = 100 })   -- trucks
  g:addStation(12, { x = 0, y = 0, lines = { 102 }, overflow = 0, capacity = 100 })   -- train inside town 1
  g:addStation(13, { x = 0, y = 0, lines = { 103 }, overflow = 0, capacity = 100 })   -- train between towns 1 and 2
  g:addStation(14, { x = 0, y = 0, lines = { 104 }, overflow = 0, capacity = 100 })   -- freight train inside town 1
  g:addLine(100, { modes = { [MODE.ELECTRIC_TRAM] = true }, stops = 2, vehicles = { 901 }, usage = { [0] = { 0, 40 } } })
  g:addLine(101, { modes = { [MODE.TRUCK] = true }, stops = 2, vehicles = { 901 }, usage = { [0] = { 0, 0 } } })
  g:addLine(102, { modes = TRAIN, stops = 2, vehicles = { 901 }, usage = { [0] = { 10, 100 } }, towns = { 1 } })
  g:addLine(103, { modes = TRAIN, stops = 2, vehicles = { 901 }, usage = { [0] = { 10, 100 } }, towns = { 1, 2 } })
  g:addLine(104, { modes = TRAIN, stops = 2, vehicles = { 901 }, usage = { [0] = { 0, 0 } }, towns = { 1 } })
  local reader = load(g)
  local s = state()
  config.LINES_PER_SAMPLE = 5
  reader.sample(s, 5000, { 1 }, { 1, 2 })
  eq(s.stops[10].working, true, "tram and light rail")
  eq(s.stops[14].working, false, "a bus line with no passenger capacity")
  eq(s.stops[11].working, false, "trucks")
  eq(s.stops[12].working, true, "train inside one town")
  eq(s.stops[13].working, false, "train between towns")
end)

readerCase("reader: a line with one stop, no vehicle, only stopped vehicles or a fatal problem does not count", function(g)
  for i = 1, 5 do g:addStation(10 + i, { x = 0, y = 0, lines = { 100 + i }, overflow = 0, capacity = 100 }) end
  g:addLine(101, { modes = BUS, stops = 1, vehicles = { 901 }, usage = { [0] = { 0, 10 } } })
  g:addLine(102, { modes = BUS, stops = 3, vehicles = {}, usage = { [0] = { 0, 10 } } })
  g:addLine(103, { modes = BUS, stops = 3, vehicles = { 902 }, usage = { [0] = { 0, 10 } } })
  g:addLine(104, { modes = BUS, stops = 3, vehicles = { 901 }, usage = { [0] = { 0, 10 } } })
  g:addLine(105, { modes = BUS, stops = 3, vehicles = { 901 }, usage = { [0] = { 0, 10 } } })
  g.lineProblems = { { 104, PROBLEM.NO_PATH }, { 105, PROBLEM.DOUBLE_STATIONS } }
  local reader = load(g)
  local s = state()
  config.LINES_PER_SAMPLE = 5
  reader.sample(s, 5000, { 1 }, { 1 })
  for id = 11, 14 do eq(s.stops[id].working, false, "stop " .. id) end
  eq(s.stops[15].working, true, "a problem that does not stop the line is not fatal")
end)

readerCase("reader: the best room among a stop's lines counts, and a stop that is gone is dropped", function(g)
  g:addStation(10, { x = 0, y = 0, lines = { 100, 101 }, overflow = 0, capacity = 100 })
  g:addStation(11, { x = 0, y = 0, lines = { 100 }, overflow = 0, capacity = 100 })
  g:addLine(100, { modes = BUS, stops = 2, vehicles = { 901 }, usage = { [0] = { 100, 100 } } })
  g:addLine(101, { modes = BUS, stops = 2, vehicles = { 901 }, usage = { [0] = { 20, 100 } } })
  local reader = load(g)
  local s = state()
  reader.sample(s, 5000, { 1 }, { 1 })
  near(s.stops[10].room, 0.8); near(s.stops[11].room, 0)
  g:remove(11)
  reader.sample(s, 20000, { 1 }, { 1 })
  eq(s.stops[11], nil); ok(s.stops[10])
end)

readerCase("reader: a stop that exists but has lost its station component is dropped and never asked for its usage", function(g)
  g:addStation(10, { x = 0, y = 0, lines = { 100 }, overflow = 0, capacity = 100 })
  g:addStation(11, { x = 0, y = 0, lines = { 100 }, overflow = 0, capacity = 100 })
  g:addLine(100, { modes = BUS, stops = 2, vehicles = { 901 }, usage = { [0] = { 0, 10 } } })
  local reader = load(g)
  local s = state()
  reader.sample(s, 0, { 1 }, { 1 })
  g.entities[11].STATION = nil   -- the usage of such an entity throws
  local reads = g.usageReads
  reader.sample(s, 600000, { 1 }, { 1 })
  eq(s.stops[11], nil); ok(s.stops[10])
  ok(g.usageReads > reads)
end)

readerCase("reader: stops are searched around the controlled towns in turn", function(g)
  local reader = load(g)
  local s = state()
  reader.sample(s, 1000, { 1, 2 }, { 1, 2 })
  reader.sample(s, 2000, { 1, 2 }, { 1, 2 })
  reader.sample(s, 3000, { 1, 2 }, { 1, 2 })
  eq(g.searches[1].x, 0); eq(g.searches[2].x, 5000); eq(g.searches[3].x, 0)
end)

readerCase("reader: the share of a counted stop follows how often it is over capacity", function(g)
  g:addStation(10, { x = 0, y = 0, lines = { 100 }, overflow = 0, capacity = 100 })
  g:addLine(100, { modes = BUS, stops = 2, vehicles = { 901 }, usage = { [0] = { 0, 10 } } })
  local reader = load(g)
  local s = state()
  reader.sample(s, 0, { 1 }, { 1 })            -- found and classified, read at once
  eq(s.stops[10].share, 0)
  g.entities[10].usage.overflow = 5
  reader.sample(s, 600000, { 1 }, { 1 })       -- full one half-life later
  near(s.stops[10].share, 0.5, 1e-9)
end)

readerCase("reader: a stop with no passenger terminal capacity does not count and is not read", function(g)
  g:addStation(10, { x = 0, y = 0, lines = { 100 }, overflow = 0, capacity = 0 })
  g:addLine(100, { modes = BUS, stops = 2, vehicles = { 901 }, usage = { [0] = { 0, 10 } } })
  local reader = load(g)
  local s = state()
  reader.sample(s, 0, { 1 }, { 1 })
  eq(s.stops[10].working, false); eq(s.stops[10].sampledMs, nil)
end)

readerCase("reader: the road ratio is the lowest car-lane ratio, pedestrian lanes ignored", function(g)
  g:add(5, { TRANSPORT_NETWORK = { edges = {
    { transportModes = {}, speedLimit = 1.5, curveSpeedLimit = 160, curSpeed = 0 },                          -- footpath
    { transportModes = { [MODE.CAR] = true }, speedLimit = 13.89, curveSpeedLimit = 160, curSpeed = 9.2 },
    { transportModes = { [MODE.CAR] = true }, speedLimit = 13.89, curveSpeedLimit = 20, curSpeed = 2 },       -- bend: 2 / 13.89
  } } })
  g:add(6, { TRANSPORT_NETWORK = { edges = { { transportModes = {}, speedLimit = 1.5, curveSpeedLimit = 160, curSpeed = 0 } } } })
  local reader = load(g)
  near(reader.roadRatio(5), 2 / 13.89, 1e-9)
  eq(reader.roadRatio(6), nil)
  local _, speed = reader.roadRatio(5)
  eq(speed, 2, "and the lowest speed itself, for industry's fast roads")
end)

readerCase("reader: a cargo line's stop carries that cargo type, and its capacity is no room for passengers", function(g)
  g:addStation(10, { x = 0, y = 0, lines = { 100 }, overflow = 0, capacity = 100 })
  g:addLine(100, { modes = BUS, stops = 2, vehicles = { 901 }, usage = { [1] = { 0, 20 }, [4] = { 5, 20 } } })
  local s = state()
  load(g).sample(s, 0, { 1 }, { 1 })
  eq(s.stops[10].working, false)
  local carried = {}
  for id = 0, 5 do if s.stops[10].carries[id] then carried[#carried + 1] = id end end
  eq(table.concat(carried, ","), "1,4")
end)
