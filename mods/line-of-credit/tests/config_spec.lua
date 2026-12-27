local C = ug_require "/loc/config.tl"
local test, eq, ok = T.test, T.eq, T.ok

test("config: tiers ascend in score", function()
  for i = 2, #C.tiers do ok(C.tiers[i].minScore > C.tiers[i - 1].minScore) end
  eq(C.tiers[1].minScore, 0)
end)

test("config: params map indices to values", function()
  local s = C.settingsFromParams({ drawFeePct = 2, rolloverMode = 1, graceMultiplier = 0, rateMultiplier = 1.5 })
  eq(s.drawFeePct, 0.01); eq(s.rolloverMode, "respread"); eq(s.graceMultiplier, 0); eq(s.rateMultiplier, 1.5)
  local d = C.settingsFromParams(nil)
  eq(d.rolloverMode, "keep_schedule"); eq(d.drawFeePct, 0)
end)
