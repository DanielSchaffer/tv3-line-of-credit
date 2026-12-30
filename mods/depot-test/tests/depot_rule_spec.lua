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

-- Every lastInterval in the DEPOTTEST OUTPUT lines of the two runs (4000 ms a day), with the rule's capacity and the
-- productivity in effect when the batch was made. 06af2cc: capacity 20, 16-item batch; 31cb10b: capacity 1, 1-item batch.
local DAY_MS = 4000
local MEASURED = {
  { run = "06af2cc", depot = 235238, capacity = 20, productivity = 1, ms = 159200, note = "batch at build" },
  { run = "06af2cc", depot = 86983, capacity = 20, productivity = 1, ms = 143675, note = "batch at build" },
  { run = "06af2cc", depot = 86983, capacity = 20, productivity = 0.25, ms = 574702, note = "second batch, day 22316" },
  { run = "31cb10b", depot = 248217, capacity = 1, productivity = 1, ms = 3184007, note = "batch at build" },
  { run = "31cb10b", depot = 107375, capacity = 1, productivity = 1, ms = 2946879, note = "batch at build" },
}

test("depot_rule: the wait is WAIT_DAYS_AT_CAPACITY_1 / (capacity * productivity), as measured in both runs", function()
  near(rule.WAIT_DAYS_AT_CAPACITY_1, 796, "3184000 ms at 4000 ms a day")
  local factor = {}
  for _, m in ipairs(MEASURED) do
    local predicted = rule.waitDays(m.productivity, m.capacity) * DAY_MS
    local f = predicted / m.ms   -- the depot's own factor: 1 to 1.11 seen
    local label = string.format("%s depot %d %s: predicted %.0f, measured %d", m.run, m.depot, m.note, predicted, m.ms)
    ok(f >= 0.999 and f <= 1.11, label)
    if factor[m.depot] then
      ok(math.abs(f - factor[m.depot]) / f < 1e-4, label .. ": same factor as the depot's first batch, " .. factor[m.depot])
    end
    factor[m.depot] = factor[m.depot] or f
  end
  ok(factor[86983] > 1.1, "depot 86983 waited 1/1.108 of the formula, at both batches")
  eq(rule.waitDays(0, 1), math.huge, "productivity 0 at a batch: endless (2147483647 ms seen)")
end)

test("depot_rule: the depot's rule waits under a day after the batch made at build", function()
  ok(rule.waitDays(1, 800) < 1, "capacity 800 at the default productivity 1")
  near(rule.waitDays(1, 1), 796, "31cb10b's capacity 1: the 796-day first wait")
end)

test("depot_rule: productivity makes the window's output over WINDOW_DAYS with the depot's batch and capacity", function()
  -- 71 bricks in 60 days (seen in game): 35.5 items, one item every 60 / 35.5 days
  local p = rule.productivity({ [BRICKS] = 71 }, 1, 800)
  near(p, 35.5 / 60 * 796 / 800)
  near(rule.waitDays(p, 800), 60 / 35.5, "batch of 1: the wait is the time per item")
  near(60 / rule.waitDays(p, 800) * 1, rule.output({ [BRICKS] = 71 }), "items over the window")
  -- the same rate with 2 items a batch needs half the productivity, with twice the capacity half again
  near(rule.productivity({ [BRICKS] = 71 }, 2, 800), p / 2)
  near(rule.productivity({ [BRICKS] = 71 }, 1, 1600), p / 2)
  -- above 1 when the rate needs it (the script sets it again every step after the workers script resets it)
  ok(rule.productivity({ [BRICKS] = 130 }, 1, 800) > 1, "130 bricks in 60 days")
end)

test("depot_rule: with no or few deliveries, productivity stays at the one that waits MAX_WAIT_DAYS", function()
  local floor = 796 / 800 / rule.MAX_WAIT_DAYS
  near(rule.productivity({}, 1, 800), floor, "idle")
  near(rule.productivity({ [FUEL] = 50 }, 1, 800), floor, "other cargo")
  near(rule.waitDays(rule.productivity({}, 1, 800), 800), rule.MAX_WAIT_DAYS, "an idle depot makes one item per MAX_WAIT_DAYS")
  near(rule.productivity({ [PLANKS] = 2 }, 1, 800), floor, "1 item in 60 days is below the floor")
  near(rule.productivity({}, 16, 20), 796 / 20 / rule.MAX_WAIT_DAYS, "the floor follows the capacity, not the batch")
  ok(rule.productivity({ [PLANKS] = 14 }, 1, 800) > floor, "7 items in 60 days are above it")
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
  eq(rule.output(sum), 0)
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

-- A day-by-day run: what the depot's trigger stock should hold at the end of each step.
local function run(days, deliveriesOn)
  local d = rule.newDepot()
  local wanted = {}
  for day = 1, days do
    if deliveriesOn(day) then deliver(d, PLANKS, 2) end
    wanted[day] = rule.triggerWanted((select(1, rule.closeStep(d))))
  end
  return wanted
end

test("depot_rule: no deliveries ever: the trigger stays empty, so nothing is made", function()
  for _, w in ipairs(run(200, function() return false end)) do eq(w, 0) end
end)

test("depot_rule: deliveries starting set the trigger on the day they arrive", function()
  local w = run(30, function(day) return day >= 10 end)
  eq(w[9], 0)
  eq(w[10], 1)
  eq(w[30], 1)
end)

test("depot_rule: deliveries stopping clear the trigger once the window is empty, not before", function()
  local w = run(200, function(day) return day <= 10 end)
  eq(w[10], 1)
  eq(w[10 + rule.WINDOW_STEPS - 1], 1, "last day with a delivery in the window")
  eq(w[10 + rule.WINDOW_STEPS], 0, "first day without")
  eq(w[200], 0)
end)

test("depot_rule: an idle depot keeps the productivity of the longest wait", function()
  near(rule.waitDays(rule.productivity({}, 1, 800), 800), rule.MAX_WAIT_DAYS, "wait")
end)

test("depot_rule: a market counts whatever is delivered, over the same window", function()
  local market = rule.newDepot()
  for _ = 1, 3 do rule.add(market, "danielschaffer_depot_test::/depot_test/supply.cargo") end
  eq(rule.delivered(market), 0, "the step is not finished")
  rule.closeStep(market)
  eq(rule.delivered(market), 3)
  for _ = 1, rule.WINDOW_STEPS do rule.closeStep(market) end
  eq(rule.delivered(market), 0, "it has left the window")
end)
