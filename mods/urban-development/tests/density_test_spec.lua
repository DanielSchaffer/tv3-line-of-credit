-- The density test (throwaway build), run against a small fake town in which a request with upgrades raises the nearest
-- building and one without adds a level 1 building 100 m away.
local test, eq, ok = T.test, T.eq, T.ok
local SCRIPT = "urban_development/density_test.script.tl"

local function run()
  local now, saved, log, sent = 0, nil, {}, {}
  local b, nextId = {}, 1000
  local function add(x, y, level) nextId = nextId + 1; b[nextId] = { x = x, y = y, level = level, capacity = level * 4 } end
  for _, cx in ipairs({ -1000, 1000 }) do
    for i = 0, 9 do for j = 0, 9 do add(cx + i * 25, j * 25, 1) end end   -- a full homes district in each half
  end
  local town = { developmentActive = false, initialLandUseCapacities = { 0, 0, 0 }, sizeFactors = { 2, 2, 2 } }
  local function built() local n = 0; for _, x in pairs(b) do n = n + x.capacity end; return n end
  _G.api = {
    type = { ComponentType = { TOWN = "T", GAME_TIME = "G", TOWN_BUILDING = "B", PERSON_CAPACITY = "P" }, Vec2f = { new = function(x, y) return { x = x, y = y } end } },
    util = { getDefaultDayDuration = function() return 4000 end },
    engine = {
      util = { getWorld = function() return 0 end, getEntityName = function() return "Testville" end, town = {
        computeActualTownBuildingCapacityPerType = function() return { { built() }, { 0 }, { 0 } } end,
        computeWeightedTargetTownBuildingCapacityPerType = function() local i = town.initialLandUseCapacities; return { { i[1] * 2 }, { i[2] * 2 }, { i[3] * 2 } } end,
      } },
      getComponent = function(e, kind)
        if kind == "G" then return { gameTime = now } end
        if kind == "T" then return town end
        if kind == "B" then return { level = b[e].level, personCapacity = e } end
        return { type = 0, capacity = b[e].capacity }
      end,
      forEachEntityWithComponent = function(fn) fn(7) end,
      system = { townBuildingSystem = { getTown2BuildingMap = function() local l = {}; for id in pairs(b) do l[#l + 1] = id end; return { [7] = l } end } },
    },
    cmd = {
      makeTownSetInitialLandUseCapacitiesCmd = function(_, v) return function() town.initialLandUseCapacities = v end end,
      makeTownDevelopAtCmd = function(at, streets, upgrades) return function()
        eq(streets, false)
        sent[#sent + 1] = { x = at.x, upgrades = upgrades }
        town.initialLandUseCapacities = { built(), 0, 0 }
        if not upgrades then add(at.x, at.y - 100, 1); return end
        local best, id = math.huge, nil
        for k, x in pairs(b) do
          local d = (x.x - at.x) ^ 2 + (x.y - at.y) ^ 2
          if d < best then best, id = d, k end
        end
        b[id].level, b[id].capacity = b[id].level + 1, b[id].capacity + 4
      end end,
      sendCommand = function(c) c() end,
    },
  }
  local realRequire, realPrint = _G.ug_require, _G.print
  _G.print = function(m) log[#log + 1] = m end
  _G.ug_require = function(path)
    if path == "::/scripts/entity_util.tl" then return { getPosition = function(e) return b[e] end } end
    return realRequire(path)
  end
  LOADER.loaded[SCRIPT] = nil
  local script = realRequire("trexarming_urban_development::/" .. SCRIPT)
  local state = { get = function() return saved end, set = function(_, s) saved = s end }
  local good, err = pcall(function()
    for _ = 1, 4000 do now = now + 500; script.update({}, state, 1) end
  end)
  _G.ug_require, _G.print, _G.api = realRequire, realPrint, nil
  ok(good, err)
  return saved, table.concat(log, "\n"), sent
end

test("density test: west is sent without upgrades and east with, then swapped, and the town is let go", function()
  local s, _, sent = run()
  eq(s.phase, "done"); eq(s.hold.active, false)
  eq(#sent, 2 * #s.spots)
  ok(#s.spots >= 4, "spots: " .. #s.spots)
  for i, r in ipairs(sent) do
    local east = r.x > 0
    eq(r.upgrades, east == (i <= #s.spots), "request " .. i)
  end
end)

test("density test: the summary separates upgrades from new buildings, and the target stays put", function()
  local s, log = run()
  local n = #s.spots
  ok(log:find("SUMMARY Q1 upgrades=false place=full type=homes requests=" .. n .. " nothing=0 new=" .. n .. " newAboveLevel1=0 level-up=0", 1, true), log)
  ok(log:find("SUMMARY Q2 upgrades=true raised a level or capacity: n=" .. n .. " min=0m", 1, true), log)
  ok(log:find("SUMMARY Q1 upgrades=false raised a level or capacity: none; in the other half: 0 | new buildings: n=" .. n .. " min=100m", 1, true), log)
  ok(log:find("TARGET after round 2 wanted(RCI)=1400/600/600 engine-target(RCI)=1400/600/600", 1, true), log)
end)
