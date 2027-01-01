-- ENGINE: wraps the base TownHudIcon recipe and adds an RCI demand bar graph (one coloured bar per land use) under it.
-- Styles: town_label.css.lua.
-- The only file in this mod that touches engine globals.
local react = ug_require "::/gui/main/react.lua" as React
local builtin = ug_require "::/gui/main/builtin.lua" as Builtin
local engine_react_util = ug_require "::/gui/main/engine_react_util.tl" as EngineReactUtil
local town_hud_react_util = ug_require "::/gui/main/town_hud_react_util.tl" as TownHudReactUtil
local config = ug_require "trexarming_urban_development::/urban_development/config.tl" as TownRciConfig
local demand = ug_require "trexarming_urban_development::/urban_development/demand.tl" as TownRciDemand
local bars = ug_require "trexarming_urban_development::/urban_development/bars.tl" as TownRciBars
local label_layout = ug_require "trexarming_urban_development::/urban_development/label_layout.tl" as TownRciLabelLayout

local function readDemandUncached(entity : Engine.Entity) : TownRciDemand.Result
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

-- The last result per town. Only a cache: a fresh table every read would re-render the label every refresh, so the
-- previous table is kept while bars.sameView says nothing visible changed.
local lastResult : {Engine.Entity : TownRciDemand.Result} = {}

local function readDemand(entity : Engine.Entity) : TownRciDemand.Result
  local fresh = readDemandUncached(entity)
  local previous = lastResult[entity]
  if previous ~= nil and bars.sameView(previous, fresh) then return previous end
  lastResult[entity] = fresh
  return fresh
end

-- The label only has its growth bar (and so its full height) while the town's development is on.
local function isDevelopmentActive(entity : Engine.Entity) : boolean
  local ok, active = pcall(function() : boolean
    local town = api.engine.getComponent(entity, api.type.ComponentType.TOWN) as Engine.Component.Town
    return town == nil or town.developmentActive
  end)
  return not ok or active
end

local TownRciHudIcon = react.RegisterRecipe("TownRciHudIcon", function(params : Builtin.HudIconParam, showGrowth : boolean, showCargo : boolean) : TreeNodeId
  -- The game's declarations have no CallOriginalRecipe overload for a recipe with three parameters.
  local original = ((react as table).CallOriginalRecipe as function(Recipe3<Builtin.HudIconParam, boolean, boolean>, Builtin.HudIconParam, boolean, boolean) : TreeNodeId)(
    town_hud_react_util.TownHudIcon, params, showGrowth, showCargo)
  local state = engine_react_util.useStepStateTimer(function() : TownRciDemand.Result return readDemand(params.entity) end, config.REFRESH_SECONDS)
  -- Its own state, so a change in development re-renders the tab even when the demand is unchanged. Called before any
  -- early return so the hook order stays fixed.
  local development = engine_react_util.useStepStateTimer(function() : boolean return isDevelopmentActive(params.entity) end, config.REFRESH_SECONDS)
  local current = state:old()
  if current == nil then return builtin.BoxLayout{ child = original } end

  react.setMouseTransparent(true)
  -- One column per land use, made of 2 * STEPS + 1 rows of the same fixed size (bars.cells): STEPS above the line, the
  -- line, STEPS below. Every column has the same rows at the same sizes whatever the value; a filled cell only gets a
  -- colour class (town_label.css.lua), so the line is at one height in all columns and nothing is resized. Every row is
  -- three pieces side by side: a left piece, the bar-wide middle, a right piece of the same size as the left. The line's
  -- overhang is those two pieces, so it is equal on both sides at any UI scale; no centring is involved.
  local function piece(class : string) : TreeNodeId
    return builtin.Component{ meta = { class = class } }
  end
  local columns : {TreeNodeId} = {}
  local steps = bars.allSteps(current.target, current.built)
  for landUse, n in ipairs(steps) do
    local key = demand.LAND_USES[landUse]:lower()
    local children : {TreeNodeId} = {}
    for _, kind in ipairs(bars.cells(n)) do
      local left, middle, right = "rci-pad", "rci-cell", "rci-pad"
      if kind == "axis" then
        local color = "rci-axis-" .. key
        left, middle, right = "rci-axis, rci-axis-stub, " .. color, "rci-axis, rci-axis-mid, " .. color, "rci-axis, rci-axis-stub, " .. color
      elseif kind == "on" then
        middle = "rci-cell, rci-on-" .. key
      end
      children[#children + 1] = builtin.BoxLayout{
        orientation = builtin.type.Orientation.Horizontal,
        children = { piece(left), piece(middle), piece(right) },
        meta = { class = "rci-cell-row" },
      }
    end
    columns[landUse] = builtin.BoxLayout{
      orientation = builtin.type.Orientation.Vertical,
      children = children,
      meta = { class = "rci-bar" },
    }
  end
  local tooltip = bars.tooltip(current.target, current.built, demand.LAND_USES, current.other)
  local suffix = "rci-" .. label_layout.suffix(development:old())
  -- The bars sit in their own container (a "tab") that hangs from the label's bottom edge.
  return builtin.BoxLayout{
    orientation = builtin.type.Orientation.Vertical,
    children = {
      original,
      builtin.Component{
        layout = builtin.BoxLayout{
          orientation = builtin.type.Orientation.Vertical,
          children = {
            builtin.Component{ meta = { class = "rci-tab-spacer, " .. suffix } },
            builtin.BoxLayout{
              orientation = builtin.type.Orientation.Horizontal,
              children = columns,
              meta = { class = "rci-row" },
            },
          },
        },
        meta = { class = "rci-tab", tooltip = tooltip },
      },
    },
    meta = { class = "rci-wrapper, " .. suffix },
  }
end)

-- A .script.tl file returns its module table directly; town_label.res.lua names doReplace as the entry point.
return {
  doReplace = function(replacementApi : ReactReplacementApi)
    replacementApi.ReplaceRecipe(town_hud_react_util.TownHudIcon, TownRciHudIcon)
  end,
}
