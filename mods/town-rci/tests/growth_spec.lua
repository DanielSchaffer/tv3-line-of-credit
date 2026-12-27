-- Specs for the town growth experiment's pure logic (growth.tl) and its default settings (growth_config.tl).
local test, eq, ok = T.test, T.eq, T.ok
local growth = ug_require "/town_rci/growth.tl"
local config = ug_require "/town_rci/growth_config.tl"

local function sample(o)
  local s = { cycle = 1, kind = "develop", date = "1 Jan 1900", segments = 40, radiusSegments = 70, buildings = 100, target = { 10, 5, 3 },
    built = { 8, 5, 3 }, size = { 1, 1, 1 }, developmentActive = false, developCalls = 0, sizeCalls = 0 }
  for k, v in pairs(o or {}) do s[k] = v end
  return s
end

test("growth config: off by default, no town chosen, streets off and buildings on", function()
  eq(config.ENABLED, false)
  eq(config.TOWN_NAME, "")
  eq(config.DEVELOP_STREETS, false)
  eq(config.UPGRADE_BUILDINGS, true)
end)

test("growth: isDue on first run and after the interval only", function()
  ok(growth.isDue(0, nil, 100))
  ok(not growth.isDue(99, 0, 100))
  ok(growth.isDue(100, 0, 100))
end)

test("growth: cycleKind makes every Nth cycle size-only, only when driving size", function()
  eq(growth.cycleKind(1, true, 3), "develop")
  eq(growth.cycleKind(3, true, 3), "size")
  eq(growth.cycleKind(6, true, 3), "size")
  eq(growth.cycleKind(3, false, 3), "develop")
  eq(growth.cycleKind(3, true, 0), "develop")
end)

test("growth: pickBatch walks the list in turn and wraps", function()
  local picks, cursor = growth.pickBatch(5, 0, 2)
  eq(table.concat(picks, ","), "1,2"); eq(cursor, 2)
  picks, cursor = growth.pickBatch(5, cursor, 2)
  eq(table.concat(picks, ","), "3,4"); eq(cursor, 4)
  picks, cursor = growth.pickBatch(5, cursor, 2)
  eq(table.concat(picks, ","), "5,1"); eq(cursor, 1)
end)

test("growth: pickBatch never repeats a point within a batch and handles small or empty lists", function()
  local picks, cursor = growth.pickBatch(2, 0, 5)
  eq(table.concat(picks, ","), "1,2"); eq(cursor, 2)
  picks, cursor = growth.pickBatch(0, 7, 5)
  eq(#picks, 0); eq(cursor, 0)
end)

test("growth: pickBatch copes with a cursor beyond a list that shrank", function()
  local picks = growth.pickBatch(3, 10, 2)
  eq(table.concat(picks, ","), "2,3")
end)

test("growth: nextSizeFactors grows by the step and stops at the cap", function()
  local nextSize, changed = growth.nextSizeFactors({ 1, 2, 0 }, { 1, 2, 0 }, 0.1, 0.15)
  ok(changed)
  ok(math.abs(nextSize[1] - 1.1) < 1e-9); ok(math.abs(nextSize[2] - 2.2) < 1e-9); eq(nextSize[3], 0)
  nextSize, changed = growth.nextSizeFactors(nextSize, { 1, 2, 0 }, 0.1, 0.15)
  ok(changed)
  ok(math.abs(nextSize[1] - 1.15) < 1e-9)
  nextSize, changed = growth.nextSizeFactors(nextSize, { 1, 2, 0 }, 0.1, 0.15)
  ok(not changed)
end)

test("growth: nextSizeFactors never shrinks a factor that is already above the cap", function()
  local nextSize, changed = growth.nextSizeFactors({ 2 }, { 1 }, 0.1, 0.15)
  ok(not changed); eq(nextSize[1], 2)
end)

test("growth: verdict says YES only for buildings up with streets unchanged", function()
  local first = sample()
  ok(growth.verdict(first, sample({ buildings = 104, developCalls = 10 })):find("^YES"))
  ok(growth.verdict(first, sample({ buildings = 104, segments = 43, developCalls = 10 })):find("^MIXED"))
  ok(growth.verdict(first, sample({ segments = 43, developCalls = 10 })):find("^NO: street"))
  ok(growth.verdict(first, sample({ buildings = 104, radiusSegments = 72, developCalls = 10 })):find("^MIXED"))
  ok(growth.verdict(first, sample({ developCalls = 10 })):find("^NO GROWTH"))
  ok(growth.verdict(first, sample({ buildings = 104 })):find("^NO DATA"))
end)

test("growth: log lines carry the one prefix, the date and the numbers", function()
  local line = growth.sampleLine(sample({ cycle = 4, kind = "size", developCalls = 15, sizeCalls = 1 }))
  eq(line:sub(1, #growth.PREFIX + 1), "TGTEST ")
  ok(line:find("1 Jan 1900", 1, true)); ok(line:find("segments=40 radius-segments=70", 1, true)); ok(line:find("buildings=100", 1, true))
  ok(line:find("target(RCI)=10/5/3", 1, true)); ok(line:find("built(RCI)=8/5/3", 1, true))
  ok(line:find("calls(develop=15 size=1)", 1, true))
  local summary = growth.summaryLine(sample(), sample({ buildings = 104, developCalls = 10 }))
  eq(summary:sub(1, 14), "TGTEST SUMMARY")
  ok(summary:find("buildings 100 -> 104 (+4)", 1, true)); ok(summary:find("segments 40 -> 40 (+0)", 1, true))
  ok(summary:find("=> YES", 1, true))
end)
