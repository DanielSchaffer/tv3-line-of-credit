-- Specs for the saved state of the town growth control: migration keeps controlled towns, the session reset,
-- and when experience is sent on give-back.
local test, eq, ok = T.test, T.eq, T.ok
local gs = ug_require "/town_rci/growth_state.tl"

local function entry(extra)
  local e = { landUse = { 1, 2, 3 }, takenAtMs = 5, confirmedOff = true, xpPending = 4 }
  for k, v in pairs(extra or {}) do e[k] = v end
  return e
end

test("state: a missing or malformed state becomes a fresh one", function()
  eq(gs.migrate(nil, 2).version, 2)
  eq(next(gs.migrate(nil, 2).towns), nil)
  eq(next(gs.migrate({ version = 1 }, 2).towns), nil)
end)

test("state: a version bump keeps every controlled town and its experience", function()
  local old = { version = 1, topUpBroken = false, towns = { [7] = entry(), [9] = entry({ xpPending = 0 }) } }
  local new = gs.migrate(old, 2)
  eq(new.version, 2)
  ok(new.towns[7] and new.towns[9], "towns kept, so they can still be given back")
  eq(new.towns[7].xpPending, 4)
  eq(new.towns[7].landUse[3], 3)
  eq(old.version, 1, "input is not modified")
  eq(old.towns[7].xpCarry, nil, "input is not modified")
end)

test("state: migration fills missing fields; a stored entry counts as switched off", function()
  local new = gs.migrate({ version = 0, towns = { [3] = { landUse = { 1, 1, 1 } } } }, 1)
  local e = new.towns[3]
  eq(e.confirmedOff, true)
  eq(e.xpPending, 0); eq(e.xpCarry, 0); eq(e.calls, 0); eq(e.noRoad, 0)
end)

test("state: a newer state (downgrade) also keeps its towns", function()
  local new = gs.migrate({ version = 9, towns = { [3] = entry() } }, 1)
  ok(new.towns[3])
  eq(new.version, 1)
end)

test("state: a new session clears the pass-on failure and the expectation", function()
  local s = { version = 1, topUpBroken = true, towns = { [3] = entry({ xpMisses = 3, xpExpected = 100 }) } }
  gs.startSession(s)
  eq(s.topUpBroken, false)
  eq(s.towns[3].xpMisses, 0)
  eq(s.towns[3].xpExpected, nil)
  eq(s.towns[3].xpPending, 4, "pending experience is kept")
end)

test("give back: experience is sent only with a base record and a working pass-on", function()
  eq(gs.giveBackExperience(5, false, true), 5)
  eq(gs.giveBackExperience(5, false, false), 0, "no base record: the base handler would throw")
  eq(gs.giveBackExperience(5, true, true), 0)
  eq(gs.giveBackExperience(0, false, true), 0)
  eq(gs.giveBackExperience(nil, false, true), 0)
end)
