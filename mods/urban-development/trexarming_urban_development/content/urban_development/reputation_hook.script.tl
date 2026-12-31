-- ENGINE: at load, points the base towns game script (town.gs) at town_reputation.script, which runs the base functions and
-- adds reputation for the towns under growth control. If another mod points town.gs elsewhere, one of the two wins.
local SCRIPT <const> = "trexarming_urban_development::/urban_development/town_reputation.script"
local M : TownReputationHook = {}

M.runFn = function(_captureParams : any)
  addModifier("loadGameScript", function(fileName : string, data : TownReputationHook.GameScriptDesc) : TownReputationHook.GameScriptDesc
    if fileName:find("game_mechanics/towns/town%.gs") then
      data.updateScript.fileName = SCRIPT .. "@update"
      data.handleEventScript.fileName = SCRIPT .. "@handleEvent"
    end
    return data
  end)
end

return M
