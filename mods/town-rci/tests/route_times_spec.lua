-- How much work the route times test is, against a fake world as large as the one the second run logged, on a fake clock
-- charged with the costs measured in game. The game gives the working copy of the script one update about every 2.2 s of
-- game time, so the run's length is the number of updates it needs.
local test, eq, ok = T.test, T.eq, T.ok
local graph = ug_require "/town_rci/route_graph.tl"

local NODES, SEGMENTS, LANES = 12500, 25083, 68273   -- nodes + segments = 37583 entities
local POINTS = 50000                                 -- lane ends (assumed: the log does not give their number)
local UPDATE_MS = 2200
local LANE_S, NODE_S, CALL_S = 36e-6, 6e-6, 0.185    -- per lane read, per node searched, the slowest game call

local function fakeApi(world)
  local types = {}
  for _, name in ipairs({ "GAME_TIME", "TOWN", "TRANSPORT_NETWORK", "BASE_EDGE", "BASE_EDGE_STREET", "BASE_NODE",
    "BASE_NODE_TRAFFIC_LIGHT", "TOWN_BUILDING", "PERSON_CAPACITY", "LINE", "STATION_GROUP", "STATION", "MOVE_PATH",
    "TRANSPORT_VEHICLE" }) do
    types[name] = name
  end
  local nodeSegments, buildings, segments = {}, {}, {}
  for n = 1, NODES do nodeSegments[n] = {} end
  for i = 1, SEGMENTS do
    local a, b = (i - 1) % NODES + 1, i % NODES + 1
    segments[100000 + i] = { a, b }
    table.insert(nodeSegments[a], 100000 + i)
    table.insert(nodeSegments[b], 100000 + i)
  end
  local towns = {}
  for t = 1, 16 do
    towns[t] = { x = (t % 4) * 4000, y = math.floor((t - 1) / 4) * 4000 }
    buildings[t] = {}
    local count = ({ 4051, 3867, 3383 })[t] or 100
    for i = 1, count do buildings[t][i] = 200000 + t * 10000 + i end
  end
  -- lanes: a ring through every lane end, then short cuts
  math.randomseed(1)
  local lanes = 0
  local function lane()
    lanes = lanes + 1
    local from = lanes <= POINTS and lanes or math.random(POINTS)
    local to = lanes <= POINTS and lanes % POINTS + 1 or math.random(POINTS)
    return { transportModes = { TRUCK = true }, conns = { { entity = from, index = 0 }, { entity = to, index = 0 } },
      geometry = { length = 80 }, speedLimit = 13.9, curveSpeedLimit = 160, forwardOnly = true }
  end
  local nets = {}
  for i = 1, SEGMENTS do nets[100000 + i] = { edges = { lane(), lane() }, nodes = { 1, 2 } } end
  for n = 1, NODES do
    nets[n] = { edges = { lane() } }
    if n <= LANES - 2 * SEGMENTS - NODES then nets[n].edges[2] = lane() end
  end
  assert(lanes == LANES)

  local get = {
    GAME_TIME = function() return { gameTime = world.now } end,
    TRANSPORT_NETWORK = function(e)
      world.cpu = world.cpu + #nets[e].edges * LANE_S
      return nets[e]
    end,
    BASE_EDGE = function(e)
      local s = segments[e]
      -- one segment in ten is a tunnel and one a bridge
      return s and { node0 = s[1], node1 = s[2], position0 = { x = e % 500, y = 0, z = 0 },
        position1 = { x = e % 500, y = 10, z = 0 }, type = ({ "TUNNEL", "BRIDGE" })[e % 10] or "NORMAL",
        roadTemplate = "street" }
    end,
    BASE_EDGE_STREET = function() return {} end,
    BASE_NODE = function(e) return e <= NODES and {} or nil end,
    TOWN_BUILDING = function(e) return { personCapacity = e } end,
    PERSON_CAPACITY = function() return { type = 2 } end,
    LINE = function()
      return { stops = { { stationGroup = 1, station = 0, terminal = 0 }, { stationGroup = 1, station = 0, terminal = 0 } },
        vehicleInfo = { transportModes = { TRUCK = true } } }
    end,
    STATION_GROUP = function() return { stations = { 1 } } end,
    STATION = function() return { terminals = { { vehicleNodeId = { entity = 1, index = 0 } } } } end,
    MOVE_PATH = function()
      local edges = {}
      for i = 1, 200 do edges[i] = { edgeId = { entity = 100000 + i, index = 0 } } end
      return { dyn = { speed = 10, pathPos = { edgeIndex = 1 } }, path = { edges = edges, endOffset = 0 } }
    end,
    TRANSPORT_VEHICLE = function() return { stopIndex = 1, transportVehicleConfig = { vehicles = { { part = { modelId = 1 } } } } } end,
  }
  local nearby = 0
  return {
    type = {
      ComponentType = types,
      enum = { TransportMode = { TRUCK = "TRUCK" }, BaseEdgeType = { NORMAL = "NORMAL", BRIDGE = "BRIDGE", TUNNEL = "TUNNEL" } },
      NodeId = { new = function(e, i) return { entity = e, index = i } end },
      Vec2f = { new = function(x, y) return { x = x, y = y } end },
    },
    res = { modelRep = { get = function() return { metadata = { landVehicle = { topSpeed = 33 } } } end } },
    engine = {
      getComponent = function(e, kind) return get[kind] and get[kind](e) end,
      forEachEntityWithComponent = function(fn) for t = 1, 16 do fn(t) end end,
      util = {
        getWorld = function() return 0 end,
        getEntityName = function(e) return "E" .. e end,
        octree = {
          findTransportNetworkNodesInCircle = function()
            local out = {}
            for i = 1, 400 do out[i] = { entity = i, index = 0 } end
            return out
          end,
          findEntitiesInCircle = function()
            nearby = nearby % (SEGMENTS - 3) + 1
            return { 100000 + nearby, 100001 + nearby }
          end,
        },
        pathfinding = {
          findPathNodeToNode = function()
            world.cpu = world.cpu + CALL_S
            local path = {}
            for i = 1, 200 do path[i] = { { entity = 100000 + i, index = 0 }, true } end
            return path
          end,
        },
      },
      system = {
        streetSystem = {
          getNode2StreetEdgeMap = function() return nodeSegments end,
          getNodeStreetSegments = function(n) return nodeSegments[n] end,
        },
        -- and one has no parcels
        parcelSystem = { getParcelData = function(e)
          return { leftEntities = e % 10 == 3 and {} or { 1, 2 }, rightParcels = {} }
        end },
        townBuildingSystem = { getTown2BuildingMap = function() return buildings end },
        lineSystem = { getLines = function() return { 1, 2, 3, 4, 5 } end },
        transportVehicleSystem = { getLineVehicles = function() return { 1 } end },
      },
    },
  }, towns
