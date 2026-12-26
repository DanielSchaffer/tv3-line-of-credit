-- ENGINE: wraps the base TownHudIcon recipe and adds an RCI demand row under it.
-- The only file in this mod that touches engine globals.
local react = ug_require "::/gui/main/react.lua"
local builtin = ug_require "::/gui/main/builtin.lua"
local engine_react_util = ug_require "::/gui/main/engine_react_util.tl"
local town_hud_react_util = ug_require "::/gui/main/town_hud_react_util.tl"
local config = ug_require "danielschaffer_town_rci::/town_rci/config.lua"
local demand = ug_require "danielschaffer_town_rci::/town_rci/demand.lua"

local function readDemand(entity)
  local ok, result = pcall(function()
    local util = api.engine.util.town
    local target
    if config.TARGET_MODE == "unweighted" then
      target = util.computeUnweightedTargetTownBuildingCapacityPerType(entity)
    else
      target = util.computeWeightedTargetTownBuildingCapacityPerType(entity)
    end
    return demand.demand(target, util.computeActualTownBuildingCapacityPerType(entity))
  end)
  if ok then return result end
  return nil
end

local TownRciHudIcon = react.RegisterRecipe("TownRciHudIcon", function(params, showGrowth, showCargo)
  local original = react.CallOriginalRecipe(town_hud_react_util.TownHudIcon, params, showGrowth, showCargo)
  local state = engine_react_util.useStepStateTimer(function() return readDemand(params.entity) end, config.REFRESH_SECONDS)
  local current = state:old()
  if current == nil then return original end

  react.setMouseTransparent(true)
  return builtin.BoxLayout{
    orientation = builtin.type.Orientation.Vertical,
    children = {
      original,
      builtin.HudIconChildConfig{
        selectorSupport = true,
        item = builtin.TextView{
          text = demand.format(current),
          meta = { class = "font-scale-annotation" },
        },
      },
    },
  }
end)

-- A .script.lua file is a data() file: the engine calls data() and uses the returned table as the module.
function data()
  return {
    doReplace = function(replacementApi)
      replacementApi.ReplaceRecipe(town_hud_react_util.TownHudIcon, TownRciHudIcon)
    end,
  }
end
