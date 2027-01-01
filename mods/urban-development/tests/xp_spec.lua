-- Specs for xp.tl: the experience the base script drops for towns with development off.
local test, eq, ok = T.test, T.eq, T.ok
local xp = ug_require "/urban_development/xp.tl"

test("xp: rawXp doubles with each tier", function()
  eq(xp.rawXp(10, 0), 10); eq(xp.rawXp(10, 1), 20); eq(xp.rawXp(10, 2), 40); eq(xp.rawXp(5, 3), 40)
end)

test("xp: accrue passes on whole experience and carries the fraction", function()
  local whole, carry = xp.accrue(0, 10, 0.4)
  eq(whole, 4); ok(math.abs(carry) < 1e-9)
  whole, carry = xp.accrue(0, 5, 0.3)
  eq(whole, 1); ok(math.abs(carry - 0.5) < 1e-9)
  whole, carry = xp.accrue(carry, 5, 0.3)
  eq(whole, 2); ok(math.abs(carry) < 1e-9)
end)

test("xp: accrue gives nothing at factor 0 (a town with a very poor rating)", function()
  local whole, carry = xp.accrue(0, 100, 0)
  eq(whole, 0); eq(carry, 0)
end)

test("xp: passengerTier follows the base rules", function()
  eq(xp.passengerTier(true, true, true, false), 0)
  eq(xp.passengerTier(true, true, false, true), 1)
  eq(xp.passengerTier(true, true, false, false), 2)
  eq(xp.passengerTier(true, false, false, false), -1)
  eq(xp.passengerTier(false, false, false, false), 0)
end)

test("xp: percentageXp is a share of the current level", function()
  eq(xp.percentageXp(1000, 2500, 0.1), 150)
  eq(xp.percentageXp(1000, 2500, 0.0001), 1)
end)

test("xp: checkTopUp counts misses in a row and gives up at the limit", function()
  local misses, broken = xp.checkTopUp(100, 100, 2, 3)
  eq(misses, 0); eq(broken, false)
  misses, broken = xp.checkTopUp(100, 90, 0, 3)
  eq(misses, 1); eq(broken, false)
  misses, broken = xp.checkTopUp(100, 90, 2, 3)
  eq(misses, 3); eq(broken, true)
  misses, broken = xp.checkTopUp(100, 150, 2, 3)
  eq(misses, 0); eq(broken, false)
end)

test("xp: logged amounts add up under the base script's names, and zeros are left out", function()
  local log = {}
  xp.logAdd(log, 0, "cargo", 5, 3)
  xp.logAdd(log, 0, "cargo", 5, 0)
  xp.logAdd(log, 2, "passenger", 4, 4)
  local entries = xp.logEntries(log)
  local out = {}
  for _, entry in ipairs(entries) do out[#out + 1] = entry[1] .. "=" .. entry[2] .. (entry[3] and "+" or "") end
  eq(table.concat(out, " "), "experience_gain_0_cargo=3+ experience_gain_2_passenger=4+ experience_raw_0_cargo=10+ experience_raw_2_passenger=4+")
end)
