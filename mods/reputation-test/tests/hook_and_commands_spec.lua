local test, eq, ok = T.test, T.eq, T.ok
local fake = require("fake_game")
local WRAPPER = "trexarming_reputation_test::/reputation_test/towns_wrapper.script"

local function desc(name) return { updateScript = { fileName = name .. "@update" }, handleEventScript = { fileName = name .. "@handleEvent" } } end

test("hook: town.gs is pointed at the wrapper, every other game script is returned unchanged", function()
  local w = fake.new()
  w.load("hook.script.tl").runFn({})
  eq(w.modifierKey, "loadGameScript")
  for _, name in ipairs({ "::/game_mechanics/towns/town.gs", "::/game_mechanics/towns/town.gs.lua" }) do
    local d = w.modifier(name, desc("towns.script"))
    eq(d.updateScript.fileName, WRAPPER .. "@update")
    eq(d.handleEventScript.fileName, WRAPPER .. "@handleEvent")
  end
  ok(w.logged("REDIRECTED, was update=towns.script@update handleEvent=towns.script@handleEvent"))
  eq(w.modifier("::/game_mechanics/towns/town_cargo.gs", desc("town_growth.script")).updateScript.fileName, "town_growth.script@update")
  ok(w.logged("town_cargo.gs: left alone"))
  local other = {}
  eq(w.modifier("::/x.gs", other), other)
  w.restore()
end)

local function setup()
  local w = fake.new()
  w.commands, w.own = w.load("commands.script.tl"), fake.gameState()
  function w.step(ms) w.time.gameTime = w.time.gameTime + ms; w.commands.update({}, w.own, ms) end
  function w.ask(name, param) w.commands.handleEvent({}, w.own, "", "ReputationTest", name, param) end
  w.step(200)
  return w
end

test("commands: a penalty is the game's own event, 30 points unless told otherwise", function()
  local w = setup()
  eq(#w.own.subscribed, 2)
  w.ask("ReputationTest_Penalty", { town = "Bootle" })
  eq(w.sent[1].id .. "/" .. w.sent[1].name, "Towns/decreaseReputation")
  eq(w.sent[1].param.townEntity, 1); eq(w.sent[1].param.amount, -0.3)
  w.ask("ReputationTest_Penalty", { town = "Bootle", amount = 0.1 })
  eq(w.sent[2].param.amount, -0.1)
  w.ask("ReputationTest_Penalty", { town = "Nowhere" })
  ok(w.logged("NO TOWN named Nowhere"))
  eq(#w.sent, 2)
  w.restore()
end)

test("commands: the native write happens only when asked, and is read back twice", function()
  local w = setup()
  for _ = 1, 500 do w.step(200) end
  eq(w.logged("NATIVE"), nil)
  eq(w.town(1).eventFactors.score, 1)
  w.ask("ReputationTest_NativeWrite", { town = "Bootle" })
  ok(w.logged("NATIVE before: Bootle score=1.0000"))
  w.step(200)
  ok(w.logged("NATIVE read 1 of 2 (wrote 0.5000): Bootle score=0.5000 authority=1.0000 development=OFF"))
  w.step(200)
  eq(w.logged("NATIVE read 2"), nil)
  w.step(30000)
  ok(w.logged("NATIVE read 2 of 2"))
  eq(next(w.own.value), nil)
  w.restore()
end)
