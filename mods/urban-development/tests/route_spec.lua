-- Specs for the industry truck routes: the search (route_graph.tl), the choice of destinations, the odds, and a
-- whole search round of route_reader.tl against a fake engine.
local test, eq, ok = T.test, T.eq, T.ok
local graph = ug_require "/urban_development/route_graph.tl"
local destinations = ug_require "/urban_development/destinations.tl"
local score = ug_require "/urban_development/site_score.tl"
local needs = ug_require "/urban_development/site_needs.tl"
local config = ug_require "/urban_development/growth_config.tl"

local function near(a, b, msg) ok(math.abs(a - b) < 1e-6, (msg or "") .. " expected " .. b .. ", got " .. a) end
local function arc(to, len, speed) return { to = to, len = len, speed = speed } end

-- a -> c direct (100 m at 10 m/s), or a -> b -> c by a faster road (160 m at 40 m/s)
local arcs = { a = { arc("c", 100, 10), arc("b", 80, 40) }, b = { arc("c", 80, 40) } }

local function run(search)
  while not graph.advance(search, 1) do end
  return search
end

test("routes: the quickest way takes the longer fast road, unless the truck is slow", function()
  near(run(graph.start(arcs, { "a" }, 40)).time.c, 4)
  near(run(graph.start(arcs, { "a" }, 5)).time.c, 20)
end)

test("routes: a segment is reached at a lane's near end and left from its far end", function()
  local street = { s2 = { arc("d", 50, 10) }, d = { arc("s1", 30, 10) }, s1 = { arc("s2", 100, 10) } }
  local back = {}
  for from, list in pairs(street) do
    for _, a in ipairs(list) do graph.add({}, back, from, a) end
  end
  local segment = { { from = "s1", to = "s2", len = 100, speed = 10 } }
  near(graph.trip(run(graph.start(back, { "d" }, 10)), segment, true), 10)
  near(graph.trip(run(graph.start(street, { "d" }, 10)), segment, false), 8)
  eq(graph.trip(run(graph.start(street, { "d" }, 10)), { { from = "x", to = "y", len = 1, speed = 1 } }, false), nil)
end)

