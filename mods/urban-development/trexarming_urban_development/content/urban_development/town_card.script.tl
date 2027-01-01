-- ENGINE: the town window's level card for the towns whose growth the mod controls. Their development is off, so the
-- base card says "Town Development Inactive" and hides the level progress bar. For those towns this shows the bar and
-- says the mod manages the growth; every other town gets the base card. Styles: town_card.css.lua.
-- The base's level widget is local to its file, so TownLevelWidget here is a COPY of the one in gui/entity_window/town/
-- town_eow.script.tl (zip gui.zip) without the inactive state; tests/vanilla_match_spec.lua checks the lines it copies.
local react = ug_require "::/gui/main/react.lua" as React
local builtin = ug_require "::/gui/main/builtin.lua" as Builtin
local engine_react_util = ug_require "::/gui/main/engine_react_util.tl" as EngineReactUtil
local content_card = ug_require "::/gui/main/content_card.tl" as ContentCard
local town_eow = ug_require "::/gui/entity_window/town/town_eow.script.tl" as TownEow
local lang_util = ug_require "::/scripts/lang_util.tl" as LangUtil
local town_util = ug_require "::/game_mechanics/towns/town_util.tl" as TownUtil
local town_cargo_util = ug_require "::/game_mechanics/towns/town_cargo_util.tl" as TownCargoUtil
local town_react_util = ug_require "::/game_mechanics/towns/town_react_util.tl" as TownReactUtil

local GROWTH_SCRIPT <const> = "trexarming_urban_development::/urban_development/town_growth.gs"
local PARALLEL <const> = "::/game_mechanics/towns/town_util_parallel.script@town_util_parallel."
local REFRESH_SECONDS <const> = 2
local MANAGED_TEXT <const> = "Growth Managed by Urban Development"

local record WidgetParams
  entityId : Engine.Entity
end

-- Whether the mod controls this town: development is off and the growth script has the town in its list. A town the
-- player switched off while the mod's control is off is not in the list.
local function isManaged(e : Engine.Entity) : boolean
  if not api.engine.entityExists(e) then return false end
  local town = api.engine.getComponent(e, api.type.ComponentType.TOWN) as Engine.Component.Town
  if town == nil or town.developmentActive then return false end
  local entity = api.engine.system.gameScriptSystem.getEntityForGameScript(GROWTH_SCRIPT)
  local comp = api.engine.getComponent(entity, api.type.ComponentType.GAME_SCRIPT) as Engine.Component.GameScript<TownControlState>
  if comp.state_native then return comp.state_native:findPath({"towns", e}) ~= nil end
  return comp.state ~= nil and comp.state.towns ~= nil and comp.state.towns[e] ~= nil
end

local TownLevelWidget = react.RegisterRecipe("UrbanDevelopmentTownLevelWidget", function(params : WidgetParams) : TreeNodeId
  local stepState = engine_react_util.useStepStateParallelSimple(PARALLEL .. "getTownLevelWidgetState", params.entityId) as ReactStateT<TownUtilParallel.TownLevelWidgetState>
  local level, fraction = town_cargo_util.getLevelAndFraction(stepState:old().experience)
  local growthStats = engine_react_util.useStepStateParallelSimple(PARALLEL .. "getTownCapacityUsages", params.entityId) as ReactStateT<TownUtilParallel.TownCapacityUsages>
  local growthLevel = stepState:old().growthLevel
  local growthIconPath = (growthLevel == "Mediocre" or growthLevel == "Good") and "::/gui/entity_window/icons/prio_high.tga"
    or (growthLevel == "VeryGood" or growthLevel == "Excellent") and "::/gui/entity_window/icons/prio_very_high.tga"
    or nil

  return builtin.BoxLayout{
    orientation = builtin.type.Orientation.Horizontal,
    children = {
      builtin.Component{
        layout = builtin.BoxLayout{
          orientation = builtin.type.Orientation.Vertical,
          children = {
            builtin.Component{
              layout = builtin.BoxLayout{
                orientation = builtin.type.Orientation.Horizontal,
                children = {
                  builtin.TextView{ meta = { class = "font-scale-title-2, townLevel" }, text = town_util.level2name(level) },
                  builtin.Component{ meta = { class = "horizontal-spacer" } },
                  builtin.ImageView{
                    meta = { class = "townPopulationIcon", tooltip = _("Current Population") },
                    path = "::/gui/entity_window/icons/symbol_person_multiple.tga",
                  },
                  builtin.TextView{
                    meta = { class = "font-scale-title-1, townPopulation" },
                    text = tostring(growthStats:old().residential.capacity),
                  },
                  growthIconPath and builtin.ImageView{ meta = { class = " growth-state-icon" }, path = growthIconPath } or nil,
                },
              },
            },
            builtin.ProgressBar{
              meta = {
                tooltip = lang_util.format(_("{percentage} Towards {nextTownLevelName}"), {
                  percentage = api.util.toStringPercent(fraction),
                  nextTownLevelName = town_util.level2name(level + 1),
                }),
                class = "font-scale-annotation",
              },
              value = fraction,
            },
            builtin.TextView{ meta = { class = "font-scale-body" }, text = MANAGED_TEXT },
          },
        },
      },
    },
  }
end)

local TownLevelPlugin = react.RegisterRecipe("UrbanDevelopmentTownLevelPlugin", function(params : TownEow.TownWidgetPluginParams) : TreeNodeId
  local managed = engine_react_util.useStepStateTimer(function() : boolean return isManaged(params.entityId) end, REFRESH_SECONDS)
  if not managed:old() then
    return builtin.BoxLayout{ child = react.CallOriginalRecipe(town_eow.TownLevelPlugin, params) }
  end
  local cardKey = tostring(react.getCurrentRecipeId())
  return builtin.BoxLayout{
    child = content_card.ContentCard{
      initialCalloutTextPermanent = "",
      recipeAndParamPermanent = content_card.makeRecipeAndParam(TownLevelWidget, { entityId = params.entityId }),
      recipeAndParamCollapsible = content_card.makeRecipeAndParam(town_react_util.TownPopulationWidget, { entity = params.entityId }),
      setCollapsibleExpanded = function(v : boolean) params.setCollapsibleExpanded(cardKey, v) end,
      collapsibleExpanded = params.getCollapsibleExpanded(cardKey),
      gameCtx = params.gameCtx,
      showOnRightSide = params.showCalloutOnRightSide,
    },
  }
end)

return {
  doReplace = function(replacementApi : ReactReplacementApi)
    replacementApi.ReplaceRecipe(town_eow.TownLevelPlugin, TownLevelPlugin)
  end,
}
