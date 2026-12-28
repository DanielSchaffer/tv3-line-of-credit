-- Specs for where a town builds: site_score.tl (the odds), stop_usage.tl (share of time full), the saved stop records
-- (growth_state.tl) and transport_reader.tl against a fake game API.
local test, eq, ok = T.test, T.eq, T.ok
local score = ug_require "/town_rci/site_score.tl"
local usage = ug_require "/town_rci/stop_usage.tl"
local gstate = ug_require "/town_rci/growth_state.tl"
local config = ug_require "/town_rci/growth_config.tl"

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
  ok(score.roadBonus(1, 3, cap) < config.STOP_BONUS, "roads stay below stops")
  local c = score.closeness(300, 300)
  eq(score.odds(c, 0, 1, config.STOP_BONUS, score.roadBonus(1, 0, cap), config.OVERCROWD_DIVISOR), c, "Off: a free road adds nothing")
  ok(score.odds(c, 0, 0, config.STOP_BONUS, score.roadBonus(1, 3, cap), config.OVERCROWD_DIVISOR) > 0, "no site is ruled out")
end)

test("score: stops and free roads only raise the odds, and the stop bonus is the bigger", function()
  local c = score.closeness(300, 300)
  local base = score.odds(c, 0, 0, config.STOP_BONUS, config.ROAD_BONUS, config.OVERCROWD_DIVISOR)
  eq(base, c, "no stop and a jammed road: closeness alone")
  local withStop = score.odds(c, 1, 0, config.STOP_BONUS, config.ROAD_BONUS, config.OVERCROWD_DIVISOR)
  local withRoad = score.odds(c, 0, 1, config.STOP_BONUS, config.ROAD_BONUS, config.OVERCROWD_DIVISOR)
  ok(withStop > withRoad and withRoad > base)
  ok(config.ROAD_BONUS < config.STOP_BONUS)
  ok(score.odds(score.closeness(5000, 300), 0, 0, config.STOP_BONUS, config.ROAD_BONUS, config.OVERCROWD_DIVISOR) > 0, "a far, bare site keeps a chance")
end)

test("score: an overcrowded best stop divides all the odds, roads included, down to 1/1.5; a good stop beside a bad one is not penalised", function()
  local c = score.closeness(100, 300)
  local function odds(stop, road) return score.odds(c, stop, road, config.STOP_BONUS, config.ROAD_BONUS, config.OVERCROWD_DIVISOR) end
  near(odds(1, 0), c * 3)
  near(odds(0, 1), c * 2, 1e-9, "neutral: roads add as before")
  near(odds(-1, 0), c / 1.5)
  near(odds(-1, 1), c * 2 / 1.5, 1e-9, "the road bonus is divided too")
  near(odds(-0.5, 0), c * (1 - 0.5 / 3), 1e-9, "evenly from neutral to the end")
  local stops = { { x = 0, y = 0, share = 1, room = 1, working = true }, { x = 50, y = 0, share = 0, room = 1, working = true } }
  near(odds(score.bestStop(0, 0, stops, 250, 0.3), 0), c * 3)
end)

