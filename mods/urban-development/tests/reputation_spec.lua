-- Specs for the reputation of towns under growth control: town_reputation.script.tl and its load hook.
local test, eq, ok = T.test, T.eq, T.ok
local fake = require("reputation_fake")

local function near(actual, expected) ok(math.abs(actual - expected) < 1e-6, "expected " .. expected .. ", got " .. tostring(actual)) end

local function scenario(name, fn)
  test("reputation: " .. name, function()
    local w = fake.new()
    local passed, err = pcall(fn, w)
    w.restore()
    if not passed then error(err, 0) end
  end)
end

local function penalty(w, e, amount)
  w.event("Towns", "decreaseReputation", { townEntity = e, amount = -amount, reason = "DemolishedTownBuilding" })
end

scenario("a penalty lands with development off and recovers over time", function(w)
  w.steps(120)
  penalty(w, 1, 0.3)
  near(w.town(1).eventFactors.score, 0.7)
  near(w.town(1).authorityScore, 0.7)
  eq(#w.commands("ScoreDecreased"), 1)
  w.steps(1200)
  near(w.town(1).eventFactors.score, 0.7 + 240 / 360 / 6)
  near(w.town(1).authorityScore, w.town(1).eventFactors.score)
end)

scenario("towns not under growth control are left to the base", function(w)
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
  eq(#w.sent, 0)
end)

scenario("with the growth control off no town is handled", function(w)
  w.growth.towns, w.dev[1] = {}, true
  penalty(w, 1, 0.3)
  w.steps(130)
  eq(w.town(1).eventFactors.score, 1)
  eq(w.town(1).lastApplyTime, 0)
  eq(#w.sent, 0)
end)

scenario("the time a town was not handled gives no recovery", function(w)
  w.state.value.townStates[1].eventFactors.score = 0.4
  w.time.gameTime = 3600000
  w.steps(120)
  eq(w.town(1).eventFactors.score, 0.4)
end)

scenario("demolition and interrupted connections", function(w)
  w.steps(120)
  w.event("apply_command", "onPreBuildProposal", { { [1] = { impact = 0.25 } }, {}, {}, true })
  near(w.town(1).eventFactors.score, 0.75)
  w.severed = { 7 }
  w.steps(120)
  near(w.town(1).eventFactors.score, 0.75 + 24 / 360 / 6 - 24 / 360 / 3)
end)

scenario("a marketing campaign speeds recovery and its end is announced once", function(w)
  w.steps(120)
  penalty(w, 1, 0.3)
  w.event("Towns", "startMarketingCampaign", { entity = 1, marketingParams = { durationMs = 30000 } })
  w.steps(120)
  near(w.town(1).eventFactors.score, 0.7 + 24 / 120 / 6)
  eq(#w.commands("Notifications"), 0)
  w.steps(360)
  local sent = w.commands("Notifications")
  eq(#sent, 1)
  eq(sent[1].params.start, false)
  eq(sent[1].params.totalDurationMs, 30000)
end)

scenario("a save from during a campaign that has since ended announces the end", function(w)
  local t = w.state.value.townStates[1]
  t.lastApplyTime = 24000
  t.eventFactors.marketingInitiatedTimestamp, t.eventFactors.marketingParams = 0, { durationMs = 30000 }
  w.time.gameTime = 30000
  w.steps(240)
  eq(#w.commands("Notifications"), 1)
  eq(w.commands("Notifications")[1].params.totalDurationMs, 30000)
  eq(w.town(1).eventFactors.marketingParams, nil)
end)

scenario("the delivery rating follows the deliveries and announces a change", function(w)
  w.steps(120)
  eq(#w.commands("DeliveryRatingChanged"), 0)
  w.delivery = 5
  w.steps(240)
  eq(w.town(1).deliveryRating, "Excellent")
  eq(#w.commands("DeliveryRatingChanged"), 1)
end)

scenario("another rating reaches the authority score", function(w)
  w.noise = 0.6
  w.steps(120)
  eq(w.town(1).authorityScore, 0.6)
  eq(w.town(1).eventFactors.score, 1)
end)

scenario("every event reaches the base and its result is passed on", function(w)
  eq(w.event("SimPersonSystem", "OnModifyPathfinding", {}), "base result")
  eq(w.baseCalls[1], "SimPersonSystem/OnModifyPathfinding")
  eq(w.script.update({}, w.state, 0), "base result")
  eq(w.town(1).lastApplyTime, 0)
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
