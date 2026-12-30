-- Specs for the density rule (density.tl): what a place lacks for the upgrades in reach, and the log lines.
local test, eq, ok = T.test, T.eq, T.ok
local density = ug_require "/urban_development/density.tl"
local districts = ug_require "/urban_development/districts.tl"
local option = ug_require "/urban_development/growth_option.tl"
local score = ug_require "/urban_development/site_score.tl"
local config = ug_require "/urban_development/growth_config.tl"

-- The needs missing at a place that has the ones listed in `present`.
local function missing(reach, present)
  local has = {}
  for _, need in ipairs(present or {}) do has[need] = true end
  return table.concat(density.missing(reach, function(need) return has[need] == true end), "+")
end
local function one(type, level) return { { type = type, level = level } } end

test("density: level 2 needs a stop for homes and shops, freight for industry", function()
  eq(missing(one(1, 1)), "stop"); eq(missing(one(2, 1)), "stop"); eq(missing(one(3, 1)), "freight")
  eq(missing(one(1, 1), { "stop" }), ""); eq(missing(one(2, 1), { "stop" }), ""); eq(missing(one(3, 1), { "freight" }), "")
end)

test("density: levels 3 and 4 also need shops, a market or a depot", function()
  for level = 2, 4 do
    eq(missing(one(1, level), { "stop" }), "shops"); eq(missing(one(2, level), { "stop" }), "market"); eq(missing(one(3, level), { "freight" }), "depot")
    eq(missing(one(1, level), { "stop", "shops" }), "")
    eq(missing(one(2, level), { "stop", "market" }), "")
    eq(missing(one(3, level), { "freight", "depot" }), "")
  end
  eq(missing(one(1, 2), { "shops" }), "stop", "the lower need still counts")
end)

test("density: one building in reach that lacks something holds the place back; nothing in reach does not", function()
  eq(missing({ { type = 1, level = 1 }, { type = 3, level = 2 } }, { "stop" }), "freight+depot")
  eq(missing({}), "")
end)

test("density: a need is asked once, and only when it matters", function()
  local asked = {}
  density.missing({ { type = 1, level = 1 }, { type = 1, level = 1 }, { type = 2, level = 1 } }, function(need) asked[#asked + 1] = need; return true end)
  eq(table.concat(asked, ","), "stop")
end)

test("density: a stop counts with room, not when all its lines are full or it is overcrowded", function()
  local function counts(share, room) return score.stopScore(share, room, config.NO_ROOM_FACTOR) > config.DENSITY_STOP_SCORE end
  ok(counts(0, 1)); ok(counts(0.2, 0.5))
  ok(not counts(0, 0), "no room on any line"); ok(not counts(0.6, 1), "overcrowded")
end)

test("density: a district serves the points in its catchment once something was delivered, by kind", function()
  local list = { { entity = 1, kind = "depot", x = 0, y = 0, delivered = 2 }, { entity = 2, kind = "market", x = 0, y = 0, delivered = 0 } }
  ok(districts.served(list, "depot", 100, 0, 300, 1))
  ok(not districts.served(list, "depot", 400, 0, 300, 1), "too far")
  ok(not districts.served(list, "market", 100, 0, 300, 1), "nothing delivered")
  ok(not districts.served({}, "depot", 0, 0, 300, 1))
end)

test("density: the setting is on unless it was set to off", function()
  ok(option.isOnByDefault(nil)); ok(option.isOnByDefault(1)); ok(option.isOnByDefault(1.0)); ok(not option.isOnByDefault(0))
end)

test("density: the town line counts a site once and each of its needs", function()
  eq(density.townLine("Bootle", { 1, 1, 2, 4 }, { {}, { "stop" }, { "stop", "shops" } }),
    "TDENSITY TOWN Bootle: buildings L1=2 L2=1 L3=0 L4=1; 2 of 3 sites held back, missing stop=2 shops=1 market=0 freight=0 depot=0")
end)
