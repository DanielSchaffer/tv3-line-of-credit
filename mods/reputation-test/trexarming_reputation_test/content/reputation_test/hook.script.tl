-- ENGINE: at load, points the base towns game script (town.gs) at towns_wrapper.script. Every game script the hook is called for
-- is logged, to show whether the game uses "loadGameScript" at all and what names it passes.
local WRAPPER <const> = "trexarming_reputation_test::/reputation_test/towns_wrapper.script"
local M : ReputationTestHook = {}

M.runFn = function(_captureParams : any)
  print("REPTEST HOOK registered")
  addModifier("loadGameScript", function(fileName : string, data : ReputationTestHook.GameScriptDesc) : ReputationTestHook.GameScriptDesc
    if fileName:find("game_mechanics/towns/town%.gs") then
      print(string.format("REPTEST HOOK called for %s: REDIRECTED, was update=%s handleEvent=%s", fileName,
        data.updateScript.fileName, data.handleEventScript.fileName))
      data.updateScript.fileName = WRAPPER .. "@update"
      data.handleEventScript.fileName = WRAPPER .. "@handleEvent"
    else
      print("REPTEST HOOK called for " .. fileName .. ": left alone")
    end
    return data
  end)
end

return M