test("routes: destinations are all towns with unmet demand, the most first", function()
  local unmet = destinations.unmet({ { { demand = 10, supply = 4 } }, {}, { { demand = 3, supply = 5 }, { demand = 2, supply = 0 } } })
  eq(unmet[1], 6); eq(unmet[2], 0); eq(unmet[3], 2)
  local chosen = destinations.choose({ { id = 1, weight = 5 }, { id = 2, weight = 0 }, { id = 3, weight = 9 }, { id = 4, weight = 1 } })
  eq(#chosen, 3); eq(chosen[1].id, 3); eq(chosen[2].id, 1); eq(chosen[3].id, 4)
end)

test("routes: odds go by rank of trip time, 2 for the quickest, 1 for the median, 0.5 for the slowest", function()
  near(score.median({ 3, 1, 2 }), 2); near(score.median({ 4, 1, 2, 3 }), 2.5); eq(score.median({}), 0)
  local odds, median = score.tripOdds({ [1] = 900, [2] = 300, [3] = 400, [4] = 350, [5] = 500 })
  near(median, 400)
  near(odds[2], 2); near(odds[4], 2 ^ 0.5); near(odds[3], 1); near(odds[5], 2 ^ -0.5); near(odds[1], 0.5)
  local tied = score.tripOdds({ [1] = 100, [2] = 100, [3] = 200 })
  near(tied[1], 2 ^ 0.5); near(tied[2], tied[1]); near(tied[3], 0.5)
  near(score.tripOdds({ [7] = 100 })[7], 1)
  eq(next((score.tripOdds({}))), nil)
end)

test("routes: only industry takes the route factor, and with trip times its roads count free flow only", function()
  local params = { roadBonus = 1, shopsFull = 40, homesFull = 40, noiseSensitivity = 1, noiseCap = 3, routes = true }
  local v = { closeness = 1, stop = 0, road = 1, fastRoad = 0.5, trip = 1.3 }
  for _, sub in ipairs(config.SUB_TYPES) do
    local f = needs.factors(sub, v, params)
    near(f.trip, sub.type == 3 and 1.3 or 1, sub.name)
    near(f.road, 2, sub.name)
  end
end)

-- A road of five lane nodes from town 1's industry (segment 10) to town 2, with a second segment (11) further from it.
local function world()
  local w = { log = {}, on = true, clock = 0, tick = 0, removed = {}, demanding = {} }   -- tick: microseconds per clock reading
  local TRUCK, NORMAL, ROAD = 7, 1, 2
  local function lane(from, to) return { conns = { { entity = from, index = 0 }, { entity = to, index = 0 } },
    geometry = { length = 500 }, speedLimit = 10, curveSpeedLimit = 0, forwardOnly = false, transportModes = { [TRUCK] = true } } end
  local lanes = { [10] = { lane(100, 101) }, [11] = { lane(101, 102) }, [12] = { lane(102, 103) } }
  _G.api = {
    type = { Clock = { new = function() return { getTime = function() w.clock = w.clock + w.tick; return w.clock end } end },
      ComponentType = { GAME_TIME = "TIME", TOWN = "TOWN", BASE_EDGE = "EDGE", BASE_EDGE_STREET = "STREET", TRANSPORT_NETWORK = "NET" },
      Vec2f = { new = function(x, y) return { x = x, y = y } end },
      enum = { TransportMode = { TRUCK = TRUCK }, Carrier = { ROAD = ROAD }, BaseEdgeType = { NORMAL = NORMAL } } },
    res = { modelRep = {
      forEachModelWithMetadata = function(_, fn) fn("slow"); fn("fast"); fn("future") end,
      find = function(name) return name end,
      get = function(name)
        local models = { slow = { 10, 0 }, fast = { 25, 0 }, future = { 90, 3000 } }
        return { metadata = { transportVehicle = { carrier = ROAD, transportModes = { TRUCK } },
          landVehicle = { topSpeed = models[name][1] }, availability = { yearFrom = models[name][2], yearTo = 0 } } }
      end,
    } },
    engine = {
      entityExists = function(e) return not w.removed[e] end,
      util = {
        getWorld = function() return 0 end,
        getYear = function() return 2000 end,
        getEntityName = function(e) return "town" .. e end,
        octree = {
          findEntitiesInCircle = function() return { 10, 11 } end,
          findTransportNetworkNodesInCircle = function(at) return { { entity = at.x == 0 and 100 or 103, index = 0 } } end,
        },
      },
      forEachEntityWithComponent = function(fn) fn(1); fn(2) end,
      getComponent = function(e, kind)
        if kind == "TIME" then return { gameTime = 90000 } end
        if kind == "NET" then return lanes[e] and { edges = lanes[e] } end
        if kind == "EDGE" then return { type = NORMAL, position0 = { x = (e - 10) * 500, y = 0 }, position1 = { x = (e - 9) * 500, y = 0 } } end
        if kind == "STREET" then return {} end
      end,
      system = {
        townBuildingSystem = { getTown2BuildingMap = function() return { [1] = { 50 } } end },
        streetSystem = { getNode2StreetEdgeMap = function() return { [100] = { 10 }, [101] = { 10, 11 }, [102] = { 11, 12 }, [103] = { 12 } } end },
      },
    },
  }
  local realRequire, realPrint = _G.ug_require, _G.print
  _G.print = function(m) w.log[#w.log + 1] = tostring(m) end
  _G.ug_require = function(path)
    if path == "::/scripts/entity_util.tl" then return { getPosition = function(e) return { x = (e - 1) * 3000, y = 0 } end } end
    if path == "::/game_mechanics/towns/town_util.tl" then
      return { getCargoSupplyDemands = function(e) return { commercial = (e == 2 or w.demanding[e]) and { { demand = 8, supply = 0 } } or {} } end }
    end
    return realRequire(path)
  end
  LOADER.loaded["urban_development/route_reader.tl"] = nil
  LOADER.loaded["urban_development/timing.tl"] = nil   -- it keeps the clock it made
  local reader = realRequire "trexarming_urban_development::/urban_development/route_reader.tl"
  _G.ug_require = realRequire
  w.saved = { version = 1, towns = { [1] = { confirmedOff = true } } }
  local state = { get = function() return w.saved end, set = function(_, s) w.saved = s end }
  local hooks = { isOn = function() return w.on end, siteOf = function() return { x = 0, y = 0, type = 3 } end }
  function w.step(now) reader.update(state, now, hooks) end
  function w.restore() _G.print = realPrint; _G.api = nil end
  function w.text() return table.concat(w.log, "\n") end
  return w
end

local function runRound(w)
  for now = 0, 200000, 2000 do
    w.step(now)
    if w.saved.trips and w.saved.trips.doneMs then return now end
  end
end

test("routes: a round starts after a minute, times the industry segments and saves the times", function()
  local w = world()
  w.step(0); w.step(59000)
  eq(w.saved.trips, nil)
  local done = runRound(w)
  w.restore()
  ok(done, "the round did not finish: " .. w.text())
  local times = w.saved.trips.times[1]
  eq(w.saved.trips.owner, nil)
  ok(w.text():find("truck fast 90 km/h", 1, true), w.text())
  ok(w.text():find("town2 0/8/0", 1, true), w.text())
  -- segment 10: there 25 + 50 + 50 s, back the same; segment 11 is one lane (50 s) nearer each way
  near(times[10], config.ROUTE_TIME_FACTOR * 250)
  near(times[11], config.ROUTE_TIME_FACTOR * 150)
  ok(w.text():find("town1: 2 sites timed, trip time p10 214 median 286 p90 358 s", 1, true), w.text())
  ok(not w.text():find("failed", 1, true), w.text())
end)

test("routes: a far site with a slow trip ranks behind a near quick one", function()
  local w = world()
  -- segment 10 is now 3000 m further from town 2 in a straight line, and still the slower to drive from
  local getComponent = _G.api.engine.getComponent
  _G.api.engine.getComponent = function(e, kind)
    if kind == "EDGE" and e == 10 then return { type = 1, position0 = { x = -3000, y = 0 }, position1 = { x = -2500, y = 0 } } end
    return getComponent(e, kind)
  end
  runRound(w)
  w.restore()
  local odds = score.tripOdds(w.saved.trips.times[1])
  near(odds[10], 0.5, w.text()); near(odds[11], 2, w.text())
end)

test("routes: a site without a route to a destination counts the town's slowest time to it", function()
  local w = world()
  local forEach = _G.api.engine.forEachEntityWithComponent
  _G.api.engine.forEachEntityWithComponent = function(fn) forEach(fn); fn(3) end
  -- town 3 wants as much as town 2; segment 11 is cut off from both, segment 12 joins 10's end to town 2
  local nodes = _G.api.engine.util.octree.findTransportNetworkNodesInCircle
  _G.api.engine.util.octree.findTransportNetworkNodesInCircle = function(at)
    if at.x == 6000 then return { { entity = 101, index = 0 } } end
    return nodes(at)
  end
  local getComponent = _G.api.engine.getComponent
  _G.api.engine.getComponent = function(e, kind)
    local found = getComponent(e, kind)
    if kind == "NET" and e == 11 then found.edges[1].conns = { { entity = 200, index = 0 }, { entity = 201, index = 0 } } end
    if kind == "NET" and e == 12 then found.edges[1].conns[1] = { entity = 101, index = 0 } end
    return found
  end
  w.demanding[3] = true
  runRound(w)
  w.restore()
  local times = w.saved.trips.times[1]
  -- segment 10: round trips of 150 s to town 2 and 50 s to town 3
  near(times[10], config.ROUTE_TIME_FACTOR * 100)
  near(times[11], config.ROUTE_TIME_FACTOR * 100)
end)

test("routes: a street or building removed during a round is skipped", function()
  local w = world()
  w.removed[11], w.removed[50] = true, true
  local getComponent = _G.api.engine.getComponent
  _G.api.engine.getComponent = function(e, kind)
    assert(not w.removed[e], "read a removed entity")
    return getComponent(e, kind)
  end
  local done = runRound(w)
  w.restore()
  ok(done, w.text())
  ok(not w.text():find("failed", 1, true), w.text())
end)

test("routes: another copy's round is left alone until it falls silent, and the next waits for the refresh time", function()
  local w = world()
  w.saved.trips = { owner = "other", beatMs = 100000 }
  w.step(0); w.step(100000); w.step(110000)
  eq(w.saved.trips.owner, "other")
  w.step(100000 + config.ROUTE_TAKEOVER_MS)
  ok(w.saved.trips.owner ~= "other", "taken over")
  ok(w.text():find("taking over a round silent for 120 s of game time", 1, true), w.text())
  w.saved.trips = { doneMs = 200000, beatMs = 200000 }
  w.restore()
  w = world()
  w.saved.trips = { doneMs = 100000, beatMs = 100000 }
  w.step(0); w.step(100000 + config.ROUTE_REFRESH_MS - 1)
  eq(w.saved.trips.owner, nil)
  w.step(100000 + config.ROUTE_REFRESH_MS + config.ROUTE_BEAT_MS)
  w.restore()
  ok(w.saved.trips.owner ~= nil or w.saved.trips.doneMs > 100000, "a new round")
end)

test("routes: a long round reports its progress, and slow slices are logged with their stage", function()
  local w = world()
  w.tick = 40000
  local budget = config.ROUTE_BUDGET_MS
  config.ROUTE_BUDGET_MS = 0   -- one step per update
  for now = 0, 600000, 20000 do w.step(now) end
  config.ROUTE_BUDGET_MS = budget
  w.restore()
  ok(w.text():find("progress: 0 of 2 searches done", 1, true), w.text())
  ok(w.text():find("TGROW SLOW route%-slice setup %d+ ms at game 90 s"), w.text())
  ok(w.text():find("TGROW SLOW route-slice search town2", 1, true), w.text())
end)

test("routes: a failing search is logged once and drops the times", function()
  local w = world()
  w.saved.trips = { doneMs = 0, beatMs = 0, times = { [1] = { [10] = 1 } } }
  _G.api.res.modelRep.forEachModelWithMetadata = function() error("no models", 0) end
  w.step(0)
  w.step(config.ROUTE_REFRESH_MS + 60000); w.step(config.ROUTE_REFRESH_MS + 70000)
  w.restore()
  eq(w.saved.trips.times, nil)
  local _, count = w.text():gsub("searching truck routes failed", "")
  eq(count, 1, w.text())
end)
