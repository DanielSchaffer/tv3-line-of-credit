-- ENGINE: wraps the base TownHudIcon recipe and adds an RCI demand bar graph (one coloured bar per land use) under it.
-- Styles: town_label.css.lua.
-- The only file in this mod that touches engine globals.
local react = ug_require "::/gui/main/react.lua" as React
local builtin = ug_require "::/gui/main/builtin.lua" as Builtin
local engine_react_util = ug_require "::/gui/main/engine_react_util.tl" as EngineReactUtil
local town_hud_react_util = ug_require "::/gui/main/town_hud_react_util.tl" as TownHudReactUtil
local config = ug_require "danielschaffer_town_rci::/town_rci/config.tl" as TownRciConfig
local demand = ug_require "danielschaffer_town_rci::/town_rci/demand.tl" as TownRciDemand
local bars = ug_require "danielschaffer_town_rci::/town_rci/bars.tl" as TownRciBars
local label_layout = ug_require "danielschaffer_town_rci::/town_rci/label_layout.tl" as TownRciLabelLayout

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
  if current == nil then return original end

  react.setMouseTransparent(true)
  -- One column per land use: [gap][fill up] line [fill down][gap], so every column has the same height and the line sits
  -- at the same place. Heights are style classes per step (town_label.css.lua); zero-height parts are left out.
  local columns : {TreeNodeId} = {}
  local steps = bars.allSteps(current.target, current.built)
  for landUse, n in ipairs(steps) do
    local key = demand.LAND_USES[landUse]:lower()
    local parts = bars.split(n)
    local up, down = parts[1], parts[2]
    local children : {TreeNodeId} = {}
    if bars.STEPS - up > 0 then children[#children + 1] = builtin.Component{ meta = { class = "rci-gap, rci-h" .. tostring(bars.STEPS - up) } } end
    if up > 0 then children[#children + 1] = builtin.Component{ meta = { class = "rci-fill, rci-fill-" .. key .. ", rci-h" .. tostring(up) } } end
    children[#children + 1] = builtin.Component{ meta = { class = "rci-axis, rci-axis-" .. key } }
    if down > 0 then children[#children + 1] = builtin.Component{ meta = { class = "rci-fill, rci-fill-" .. key .. ", rci-h" .. tostring(down) } } end
    if bars.STEPS - down > 0 then children[#children + 1] = builtin.Component{ meta = { class = "rci-gap, rci-h" .. tostring(bars.STEPS - down) } } end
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
