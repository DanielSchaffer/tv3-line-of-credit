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

test("bars: rounds to the nearest step, so a gap under half a step shows as met", function()
  -- one step = FULL_AT_FRACTION / STEPS = 2.5 % of built; half a step = 1.25 %
  eq(B.steps(1005, 1000), 0)
  eq(B.steps(995, 1000), 0)
  eq(B.steps(1012, 1000), 0)
  eq(B.steps(1013, 1000), 1)
  eq(B.steps(987, 1000), -1)
  eq(B.steps(1037, 1000), 1)
  eq(B.steps(1038, 1000), 2)
end)

test("bars: a small town still needs about one building before a bar shows", function()
  eq(B.steps(100 + B.MET_BELOW_CAPACITY - 1, 100), 0)
  ok(B.steps(100 + B.MET_BELOW_CAPACITY, 100) > 0)
end)

test("bars: sameView ignores a fresh table with the same numbers, sees any change", function()
  local function r(t, b, o) return { target = t, built = b, other = o } end
  ok(B.sameView(r({ 120, 50 }, { 100, 60 }), r({ 120, 50 }, { 100, 60 })))
  ok(B.sameView(r({ 1 }, { 1 }, { 3 }), r({ 1 }, { 1 }, { 3 })))
  ok(not B.sameView(r({ 120 }, { 100 }), r({ 121 }, { 100 })))
  ok(not B.sameView(r({ 120 }, { 100 }), r({ 120 }, { 101 })))
  ok(not B.sameView(r({ 1 }, { 1 }, { 3 }), r({ 1 }, { 1 }, { 4 })))
  ok(not B.sameView(r({ 1 }, { 1 }), r({ 1 }, { 1 }, { 0 })))
  ok(not B.sameView(r({ 1 }, { 1 }), nil))
  ok(B.sameView(nil, nil))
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

test("bars: every column has the same cells, the line at the same index, whatever the value", function()
  local axis
  for steps = -B.STEPS, B.STEPS do
    local c = B.cells(steps)
    eq(#c, 2 * B.STEPS + 1)
    local at, on = nil, 0
    for i, kind in ipairs(c) do
      if kind == "axis" then at = i elseif kind == "on" then on = on + 1 end
    end
    eq(at, B.STEPS + 1)
    eq(on, math.abs(steps))
    axis = axis or at
    eq(at, axis)
  end
end)

test("bars: up cells are filled next to the line and grow up, down cells grow down", function()
  local c = B.cells(2)
  eq(c[B.STEPS], "on"); eq(c[B.STEPS - 1], "on"); eq(c[B.STEPS - 2], "off")
  eq(c[B.STEPS + 2], "off")
  local d = B.cells(-1)
  eq(d[B.STEPS + 2], "on"); eq(d[B.STEPS + 3], "off"); eq(d[B.STEPS], "off")
  eq(B.cells(B.STEPS)[1], "on")
  eq(B.cells(-B.STEPS)[2 * B.STEPS + 1], "on")
end)

test("bars: the middle line is wider than the bar, by the same amount on both sides", function()
  assert(B.LINE_WIDTH > B.BAR_WIDTH)
  eq((B.LINE_WIDTH - B.BAR_WIDTH) % 2, 0)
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
