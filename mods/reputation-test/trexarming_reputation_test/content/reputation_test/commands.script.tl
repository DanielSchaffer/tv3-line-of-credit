-- ENGINE: the test's two console commands, apart from the wrapper so that they work when the hook does not. Nothing runs by itself.
--   api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd("", "ReputationTest", "ReputationTest_Penalty", { town = "Helston" }))
--     sends the game's own reputation event: a penalty of 30 points, or of `amount` (0..1).
--   api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd("", "ReputationTest", "ReputationTest_NativeWrite", { town = "Bootle" }))
--     UNSUPPORTED: writes score 0.5, or `score`, straight into the towns script's saved state and reads it back on the next update.
local town_util = ug_require "::/game_mechanics/towns/town_util.tl" as TownUtil

local READ_AGAIN_MS <const> = 30000        -- past the next regular visit to the town (every 24 s)

local function say(text : string, ...: any)
  print("REPTEST " .. string.format(text, ...))
end

local function findTown(name : string) : Engine.Entity
  local found : Engine.Entity = nil
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    if api.engine.util.getEntityName(e) == name then found = e end
  end, api.type.ComponentType.TOWN)
  return found
end

local function now() : integer
  return (api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME) as Engine.Component.GameTime).gameTime
end

local function describe(e : Engine.Entity) : string
  local town = api.engine.getComponent(e, api.type.ComponentType.TOWN) as Engine.Component.Town
  local t = town_util.externalGetTownState(e) as TownState
  return string.format("%s score=%.4f authority=%.4f development=%s", api.engine.util.getEntityName(e), t.eventFactors.score,
    t.authorityScore, town.developmentActive and "ON" or "OFF")
end

local function nativeWrite(state : GameScriptState<ReputationTestState>, e : Engine.Entity, score : number)
  say("NATIVE before: %s, writing score %.4f", describe(e), score)
  local towns = town_util.externalGetTownsStateNative()
  local index = (towns:find("townEntity2index") as NativeLuaTable):find(e as integer)
  local factors = towns:findPath({ "townStates", index, "eventFactors" }) as NativeLuaTable
  state:set({ readBack = { town = e as integer, score = score, reads = 0, nextMs = 0 } })
  factors:insert("score", score)
  say("NATIVE write returned without an error")
end

local M : GameScript<ReputationTestState> = {}

M.update = function(_userParams : table, state : GameScriptState<ReputationTestState>, _dt : number) : any
  if not state:hasEventSubscriptions() then
    state:subscribeToEvent("ReputationTest_Penalty")
    state:subscribeToEvent("ReputationTest_NativeWrite")
  end
  local r = state:get().readBack
  if r == nil or now() < r.nextMs then return end
  r.reads = r.reads + 1
  say("NATIVE read %d of 2 (wrote %.4f): %s", r.reads, r.score, describe(r.town as Engine.Entity))
  if r.reads == 2 then
    state:set({})
  else
    r.nextMs = now() + READ_AGAIN_MS
    state:set({ readBack = r })
  end
end

M.handleEvent = function(_userParams : table, state : GameScriptState<ReputationTestState>, _src : string, id : string, name : string, param : any) : any
  if id ~= "ReputationTest" then return end
  local p = param as ReputationTestState.Request
  local e = findTown(p.town)
  if e == nil then
    say("NO TOWN named %s", tostring(p.town))
  elseif name == "ReputationTest_Penalty" then
    local amount = p.amount or 0.3
    say("PENALTY of %.2f sent to %s", amount, describe(e))
    api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd("", "Towns", "decreaseReputation",
      { townEntity = e, amount = -amount, reason = "DemolishedTownBuilding" }))
  elseif name == "ReputationTest_NativeWrite" then
    nativeWrite(state, e, p.score or 0.5)
  end
end

return M
