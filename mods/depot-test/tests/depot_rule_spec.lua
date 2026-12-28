-- Specs for depot_rule.tl: which deliveries count, what they make, the window, and the nearest depot.
local test, eq, ok = T.test, T.eq, T.ok
local rule = ug_require "/depot_test/depot_rule.tl"

local PLANKS = "::/cargos/planks/planks.cargo"
local BRICKS = "::/cargos/bricks/bricks.cargo"
local CEMENT = "::/cargos/cement/cement.cargo"
local TOOLS = "::/cargos/tools/tools.cargo"
local FUEL = "::/cargos/fuel/fuel.cargo"

local function near(actual, expected, msg)
  ok(math.abs(actual - expected) < 1e-9, (msg or "") .. ": expected " .. expected .. ", got " .. actual)
end

local function deliver(depot, cargo, n)
  for _ = 1, n do rule.count(depot, cargo) end
end

test("depot_rule: only planks, bricks, cement and tools count", function()
  local d = rule.newDepot()
  eq(rule.count(d, PLANKS), true)
  eq(rule.count(d, FUEL), false)
  eq(rule.count(d, "danielschaffer_depot_test::/depot_test/supply.cargo"), false)
  eq(d.current[PLANKS], 1)
  eq(d.current[FUEL], nil)
end)

test("depot_rule: no deliveries make nothing", function()
  local made, groups = rule.output({})
  eq(made, 0); eq(groups, 0)
  eq(rule.productivity({}), 0)
  eq(rule.productivity({ [FUEL] = 50 }), 0, "other cargo")
end)

test("depot_rule: a tier 0 item makes PER_TIER0_ITEM, a tools item 2.5 times as much", function()
  near(rule.output({ [PLANKS] = 12 }), 12 * rule.PER_TIER0_ITEM)
  near(rule.output({ [TOOLS] = 4 }), 4 * 2.5 * rule.PER_TIER0_ITEM)
  near(rule.output({ [TOOLS] = 1 }) / rule.output({ [BRICKS] = 1 }), 2.5, "ratio")
end)

test("depot_rule: two different inputs add the bonus; bricks and cement are one input", function()
  local made, groups = rule.output({ [PLANKS] = 12, [TOOLS] = 4 })
  near(made, (12 + 10) * rule.PER_TIER0_ITEM * (1 + rule.TWO_INPUT_BONUS))
  eq(groups, 2)
  made, groups = rule.output({ [BRICKS] = 6, [CEMENT] = 6 })
  near(made, 12 * rule.PER_TIER0_ITEM, "no bonus")
  eq(groups, 1)
  made, groups = rule.output({ [PLANKS] = 1, [BRICKS] = 1, [TOOLS] = 1 })
  near(made, 4.5 * rule.PER_TIER0_ITEM * (1 + rule.TWO_INPUT_BONUS), "three inputs, same bonus")
  eq(groups, 3)
end)

test("depot_rule: productivity makes the window's output over WINDOW_DAYS at the depot's base rate", function()
  -- 12 planks in the window: 6 supplies per 60 days = 0.1 a day; the base rate is 0.4 a day
  near(rule.productivity({ [PLANKS] = 12 }), 12 * rule.PER_TIER0_ITEM / rule.WINDOW_DAYS / rule.BASE_ITEMS_PER_DAY)
  near(rule.productivity({ [PLANKS] = 48 }), 1, "48 planks in 60 days give the base rate")
end)

test("depot_rule: closeStep keeps WINDOW_STEPS buckets, so output drops to 0 once deliveries stop", function()
  local d = rule.newDepot()
  deliver(d, PLANKS, 3)
  deliver(d, FUEL, 2)
  local sum = rule.closeStep(d)
  eq(sum[PLANKS], 3)
  eq(next(d.current), nil, "current counts start again")
  for i = 2, rule.WINDOW_STEPS do
    sum = rule.closeStep(d)
    eq(sum[PLANKS], 3, "still in the window at step " .. i)
  end
  sum = rule.closeStep(d)
  eq(sum[PLANKS], nil, "out of the window")
  eq(#d.buckets, rule.WINDOW_STEPS)
  eq(rule.productivity(sum), 0)
end)

test("depot_rule: closeStep reports when an input starts and stops", function()
  local d = rule.newDepot()
  deliver(d, TOOLS, 1)
  deliver(d, PLANKS, 2)
  local _, changes = rule.closeStep(d)
  eq(#changes, 2)
  eq(changes[1].cargo, PLANKS); eq(changes[1].starts, true)
  eq(changes[2].cargo, TOOLS); eq(changes[2].starts, true)
  deliver(d, PLANKS, 1)
  _, changes = rule.closeStep(d)
  eq(#changes, 0, "no change while both are in the window")
  for _ = 3, rule.WINDOW_STEPS do rule.closeStep(d) end
  _, changes = rule.closeStep(d)
  eq(#changes, 1, "tools leave the window first")
  eq(changes[1].cargo, TOOLS); eq(changes[1].starts, false)
  _, changes = rule.closeStep(d)
  eq(changes[1].cargo, PLANKS); eq(changes[1].starts, false)
end)

test("depot_rule: a building counts for the nearest depot within the radius only", function()
  local sites = { { entity = 1, x = 0, y = 0 }, { entity = 2, x = 400, y = 0 } }
  eq(rule.nearest(sites, 150, 0, 300), 1)
  eq(rule.nearest(sites, 250, 0, 300), 2, "in reach of both: the nearer")
  local e, dist = rule.nearest(sites, 0, 300, 300)
  eq(e, 1); eq(dist, 300)
  eq(rule.nearest(sites, 0, 301, 300), nil, "outside every catchment")
  eq(rule.nearest({}, 0, 0, 300), nil)
end)
