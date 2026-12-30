local test, eq, ok = T.test, T.eq, T.ok
local fake = require("fake_game")
local STEP = 200

local function near(actual, expected) ok(math.abs(actual - expected) < 1e-6, "expected " .. expected .. ", got " .. tostring(actual)) end

local function setup()
  local w = fake.new()
  w.script = w.load("towns_wrapper.script.tl")
  function w.steps(n)
    for _ = 1, n do
      w.time.gameTime, w.time.updateCount = w.time.gameTime + STEP, w.time.updateCount + 1
      eq(w.script.update({}, w.state, STEP), "base result")
    end
  end
  function w.event(id, name, param) return w.script.handleEvent({}, w.state, "", id, name, param) end
  function w.penalty(e, amount) w.event("Towns", "decreaseReputation", { townEntity = e, amount = -amount, reason = "DemolishedTownBuilding" }) end
  return w
end

test("wrapper: the first update lists the towns with development off, once", function()
  local w = setup()
  w.steps(3)
  ok(w.logged("WRAPPER running"):find("1 towns with development OFF: Bootle score=1.0000 authority=1.0000", 1, true))
  local n = 0
  for _, l in ipairs(w.log) do if l:find("WRAPPER", 1, true) then n = n + 1 end end
  eq(n, 1)
  eq(#w.baseCalls, 3, "the base runs on every update")
  w.restore()
end)

test("wrapper: a paused game only runs the base", function()
  local w = setup()
  eq(w.script.update({}, w.state, 0), "base result")
  eq(w.town(1).lastApplyTime, 0)
  w.restore()
end)

test("wrapper: a 30-point penalty lands with development off, and 11 points are back after 4 minutes", function()
  local w = setup()
  w.steps(120)
  w.penalty(1, 0.3)
  near(w.town(1).eventFactors.score, 0.7)
  near(w.town(1).authorityScore, 0.7)
  ok(w.logged("CHANGE Bootle: score 1.0000 -> 0.7000, authority 1.0000 -> 0.7000, reason=DemolishedTownBuilding, development=OFF"))
  eq(w.count("ScoreDecreased"), 1)
  eq(w.count("AuthorityScoreChanged"), 1)
  w.steps(240000 / STEP)
  near(w.town(1).eventFactors.score, 0.7 + 240 / 360 / 6)
  near(w.town(1).authorityScore, w.town(1).eventFactors.score)
  ok(w.logged("reason=recovery"))
  w.restore()
end)

test("wrapper: a town with development on is left to the base", function()
  local w = setup()
  local before = w.state:get().townStates[2]
  w.penalty(2, 0.3)
  w.event("Towns", "startMarketingCampaign", { entity = 2, marketingParams = { durationMs = 1 } })
  w.event("apply_command", "onPreBuildProposal", { { [2] = { impact = 0.1 } }, {}, {}, true })
  w.steps(130)
  local after = w.town(2)
  eq(after.eventFactors.score, before.eventFactors.score)
  eq(after.lastApplyTime, before.lastApplyTime)
  eq(w.logged("CHANGE Helston"), nil)
  eq(#w.sent, 0)
  w.restore()
end)

test("wrapper: the time a town was not handled gives no recovery", function()
  local w = setup()
  w.state.value.townStates[1].eventFactors.score = 0.4
  w.time.gameTime = 3600000
  w.steps(120)
  eq(w.town(1).eventFactors.score, 0.4)
  ok(w.logged("reason=first visit, no recovery"))
  w.restore()
end)

test("wrapper: demolition, marketing and severed connections", function()
  local w = setup()
  w.steps(120)
  w.event("apply_command", "onPreBuildProposal", { { [1] = { impact = 0.25 } }, {}, {}, true })
  near(w.town(1).eventFactors.score, 0.75)
  ok(w.logged("reason=building or demolition"))
  w.event("Towns", "startMarketingCampaign", { entity = 1, marketingParams = { durationMs = 1e9 } })
  w.steps(120)
  near(w.town(1).eventFactors.score, 0.75 + 24 / 120 / 6)
  w.severed = { 7 }
  local before = w.town(1).eventFactors.score
  w.steps(120)
  near(w.town(1).eventFactors.score, before + 24 / 120 / 6 - 24 / 360 / 3)
  w.restore()
end)

test("wrapper: another rating reaches the authority score", function()
  local w = setup()
  w.noise = 0.6
  w.steps(120)
  eq(w.town(1).authorityScore, 0.6)
  eq(w.town(1).eventFactors.score, 1)
  w.restore()
end)

test("wrapper: every event reaches the base and its result is passed on", function()
  local w = setup()
  eq(w.event("SimPersonSystem", "OnModifyPathfinding", {}), "base result")
  eq(w.event("", "handleLegacy", nil), "base result")
  eq(w.baseCalls[2], "/handleLegacy")
  w.restore()
end)
