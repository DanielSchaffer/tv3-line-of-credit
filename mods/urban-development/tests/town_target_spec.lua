-- Specs for town_target.tl: the growth step the base script would take, worked out by the mod.
local test, eq, ok = T.test, T.eq, T.ok
local target = ug_require "/urban_development/town_target.tl"

local function near(a, b, msg) ok(math.abs(a - b) < 1e-6, (msg or "") .. " expected " .. b .. ", got " .. a) end
local function sum(t) local s = 0; for _, v in ipairs(t) do s = s + v end; return s end

test("target: mapClamp maps and clamps like the base helper", function()
  near(target.mapClamp(0.4, 0.4, 0.5, 1.0, 0.5), 1.0)
  near(target.mapClamp(0.45, 0.4, 0.5, 1.0, 0.5), 0.75)
  near(target.mapClamp(0.9, 0.4, 0.5, 1.0, 0.5), 0.5)
  near(target.mapClamp(0.1, 0.4, 0.5, 1.0, 0.5), 1.0)
end)

test("target: growthDue only when the whole part of the new total rises", function()
  local due, newSum = target.growthDue({ 100, 50, 50 }, { 100, 50, 50 }, 1.0)
  ok(not due); near(newSum, 200)
  due, newSum = target.growthDue({ 100, 50, 50 }, { 100, 50, 50 }, 1.2)
  ok(due); near(newSum, 240)
  ok(not (target.growthDue({ 100, 50, 50 }, { 100, 50, 50.9 }, 1.0004)))
  ok((target.growthDue({ 100, 50, 50 }, { 100, 50, 50 }, 1.006)))
end)

test("target: rebalance with no limits in play keeps weights that already sum to 1", function()
  local w = target.rebalance({ 0.5, 0.3, 0.2 }, { 0.1, 0.1, 0.1 }, { 1, 1, 1 })
  near(w[1], 0.5); near(w[2], 0.3); near(w[3], 0.2)
end)

test("target: rebalance lifts a weight below its minimum and takes the share from the others", function()
  local w = target.rebalance({ 0.9, 0.1, 0.0 }, { 0.1, 0.1, 0.1 }, { 1, 1, 1 })
  near(sum(w), 1); ok(w[3] >= 0.1 - 1e-9); ok(w[2] >= 0.1 - 1e-9); near(w[3], 0.1); near(w[1], 0.8)
end)

test("target: rebalance caps a weight at its maximum and hands the excess to the others", function()
  local w = target.rebalance({ 0.8, 0.1, 0.1 }, { 0.05, 0.05, 0.05 }, { 0.5, 1, 1 })
  near(w[1], 0.5); near(sum(w), 1); near(w[2], 0.25); near(w[3], 0.25)
end)

test("target: step splits the extra capacity by usage and keeps the total", function()
  local out = target.step({ 100, 50, 50 }, { 0.5, 0.25, 0.25 }, { 1000, 1000, 1000 }, 0.05, 240)
  ok(out); near(sum(out), 240)
  near(out[1], 100 + 20); near(out[2], 50 + 10); near(out[3], 50 + 10)
end)

test("target: step changes nothing when no land use is in use", function()
  eq(target.step({ 100, 50, 50 }, { 0, 0, 0 }, { 1, 1, 1 }, 0.05, 240), nil)
end)

test("target: step applies the minimum share, and the per-town cap on a dominant land use", function()
  local out = target.step({ 100, 100, 100 }, { 1, 0, 0 }, { 1000, 1000, 1000 }, 0.1, 400)
  ok(out); near(sum(out), 400)
  ok(out[2] - 100 >= 0.1 * 100 - 1e-9, "commercial gets at least the minimum share of the extra")
  -- All the extra to residential would make it 200/400 of the town, at the 0.5 cap; it stays within 0.5 of the new total.
  ok(out[1] / 400 <= 0.5 + 1e-9, "residential share capped")
end)

test("target: constants are the base script's", function()
  eq(target.MAX_TOWN_FRACTION, 0.5); eq(target.MAX_TOWN_FRACTION_FROM, 0.4)
  eq(target.MAX_MAP_FRACTION, 0.4); eq(target.MAX_MAP_FRACTION_FROM, 0.32)
end)

-- Replay of the Plainfield numbers (3/2/05 log): vanilla initial 58/69/87, sizeFactors 5.218/6.594/4.269, factor 5.28.
test("target: Plainfield stays near 1130 at factor 5.28 and rises only with the factor", function()
  local initial = { 58, 69, 87 }
  local sizeFactors = { 5.218, 6.594, 4.269 }
  local built = { 302, 461, 369 }
  local current = {}
  for i = 1, 3 do current[i] = initial[i] * sizeFactors[i] end
  local due, newSum = target.growthDue(initial, current, 5.28)
  near(newSum, 1129.92)
  ok(newSum > 1100 and newSum < 1160, "near 1130")
  ok(not due, "nothing to grow: the town already stands at its target")
  -- Building more (what the mod does with DevelopAt) must not move the target: the captured initial is fixed.
  local _, again = target.growthDue(initial, { 329, 515, 468 }, 5.28)
  near(again, newSum)
  -- Only the factor moves it.
  local _, higher = target.growthDue(initial, built, 5.5)
  near(higher, 214 * 5.5)
  -- The runaway: applying the factor to the reset initial (= built) gives about 7000.
  local _, runaway = target.growthDue({ 329, 515, 468 }, built, 5.28)
  ok(runaway > 6000, "this is the bug the captured initial avoids")
end)
