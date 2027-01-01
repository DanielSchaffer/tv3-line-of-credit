-- Specs for the reputation of towns under growth control: town_reputation.script.tl and its load hook.
local test, eq, ok = T.test, T.eq, T.ok
local fake = require("fake_game")
local SCRIPT = "urban_development/town_reputation.script.tl"

local function near(actual, expected) ok(math.abs(actual - expected) < 1e-6, "expected " .. expected .. ", got " .. tostring(actual)) end

-- Town 1 is under growth control, town 2 has its own development, town 3 has development off but is not the growth
-- control's. `newGame`: neither the growth control nor the base has saved anything.
local function scenario(name, fn, newGame)
  fake.case("reputation: " .. name, function(g)
    for e = 1, 3 do g:addTown(e, { active = e == 2 }) end
    local w = { g = g, growth = newGame and {} or { towns = { [1] = { confirmedOff = true } } } }
    g:addSavedScript("trexarming_urban_development::/urban_development/town_growth.gs", function() return w.growth end)
    if not newGame then
      for _, t in ipairs(g.townsState.value.townStates) do t.lastApplyTime, t.deliveryRating = 0, "Good" end
    end
    local s = g:start(SCRIPT, not newGame and g.townsState or nil)
    w.script = s
    function w.steps(n) for _ = 1, n do eq(s:step(200, 200), "base result") end end
    function w.event(id, name_, param) return s:event(id, name_, param) end
    function w.town(e) return s.state.value.townStates[s.state.value.townEntity2index[e]] end
    fn(w, g)
  end)
end

local function penalty(w, e, amount)
  w.event("Towns", "decreaseReputation", { townEntity = e, amount = -amount, reason = "DemolishedTownBuilding" })
end

