-- ENGINE: wraps the base TownHudIcon recipe and adds an RCI demand row (one coloured pill per land use) under it.
-- Styles: town_label.css.lua.
-- The only file in this mod that touches engine globals.
local react = ug_require "::/gui/main/react.lua" as React
local builtin = ug_require "::/gui/main/builtin.lua" as Builtin
local engine_react_util = ug_require "::/gui/main/engine_react_util.tl" as EngineReactUtil
local town_hud_react_util = ug_require "::/gui/main/town_hud_react_util.tl" as TownHudReactUtil
local config = ug_require "danielschaffer_town_rci::/town_rci/config.tl" as TownRciConfig
local demand = ug_require "danielschaffer_town_rci::/town_rci/demand.tl" as TownRciDemand

local function readDemand(entity : Engine.Entity) : TownRciDemand.Result
  local ok, result = pcall(function() : TownRciDemand.Result
    local util = api.engine.util.town
    local built = util.computeActualTownBuildingCapacityPerType(entity)
    return demand.select(config.TARGET_MODE, config.DEBUG_COMPARE, built,
      function() : {{integer}} return util.computeWeightedTargetTownBuildingCapacityPerType(entity) end,
      function() : {{integer}} return util.computeUnweightedTargetTownBuildingCapacityPerType(entity) end)
  end)
  if ok then return result as TownRciDemand.Result end
  return nil
end

local TownRciHudIcon = react.RegisterRecipe("TownRciHudIcon", function(params : Builtin.HudIconParam, showGrowth : boolean, showCargo : boolean) : TreeNodeId
  -- The game's declarations have no CallOriginalRecipe overload for a recipe with three parameters.
  local original = ((react as table).CallOriginalRecipe as function(Recipe3<Builtin.HudIconParam, boolean, boolean>, Builtin.HudIconParam, boolean, boolean) : TreeNodeId)(
    town_hud_react_util.TownHudIcon, params, showGrowth, showCargo)
  local state = engine_react_util.useStepStateTimer(function() : TownRciDemand.Result return readDemand(params.entity) end, config.REFRESH_SECONDS)
  local current = state:old()
  if current == nil then return original end

  react.setMouseTransparent(true)
  local pills : {TreeNodeId} = {}
  for landUse, text in ipairs(demand.texts(current.main, current.other)) do
    pills[landUse] = builtin.TextView{
      text = text,
      meta = { class = "rci-pill, rci-pill-" .. demand.LAND_USES[landUse]:lower() .. (config.DEBUG_COMPARE and ", rci-pill-wide" or "") },
    }
  end
  -- Pills sit in their own container (a "tab") that hangs from the label's bottom edge.
  return builtin.BoxLayout{
    orientation = builtin.type.Orientation.Vertical,
    children = {
      original,
      builtin.Component{
        layout = builtin.BoxLayout{
          orientation = builtin.type.Orientation.Vertical,
          children = {
            builtin.Component{ meta = { class = "rci-tab-spacer" } },
            builtin.BoxLayout{
              orientation = builtin.type.Orientation.Horizontal,
              children = pills,
              meta = { class = "rci-row" },
            },
          },
        },
        meta = { class = "rci-tab" },
      },
    },
    meta = { class = "rci-wrapper" },
  }
end)

-- A .script.tl file returns its module table directly; town_label.res.lua names doReplace as the entry point.
return {
  doReplace = function(replacementApi : ReactReplacementApi)
    replacementApi.ReplaceRecipe(town_hud_react_util.TownHudIcon, TownRciHudIcon)
  end,
}
