-- ENGINE: wraps the base TownHudIcon recipe and adds an RCI demand row (one coloured pill per land use) under it.
-- Styles: town_label.css.lua.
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
    local built = util.computeActualTownBuildingCapacityPerType(entity)
    local weighted = demand.demand(util.computeWeightedTargetTownBuildingCapacityPerType(entity), built)
    local unweighted = demand.demand(util.computeUnweightedTargetTownBuildingCapacityPerType(entity), built)
    if config.TARGET_MODE == "unweighted" then
      return { main = unweighted, other = weighted }
    end
    return { main = weighted, other = unweighted }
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
  local pills = {}
  for landUse, text in ipairs(demand.texts(current.main, config.DEBUG_COMPARE and current.other or nil)) do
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

-- A .script.lua file is a data() file: the engine calls data() and uses the returned table as the module.
function data()
  return {
    doReplace = function(replacementApi)
      replacementApi.ReplaceRecipe(town_hud_react_util.TownHudIcon, TownRciHudIcon)
    end,
  }
end
