-- Specs for the saved state of the town growth control: migration keeps controlled towns, the session reset,
-- and when experience is sent on give-back.
local test, eq, ok = T.test, T.eq, T.ok
local gs = ug_require "/urban_development/growth_state.tl"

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

test("give back: initial = built over size factors, so initial x sizeFactors fits what is built (Plainfield)", function()
  local sf = { 5.218, 6.594, 4.269 }
  local out = gs.giveBackInitial({ 302, 461, 369 }, sf)
  eq(out[1], 58); eq(out[2], 70); eq(out[3], 86)
  for i = 1, 3 do ok(math.abs(out[i] * sf[i] - ({ 302, 461, 369 })[i]) < sf[i], "within one unit of built") end
  local sum = out[1] + out[2] + out[3]
  ok(math.abs(sum * 5.28 - 1132) < 15, "vanilla's sum(initial) x factor lands near built")
  eq(gs.giveBackInitial({ 10, 10, 10 }, { 0, -1, 2 })[1], 0)
end)

test("state: an estimated initial divides the reset live values by the size factors", function()
  local est = gs.estimateInitial({ 329, 515, 468 }, { 5.218, 6.594, 4.269 })
  ok(math.abs(est[1] - 63.05) < 0.01)
  ok(math.abs(est[2] - 78.1) < 0.1 and math.abs(est[3] - 109.6) < 0.1)
end)

test("controlled town: initial = mod target over size factors, so the game's own target is the mod's (Golden Glades)", function()
  local sf = { 2.099, 1.394, 1.228 }
  local target = { 426, 176, 268 }
  local out = gs.initialFor(target, sf)
  eq(out[1], 203); eq(out[2], 126); eq(out[3], 218)   -- the values it had before the take-over
  for i = 1, 3 do ok(math.abs(out[i] * sf[i] - target[i]) < sf[i], "initial x sizeFactors within one unit of the target") end
  -- after the first DevelopAt the game had reset it to what was built (430/171/261): setting it again undoes that
  local reset = { 430, 171, 261 }
  local back = gs.initialFor(target, sf)
  ok(back[1] * sf[1] < reset[1] and back[1] * sf[1] > 400)
  eq(gs.initialFor({ 10, 10, 10 }, { 0, -1, 2 })[3], 5)
end)

test("state: a malformed town entry is kept as a minimal one, so the town is still given back", function()
  local new = gs.migrate({ version = 1, towns = { [3] = "junk", [4] = { initial = "x", xpPending = "y" }, [5] = entry() } }, 2)
  for _, e in ipairs({ 3, 4 }) do
    ok(new.towns[e], "kept")
    eq(new.towns[e].confirmedOff, true); eq(new.towns[e].xpPending, 0); eq(new.towns[e].initial, nil)
  end
  eq(new.towns[5].xpPending, 4, "the good entry is unchanged")
end)

test("state: give-back falls back to the saved initial for a zero or missing size factor", function()
  local out = gs.giveBackInitial({ 302, 461, 369 }, { 5.218, 0, nil }, { 50.4, 70.6, 86 })
  eq(out[1], 58); eq(out[2], 71); eq(out[3], 86)
  eq(gs.giveBackInitial({ 10, 10, 10 }, { 0, 0, 0 }, nil)[1], 0, "no saved value: 0")
end)

test("state: one town failing to be given back does not stop the others", function()
  local seen = {}
  local done, failed = gs.giveEachBack({ 1, 2, 3 }, function(e)
    if e == 2 then error("boom") end
    seen[#seen + 1] = e
  end)
  eq(#done, 2); eq(seen[2], 3)
  eq(#failed, 1); eq(failed[1][1], 2)
  ok(failed[1][2]:find("boom", 1, true))
end)

test("state: an error after experience was sent saves the state, so give-back cannot send it again", function()
  local s = { version = 1, towns = { [3] = entry({ xpPending = 4 }) } }
  local saved
  local ok2, err = pcall(gs.saveOnError, s, function(x) saved = x end, function()
    s.towns[3].xpPending = 0   -- sent on, then something else throws
    error("later failure", 0)
  end)
  eq(ok2, false); eq(err, "later failure")
  eq(saved.towns[3].xpPending, 0)
  eq(gs.giveBackExperience(saved.towns[3].xpPending, false, true), 0)
  local called = false
  gs.saveOnError(s, function() called = true end, function() end)
  eq(called, false, "no save when nothing failed")
end)

test("state: a town's list of held-back places survives a migration", function()
  eq(gs.migrate({ version = 1, towns = { [3] = entry({ heldPlaces = "1,2,1,stop" }) } }, 2).towns[3].heldPlaces, "1,2,1,stop")
end)
