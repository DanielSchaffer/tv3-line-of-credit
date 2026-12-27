local B = ug_require "/town_rci/bars.tl"
local test, ok, eq = T.test, T.ok, T.eq

test("bars: demand met gives no bar", function()
  eq(B.steps(100, 100), 0)
  eq(B.fraction(100, 100), 0)
end)

test("bars: a gap below one building counts as met, so tiny towns do not jump", function()
  eq(B.steps(3, 1), 0)
  eq(B.steps(B.MET_BELOW_CAPACITY - 1, 0), 0)
  eq(B.steps(1000, 1000 - (B.MET_BELOW_CAPACITY - 1)), 0)
end)

test("bars: up when the target is above built, down when built is above target", function()
  ok(B.steps(110, 100) > 0)
  ok(B.steps(90, 100) < 0)
  eq(B.steps(110, 100), -B.steps(90, 100))
end)

test("bars: full height at 20 % either way and beyond", function()
  eq(B.steps(120, 100), B.STEPS)
  eq(B.steps(80, 100), -B.STEPS)
  eq(B.steps(500, 100), B.STEPS)
  eq(B.steps(0, 100), -B.STEPS)
end)

test("bars: half of the full gap gives about half the height", function()
  eq(B.steps(110, 100), B.STEPS / 2)
  eq(B.steps(90, 100), -B.STEPS / 2)
end)

test("bars: a real gap always shows at least one step", function()
  eq(B.steps(1005, 1000), 1)
  eq(B.steps(995, 1000), -1)
end)

test("bars: nothing built", function()
  eq(B.steps(40, 0), B.STEPS)
  eq(B.steps(0, 0), 0)
  eq(B.steps(2, 0), 0)
end)

test("bars: allSteps maps R, C, I and tolerates missing built entries", function()
  local s = B.allSteps({ 120, 100, 80 }, { 100, 100, 100 })
  eq(s[1], B.STEPS); eq(s[2], 0); eq(s[3], -B.STEPS)
  eq(B.allSteps({ 50 }, {})[1], B.STEPS)
end)

test("bars: split gives the steps above and below the line", function()
  local up, down = B.split(3)[1], B.split(3)[2]
  eq(up, 3); eq(down, 0)
  eq(B.split(-5)[1], 0); eq(B.split(-5)[2], 5)
  eq(B.split(0)[1], 0); eq(B.split(0)[2], 0)
end)

test("bars: tooltip lists target, built and signed gap per land use", function()
  local t = B.tooltip({ 120, 50 }, { 100, 60 }, { "R", "C" })
  eq(t, "R: target 120, built 100, gap +20\nC: target 50, built 60, gap -10")
  eq(B.tooltip({ 5 }, { 5 }, { "I" }), "I: target 5, built 5, gap 0")
  eq(B.tooltip({ 5 }, { 5 }, { "I" }, { -2 }), "I: target 5, built 5, gap 0 (other -2)")
end)

test("bars: inputs are not mutated", function()
  local t, b = { 120, 50 }, { 100, 60 }
  B.allSteps(t, b)
  eq(t[1], 120); eq(b[2], 60)
end)