end

test("route times: on a graph as large as the logged one the run is short, without long stalls, best results first", function()
  local world = { now = 0, cpu = 0 }
  local lines, state = {}, nil
  local realApi, realRequire, realPrint, realClock, realAdvance = _G.api, _G.ug_require, _G.print, os.clock, graph.advance
  local api, towns = fakeApi(world)
  _G.api = api
  _G.ug_require = function(path)
    if path == "::/scripts/entity_util.tl" then
      return { getPosition = function(e) return towns[e] or { x = 0, y = 0 } end }
    end
    return realRequire(path)
  end
  _G.print = function(m) lines[#lines + 1] = { text = m, update = world.updates } end
  os.clock = function() return world.cpu end
  graph.advance = function(search, count)
    world.cpu = world.cpu + count * NODE_S
    return realAdvance(search, count)
  end

  local longest, done = 0, false
  local passed, err = pcall(function()
    LOADER.loaded["town_rci/route_times.script.tl"] = nil
    local script = realRequire("danielschaffer_town_rci::/town_rci/route_times.script.tl")
    local handle = { get = function() return state end, set = function(_, s) state = s end }
    world.updates = 0
    while not done and world.updates < 1000 do
      world.updates = world.updates + 1
      world.now = world.now + UPDATE_MS
      local before = world.cpu
      script.update({}, handle, 200)
      longest = math.max(longest, world.cpu - before)
      done = state.troute.done
    end
  end)
  _G.api, _G.ug_require, _G.print, os.clock, graph.advance = realApi, realRequire, realPrint, realClock, realAdvance
  ok(passed, tostring(err))

  local first = {}
  local last
  for _, line in ipairs(lines) do
    ok(not line.text:find("ERROR", 1, true), line.text)
    local kind = line.text:match("^TROUTE (%a+)")
    first[kind] = first[kind] or line.update
    last = line.text
  end
  ok(done and last:find("DONE analysed=true", 1, true), last)
  -- "about 200 ms": a truck line's update holds the game's call and reading both routes
  ok(longest < 0.22, "longest update " .. longest .. " s")
  -- game time at normal speed, which is real time when the game keeps up
  ok(first.spread * UPDATE_MS < 75000, "first spread at update " .. first.spread)
  ok(first.check * UPDATE_MS < 120000, "first check at update " .. first.check)
  ok(first.spread < first.check and first.check < first.movepath)
  ok(world.updates * UPDATE_MS < 240000, "updates " .. world.updates)
  local graphLine
  for _, line in ipairs(lines) do graphLine = graphLine or line.text:match("graph streetsAndNodes=.*") end
  eq(graphLine, "graph streetsAndNodes=37583 truckLanes=68273")
  -- tunnels, bridges and segments without parcels are logged but are no candidates
  local sites = 0
  for _, line in ipairs(lines) do
    local beside, used, noTruck, tunnel, bridge, noParcels = line.text:match(
      "sites %w+: segments=%d+ besideIndustry=(%d+) candidates=(%d+) leftOut: noTruckLane=(%d+) tunnel=(%d+) bridge=(%d+) noParcels=(%d+)")
    if beside then
      sites = sites + 1
      ok(tonumber(used) > 0 and tonumber(tunnel) > 0 and tonumber(bridge) > 0 and tonumber(noParcels) > 0, line.text)
      eq(used + noTruck + tunnel + bridge + noParcels, tonumber(beside))
    end
    ok(not line.text:find("seg .* type=tunnel .* use=candidate"), line.text)
  end
  eq(sites, 3)
  if os.getenv("TROUTE_SHOW") then
    for _, line in ipairs(lines) do
      if not line.text:find("TROUTE cand", 1, true) and not line.text:find("TROUTE seg", 1, true) then realPrint(line.update, line.text) end
    end
    realPrint("updates", world.updates, "longest", longest, "first", first.spread, first.check, first.movepath)
  end
end)