test("score: a site next to a free stop beats an equally close one without, but the far one is still drawn", function()
  local near_ = score.odds(score.closeness(100, 300), 0, 0, config.STOP_BONUS, config.ROAD_BONUS, config.OVERCROWD_DIVISOR)
  local nearStop = score.odds(score.closeness(100, 300), 0.9, 0, config.STOP_BONUS, config.ROAD_BONUS, config.OVERCROWD_DIVISOR)
  local far = score.odds(score.closeness(900, 300), 0, 0, config.STOP_BONUS, config.ROAD_BONUS, config.OVERCROWD_DIVISOR)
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

test("usage: fullest lists the counted, read stops with the highest share first, at most the count", function()
  local stops = {
    [1] = { working = true, sampledMs = 1, share = 0.4 }, [2] = { working = true, sampledMs = 1, share = 0.9 },
    [3] = { working = false, sampledMs = 1, share = 1 }, [4] = { working = true, share = 0 },
    [5] = { working = true, sampledMs = 1, share = 0.4 },
  }
  local top = usage.fullest(stops, 3)
  eq(#top, 3); eq(top[1], 2); eq(top[2], 1); eq(top[3], 5)
  eq(#usage.fullest(stops, 10), 3, "not the one that is not counted or not yet read")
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

-- ---- transport_reader against a fake game ----------------------------------------------------------------------

local MODE = { BUS = 1, TRAM = 2, ELECTRIC_TRAM = 3, TRAIN = 4, ELECTRIC_TRAIN = 5, TRUCK = 6, CAR = 7 }
local PROBLEM = { NOTHING = 0, NO_PATH = 1, ZERO_OR_ONE_STATION = 2, INCOMPATIBLE_STATIONS = 3, DOUBLE_STATIONS = 4 }

-- `world.stops[id] = { x, y, lines = {line ids}, overflow, capacity }`, `world.lines[id] = { modes = {MODE.BUS = true}, stops = n,
-- vehicles = {userStopped...}, used, capacity, towns = {town ids} }`, `world.problems = {{line, problem}}`.
local function fake(world)
  local realRequire, realApi = _G.ug_require, _G.api
  _G.api = {
    type = {
      ComponentType = { LINE = "LINE", TRANSPORT_VEHICLE = "TV", STATION = "STATION", TRANSPORT_NETWORK = "NET" },
      Vec2f = { new = function(x, y) return { x = x, y = y } end },
      enum = { TransportMode = MODE, LineProblem = PROBLEM },
    },
    res = { cargoTypeRep = { getPassengerCargoTypeId = function() return 0 end } },  -- ids are 0-based; the usage table below is keyed from 1
    engine = {
      entityExists = function(id) return world.stops[id] ~= nil or world.lines[id] ~= nil end,
      getComponent = function(e, kind)
        if kind == "STATION" then return world.stops[e] and not world.stops[e].noStation and {} or nil end
        if kind == "LINE" then
          local l = world.lines[e]
          return { stops = (function() local t = {}; for i = 1, l.stops do t[i] = i end; return t end)(), vehicleInfo = { transportModes = l.modes } }
        end
        if kind == "TV" then return { userStopped = world.vehicles[e].userStopped } end
        if kind == "NET" then return world.network[e] end
      end,
      util = {
        octree = { findEntitiesInCircle = function(_, _, _) world.searches = world.searches + 1; return world.found end },
        station = { calculateStationUsage = function(id)
          local st = world.stops[id]
          return { overflow = st.overflow, terminalCapacity = st.capacity }
        end },
        line = {
          getLineProblems = function() return world.problems end,
          getLineCapacityUsages = function(line) return { [1] = { used = world.lines[line].used, capacity = world.lines[line].capacity } } end,
        },
        town = { isLineStoppingInTown = function(line, town)
          for _, t in ipairs(world.lines[line].towns or {}) do if t == town then return true end end
          return false
        end },
      },
      system = {
        lineSystem = { getLineStopsForStation = function(id)
          local out = {}
          for _, l in ipairs(world.stops[id].lines) do out[#out + 1] = { l, 1 } end
          return out
        end },
        transportVehicleSystem = { getLineVehicles = function(line) return world.lines[line].vehicles end },
      },
    },
  }
  _G.ug_require = function(path)
    if path == "::/scripts/entity_util.tl" then return { getPosition = function(e)
      local s = world.stops[e]; if s then return { x = s.x, y = s.y } end
      return world.centres[e]
    end } end
    return realRequire(path)
  end
  LOADER.loaded["town_rci/transport_reader.tl"] = nil
  local reader = realRequire("danielschaffer_town_rci::/town_rci/transport_reader.tl")
  _G.ug_require = realRequire
  return reader, function() _G.api = realApi end
end

local function newWorld()
  return { stops = {}, lines = {}, vehicles = { [901] = { userStopped = false }, [902] = { userStopped = true } }, problems = {}, found = {},
    centres = { [1] = { x = 0, y = 0 }, [2] = { x = 5000, y = 0 } }, network = {}, searches = 0 }
end

local function state() return gstate.fresh(1) end

local BUS = { [MODE.BUS] = true }
local TRAIN = { [MODE.TRAIN] = true, [MODE.ELECTRIC_TRAIN] = true }

test("reader: finds stops near a controlled town, counts those with a working local line and reads whether they are full", function()
  local w = newWorld()
  w.stops[10] = { x = 10, y = 0, lines = { 100 }, overflow = 3, capacity = 100 }
  w.stops[11] = { x = 20, y = 0, lines = {}, overflow = 0, capacity = 100 }
  w.lines[100] = { modes = BUS, stops = 3, vehicles = { 901 }, used = 30, capacity = 120 }
  w.found = { 10, 11 }
  local reader, restore = fake(w)
  local s = state()
  reader.sample(s, 5000, { 1 }, { 1, 2 })
  restore()
  ok(s.stops[10] and s.stops[11])
  eq(s.stops[10].working, true); near(s.stops[10].room, 0.75)
  eq(s.stops[11].working, false)
  eq(s.stops[10].share, 1, "over capacity counts as full")
  eq(s.stops[11].sampledMs, nil, "a stop with no line is not read")
end)

test("reader: trams count, trucks do not, a train counts only when one town is all it serves", function()
  local w = newWorld()
  w.stops[10] = { x = 0, y = 0, lines = { 100 }, overflow = 0, capacity = 100 }   -- light rail (tram mode)
  w.stops[11] = { x = 0, y = 0, lines = { 101 }, overflow = 0, capacity = 100 }   -- trucks
  w.stops[12] = { x = 0, y = 0, lines = { 102 }, overflow = 0, capacity = 100 }   -- train inside town 1
  w.stops[13] = { x = 0, y = 0, lines = { 103 }, overflow = 0, capacity = 100 }   -- train between towns 1 and 2
  w.stops[14] = { x = 0, y = 0, lines = { 104 }, overflow = 0, capacity = 100 }   -- freight train inside town 1
  w.lines[100] = { modes = { [MODE.ELECTRIC_TRAM] = true }, stops = 2, vehicles = { 901 }, used = 0, capacity = 40 }
  w.lines[101] = { modes = { [MODE.TRUCK] = true }, stops = 2, vehicles = { 901 }, used = 0, capacity = 0 }
  w.lines[102] = { modes = TRAIN, stops = 2, vehicles = { 901 }, used = 10, capacity = 100, towns = { 1 } }
  w.lines[103] = { modes = TRAIN, stops = 2, vehicles = { 901 }, used = 10, capacity = 100, towns = { 1, 2 } }
  w.lines[104] = { modes = TRAIN, stops = 2, vehicles = { 901 }, used = 0, capacity = 0, towns = { 1 } }
  w.found = { 10, 11, 12, 13, 14 }
  local reader, restore = fake(w)
  local s = state()
  config.LINES_PER_SAMPLE = 5
  reader.sample(s, 5000, { 1 }, { 1, 2 })
  restore()
  eq(s.stops[10].working, true, "tram and light rail")
  eq(s.stops[14].working, false, "a bus line with no passenger capacity")
  eq(s.stops[11].working, false, "trucks")
  eq(s.stops[12].working, true, "train inside one town")
  eq(s.stops[13].working, false, "train between towns")
end)

test("reader: a line with one stop, no vehicle, only stopped vehicles or a fatal problem does not count", function()
  local w = newWorld()
  for i = 1, 5 do w.stops[10 + i] = { x = 0, y = 0, lines = { 100 + i }, overflow = 0, capacity = 100 } end
  w.lines[101] = { modes = BUS, stops = 1, vehicles = { 901 }, used = 0, capacity = 10 }
  w.lines[102] = { modes = BUS, stops = 3, vehicles = {}, used = 0, capacity = 10 }
  w.lines[103] = { modes = BUS, stops = 3, vehicles = { 902 }, used = 0, capacity = 10 }
  w.lines[104] = { modes = BUS, stops = 3, vehicles = { 901 }, used = 0, capacity = 10 }
  w.lines[105] = { modes = BUS, stops = 3, vehicles = { 901 }, used = 0, capacity = 10 }
  w.problems = { { 104, PROBLEM.NO_PATH }, { 105, PROBLEM.DOUBLE_STATIONS } }
  w.found = { 11, 12, 13, 14, 15 }
  local reader, restore = fake(w)
  local s = state()
  config.LINES_PER_SAMPLE = 5
  reader.sample(s, 5000, { 1 }, { 1 })
  restore()
  for id = 11, 14 do eq(s.stops[id].working, false, "stop " .. id) end
  eq(s.stops[15].working, true, "a problem that does not stop the line is not fatal")
end)

test("reader: the best room among a stop's lines counts, and a stop that is gone is dropped", function()
  local w = newWorld()
  w.stops[10] = { x = 0, y = 0, lines = { 100, 101 }, overflow = 0, capacity = 100 }
  w.stops[11] = { x = 0, y = 0, lines = { 100 }, overflow = 0, capacity = 100 }
  w.lines[100] = { modes = BUS, stops = 2, vehicles = { 901 }, used = 100, capacity = 100 }
  w.lines[101] = { modes = BUS, stops = 2, vehicles = { 901 }, used = 20, capacity = 100 }
  w.found = { 10, 11 }
  local reader, restore = fake(w)
  local s = state()
  reader.sample(s, 5000, { 1 }, { 1 })
  near(s.stops[10].room, 0.8); near(s.stops[11].room, 0)
  w.stops[11] = nil   -- removed
  w.found = {}
  reader.sample(s, 20000, { 1 }, { 1 })
  restore()
  eq(s.stops[11], nil); ok(s.stops[10])
end)

test("reader: a stop that exists but has lost its station component is dropped and never asked for its usage", function()
  local w = newWorld()
  w.stops[10] = { x = 0, y = 0, lines = { 100 }, overflow = 0, capacity = 100 }
  w.stops[11] = { x = 0, y = 0, lines = { 100 }, overflow = 0, capacity = 100 }
  w.lines[100] = { modes = BUS, stops = 2, vehicles = { 901 }, used = 0, capacity = 10 }
  w.found = { 10, 11 }
  local reader, restore = fake(w)
  local s = state()
  reader.sample(s, 0, { 1 }, { 1 })
  w.stops[11].noStation = true
  w.found = {}   -- the search only finds stops that have the component
  local usageCalls = 0
  local real = _G.api.engine.util.station.calculateStationUsage
  _G.api.engine.util.station.calculateStationUsage = function(id)
    usageCalls = usageCalls + 1
    if w.stops[id].noStation then error("assertion: missing component") end
    return real(id)
  end
  reader.sample(s, 600000, { 1 }, { 1 })
  restore()
  eq(s.stops[11], nil); ok(s.stops[10])
  ok(usageCalls >= 1)
end)

test("reader: stops are searched around the controlled towns in turn", function()
  local w = newWorld()
  local seen = {}
  local reader, restore = fake(w)
  local realFind = _G.api.engine.util.octree.findEntitiesInCircle
  _G.api.engine.util.octree.findEntitiesInCircle = function(at) seen[#seen + 1] = at.x; return realFind(at) end
  local s = state()
  reader.sample(s, 1000, { 1, 2 }, { 1, 2 })
  reader.sample(s, 2000, { 1, 2 }, { 1, 2 })
  reader.sample(s, 3000, { 1, 2 }, { 1, 2 })
  restore()
  eq(seen[1], 0); eq(seen[2], 5000); eq(seen[3], 0)
end)

test("reader: the share of a counted stop follows how often it is over capacity", function()
  local w = newWorld()
  w.stops[10] = { x = 0, y = 0, lines = { 100 }, overflow = 0, capacity = 100 }
  w.lines[100] = { modes = BUS, stops = 2, vehicles = { 901 }, used = 0, capacity = 10 }
  w.found = { 10 }
  local reader, restore = fake(w)
  local s = state()
  reader.sample(s, 0, { 1 }, { 1 })            -- found and classified, read at once
  eq(s.stops[10].share, 0)
  w.stops[10].overflow = 5
  reader.sample(s, 600000, { 1 }, { 1 })       -- full one half-life later
  restore()
  near(s.stops[10].share, 0.5, 1e-9)
end)

test("reader: a stop with no passenger terminal capacity does not count and is not read", function()
  local w = newWorld()
  w.stops[10] = { x = 0, y = 0, lines = { 100 }, overflow = 0, capacity = 0 }
  w.lines[100] = { modes = BUS, stops = 2, vehicles = { 901 }, used = 0, capacity = 10 }
  w.found = { 10 }
  local reader, restore = fake(w)
  local s = state()
  reader.sample(s, 0, { 1 }, { 1 })
  restore()
  eq(s.stops[10].working, false); eq(s.stops[10].sampledMs, nil)
end)

test("reader: the road ratio is the lowest car-lane ratio, pedestrian lanes ignored", function()
  local w = newWorld()
  w.network[5] = { edges = {
    { transportModes = {}, speedLimit = 1.5, curveSpeedLimit = 160, curSpeed = 0 },                          -- footpath
    { transportModes = { [MODE.CAR] = true }, speedLimit = 13.89, curveSpeedLimit = 160, curSpeed = 9.2 },
    { transportModes = { [MODE.CAR] = true }, speedLimit = 13.89, curveSpeedLimit = 20, curSpeed = 2 },       -- bend: 2 / 13.89
  } }
  w.network[6] = { edges = { { transportModes = {}, speedLimit = 1.5, curveSpeedLimit = 160, curSpeed = 0 } } }
  local reader, restore = fake(w)
  near(reader.roadRatio(5), 2 / 13.89, 1e-9)
  eq(reader.roadRatio(6), nil)
  restore()
end)
