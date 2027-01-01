local test, eq, ok = T.test, T.eq, T.ok
local rule = ug_require "trexarming_urban_development::/urban_development/depot_rule.tl"
local config = ug_require "trexarming_urban_development::/urban_development/growth_config.tl"

local function deliver(tally, n) for _ = 1, n do rule.add(tally) end end

test("depot rule: deliveries count once their step closes, over the last window only", function()
  local t = rule.newTally()
  deliver(t, 3)
  eq(rule.delivered(t), 0)
  eq(rule.closeStep(t), 3)
  for _ = 2, rule.WINDOW_STEPS do rule.closeStep(t) end
  eq(rule.delivered(t), 3)
  eq(rule.closeStep(t), 0)
end)

test("depot rule: half an item per delivery over the window, and no deliveries give no output", function()
  eq(rule.output(40), 20)
  eq(rule.triggerWanted(0), 0)
  eq(rule.triggerWanted(1), 1)
  -- the productivity makes a 1 item batch at capacity 800 wait window / output days
  local value = rule.productivity(40, 1, 800)
  ok(math.abs(rule.waitDays(value, 800) - rule.WINDOW_DAYS / 20) < 1e-9)
  ok(math.abs(rule.waitDays(rule.productivity(1, 1, 800), 800) - rule.MAX_WAIT_DAYS) < 1e-9, "never slower than the longest wait")
end)

test("depot rule: the area is 300 m around the building, and the nearest of the kind counts", function()
  eq(config.DISTRICT_RADIUS, 300)
  local sites = {
    { entity = 1, kind = "depot", x = 0, y = 0 },
    { entity = 2, kind = "depot", x = 500, y = 0 },
    { entity = 3, kind = "market", x = 290, y = 0 },
  }
  local function at(x) return rule.nearest(sites, "depot", x, 0, config.DISTRICT_RADIUS) end
  eq(at(300), 2)
  eq(at(240), 1)
  eq(at(-300), 1)
  eq(at(-301), nil)
end)
