-- Specs for districts.tl: when a depot or market gets a seed, and what its catchment does to the odds.
local test, eq, ok = T.test, T.eq, T.ok
local districts = ug_require "/urban_development/districts.tl"
local config = ug_require "/urban_development/growth_config.tl"

local P = { radius = 300, bonusMin = 2, bonusMax = 5, busy = 40 }
local function depot(x, delivered) return { entity = 7, kind = "depot", x = x, y = 0, delivered = delivered or 0 } end

test("districts: a seed needs an empty catchment, a town that wants more and a home to swap", function()
  local function decide(...) return (districts.seedDecision(...)) end
  eq(decide(0, 0.2, 3), true)
  eq(decide(1, 0.2, 3), false, "already has one of its type")
  eq(decide(0, 0, 3), false, "the town wants none")
  eq(decide(0, 0.2, 0), false, "no home")
  local _, why = districts.seedDecision(0, 0, 3)
  ok(why:find("^waiting"), "it waits until the town wants one: " .. why)
end)

test("districts: the bonus runs from the minimum without deliveries to the maximum when busy", function()
  eq(districts.bonus(0, P), 2)
  eq(districts.bonus(20, P), 3.5)
  eq(districts.bonus(40, P), 5)
  eq(districts.bonus(4000, P), 5)
end)

test("districts: a depot pulls industry only, a market shops only, and only inside the catchment", function()
  local market = { entity = 8, kind = "market", x = 0, y = 0, delivered = 0 }
  eq((districts.factor({ depot(0) }, 3, 300, 0, P)), 2)
  eq((districts.factor({ depot(0) }, 3, 301, 0, P)), 1)
  for _, t in ipairs({ 0, 1, 2 }) do eq((districts.factor({ depot(0) }, t, 0, 0, P)), 1) end
  eq((districts.factor({ market }, 2, 0, 0, P)), 2)
  eq((districts.factor({ market }, 3, 0, 0, P)), 1)
  eq((districts.factor({}, 3, 0, 0, P)), 1)
end)

test("districts: overlapping catchments count once, with the busiest one", function()
  local busy = depot(100, 40)
  local factor, from = districts.factor({ depot(0), busy, depot(50) }, 3, 0, 0, P)
  eq(factor, 5)
  eq(from, busy)
end)

test("districts: homes are tried from the lowest level, then the nearest", function()
  local homes = { { con = 1, x = 10, y = 0, level = 2 }, { con = 2, x = 200, y = 0, level = 1 }, { con = 3, x = 50, y = 0, level = 1 } }
  local order = districts.homeOrder(depot(0), homes)
  eq(order[1].con, 3); eq(order[2].con, 2); eq(order[3].con, 1)
  eq(homes[1].con, 1, "the list given is left alone")
end)

test("districts: the shipped settings only ever raise the odds", function()
  ok(config.DISTRICT_BONUS_MIN >= 1 and config.DISTRICT_BONUS_MAX >= config.DISTRICT_BONUS_MIN)
  ok(config.DISTRICT_BUSY_ITEMS > 0)
end)