scenario("a penalty lands with development off and recovers over time", function(w, g)
  w.steps(120)
  penalty(w, 1, 0.3)
  near(w.town(1).eventFactors.score, 0.7)
  near(w.town(1).authorityScore, 0.7)
  eq(#g:sentOf("ScoreDecreased"), 1)
  w.steps(1200)
  near(w.town(1).eventFactors.score, 0.7 + 240 / 360 / 6)
  near(w.town(1).authorityScore, w.town(1).eventFactors.score)
end)

scenario("towns not under growth control are left to the base", function(w, g)
  for _, e in ipairs({ 2, 3 }) do
    penalty(w, e, 0.3)
    w.event("Towns", "startMarketingCampaign", { entity = e, marketingParams = { durationMs = 1 } })
    w.event("apply_command", "onPreBuildProposal", { { [e] = { impact = 0.1 } }, {}, {}, true })
  end
  w.steps(130)
  for _, e in ipairs({ 2, 3 }) do
    eq(w.town(e).eventFactors.score, 1)
    eq(w.town(e).lastApplyTime, 0)
  end
  eq(#g.sent, 0)
end)

scenario("with the growth control off no town is handled", function(w, g)
  w.growth.towns, g.entities[1].TOWN.developmentActive = {}, true
  penalty(w, 1, 0.3)
  w.steps(130)
  eq(w.town(1).eventFactors.score, 1)
  eq(w.town(1).lastApplyTime, 0)
  eq(#g.sent, 0)
end)

scenario("the time a town was not handled gives no recovery", function(w, g)
  w.town(1).eventFactors.score = 0.4
  g.now = 3600000
  w.steps(120)
  eq(w.town(1).eventFactors.score, 0.4)
end)

scenario("demolition and interrupted connections", function(w, g)
  w.steps(120)
  w.event("apply_command", "onPreBuildProposal", { { [1] = { impact = 0.25 } }, {}, {}, true })
  near(w.town(1).eventFactors.score, 0.75)
  g.severed = { 7 }
  w.steps(120)
  near(w.town(1).eventFactors.score, 0.75 + 24 / 360 / 6 - 24 / 360 / 3)
end)

scenario("a marketing campaign speeds recovery and its end is announced once", function(w, g)
  w.steps(120)
  penalty(w, 1, 0.3)
  w.event("Towns", "startMarketingCampaign", { entity = 1, marketingParams = { durationMs = 30000 } })
  w.steps(120)
  near(w.town(1).eventFactors.score, 0.7 + 24 / 120 / 6)
  eq(#g:sentOf("Notifications"), 0)
  w.steps(360)
  local sent = g:sentOf("Notifications")
  eq(#sent, 1)
  eq(sent[1].param.params.start, false)
  eq(sent[1].param.params.totalDurationMs, 30000)
end)

scenario("a save from during a campaign that has since ended announces the end", function(w, g)
  local t = w.town(1)
  t.lastApplyTime = 24000
  t.eventFactors.marketingInitiatedTimestamp, t.eventFactors.marketingParams = 1, { durationMs = 30000 }
  g.now = 30000
  w.steps(240)
  eq(#g:sentOf("Notifications"), 1)
  eq(g:sentOf("Notifications")[1].param.params.totalDurationMs, 30000)
  eq(w.town(1).eventFactors.marketingParams, nil)
end)

scenario("the delivery rating follows the deliveries and announces a change", function(w, g)
  w.steps(120)
  eq(#g:sentOf("DeliveryRatingChanged"), 0)
  g.deliveryLevel = 5
  w.steps(240)
  eq(w.town(1).deliveryRating, "Excellent")
  eq(#g:sentOf("DeliveryRatingChanged"), 1)
end)

scenario("another rating reaches the authority score", function(w, g)
  g.noiseRating = 0.6
  w.steps(120)
  eq(w.town(1).authorityScore, 0.6)
  eq(w.town(1).eventFactors.score, 1)
end)

scenario("every event reaches the base and its result is passed on", function(w, g)
  eq(w.event("SimPersonSystem", "OnModifyPathfinding", {}), "base result")
  eq(g.baseCalls[1], "SimPersonSystem/OnModifyPathfinding")
  eq(w.script:step(0, 0), "base result")
  eq(w.town(1).lastApplyTime, 0)
end)

-- The three standard cases (AGENTS.md, Tests).
scenario("a new game runs without errors, and its towns are handled once the growth control has them", function(w)
  w.steps(130)
  eq(w.town(1).lastApplyTime, nil)
  w.growth.towns = { [1] = { confirmedOff = true } }
  w.steps(130)
  ok(w.town(1).lastApplyTime > 0)
end, true)

scenario("events before the first update only reach the base", function(w, g)
  penalty(w, 1, 0.3)
  w.event("Towns", "startMarketingCampaign", { entity = 1, marketingParams = { durationMs = 1 } })
  w.event("apply_command", "onPreBuildProposal", { { [1] = { impact = 0.1 } }, {}, {}, true })
  eq(#g.baseCalls, 3)
  eq(next(w.script.state.value), nil)
  w.steps(1)
  eq(w.town(1).eventFactors.score, 1)
end, true)

scenario("a town removed between steps does not stop the others", function(w, g)
  w.steps(120)
  g:remove(3)
  g:remove(2)
  penalty(w, 1, 0.3)
  w.steps(240)
  ok(w.town(1).eventFactors.score > 0.7)
end)

test("reputation: the hook redirects only the base towns script", function()
  local key, modifier
  local real = _G.addModifier
  _G.addModifier = function(k, fn) key, modifier = k, fn end
  local hook = LOADER.require("/urban_development/reputation_hook.script.tl")
  hook.runFn()
  _G.addModifier = real
  eq(key, "loadGameScript")
  local function desc() return { updateScript = { fileName = "towns.script@update" }, handleEventScript = { fileName = "towns.script@handleEvent" } } end
  local redirected = modifier("::/game_mechanics/towns/town.gs.lua", desc())
  eq(redirected.updateScript.fileName, "trexarming_urban_development::/urban_development/town_reputation.script@update")
  eq(redirected.handleEventScript.fileName, "trexarming_urban_development::/urban_development/town_reputation.script@handleEvent")
  eq(modifier("::/game_mechanics/towns/town_cargo.gs.lua", desc()).updateScript.fileName, "towns.script@update")
end)

test("reputation: mod.json runs the hook", function()
  local here = (arg and arg[0] and arg[0]:match("^(.*[/\\])")) or "./"
  local f = assert(io.open(here .. "../trexarming_urban_development/mod.json"))
  local json = f:read("*a"); f:close()
  ok(json:find('"trexarming_urban_development::/urban_development/reputation_hook.script@runFn"', 1, true))
end)
