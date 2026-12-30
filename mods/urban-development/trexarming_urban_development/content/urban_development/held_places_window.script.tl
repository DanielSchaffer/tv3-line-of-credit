-- ENGINE: a test aid for the density rule. A button in the mod button area (top left) opens a window with the places held
-- back in one town; a click on a place moves the camera there. It only reads the growth script's state (held_places.tl).
-- Styles: held_places_window.css.lua.
local react = ug_require "::/gui/main/react.lua" as React
local builtin = ug_require "::/gui/main/builtin.lua" as Builtin
local engine_react_util = ug_require "::/gui/main/engine_react_util.tl" as EngineReactUtil
local main_mod_button_area = ug_require "::/gui/main/main_mod_button_area.tl" as MainModButtonArea
local game_react_globals = ug_require "::/gui/main/game_react_globals.tl" as GameReactGlobals
local density = ug_require "trexarming_urban_development::/urban_development/density.tl" as TownDensity
local held = ug_require "trexarming_urban_development::/urban_development/held_places.tl" as TownHeldPlaces

local GROWTH_SCRIPT <const> = "trexarming_urban_development::/urban_development/town_growth.gs"
local REFRESH_SECONDS <const> = 2
local CAMERA_METRES <const> = 300
local ANY_NEED <const> = "any"

local record WindowParams
  onClose : function()
end

-- The saved string of held-back places per town.
local function readPlaces() : {Engine.Entity : string}
  local entity = api.engine.system.gameScriptSystem.getEntityForGameScript(GROWTH_SCRIPT)
  local comp = api.engine.getComponent(entity, api.type.ComponentType.GAME_SCRIPT) as Engine.Component.GameScript<TownControlState>
  local towns : {Engine.Entity : TownControlEntry} = nil
  if comp and comp.state_native then
    local found = comp.state_native:findPath({"towns"}) as NativeLuaTable
    towns = found and found:asTable() as {Engine.Entity : TownControlEntry}
  elseif comp and comp.state then
    towns = comp.state.towns
  end
  local out : {Engine.Entity : string} = {}
  for e, entry in pairs(towns or {}) do
    if entry.heldPlaces ~= nil and entry.heldPlaces ~= "" then out[e] = entry.heldPlaces end
  end
  return out
end

local function label(text : string) : TreeNodeId
  return builtin.TextView{ meta = { class = "font-scale-body" }, text = text }
end

local function item(value : string, text : string) : TreeNodeId
  return builtin.ComboBoxItem{ value = value, content = label(text) }
end

local HeldPlacesContent = react.RegisterRecipe("UrbanDevelopmentHeldPlaces", function() : TreeNodeId
  local places = engine_react_util.useStepStateTimer(readPlaces, REFRESH_SECONDS)
  local townState = react.useState("") as ReactStateT<string>
  local needState = react.useState("stop") as ReactStateT<string>
  local need = needState:old() == ANY_NEED and "" or needState:old()

  local names : {Engine.Entity : string} = {}
  local towns : {Engine.Entity} = {}
  for e, _ in pairs(places:old()) do
    towns[#towns + 1] = e
    names[e] = api.engine.util.getEntityName(e)
  end
  if #towns == 0 then
    return builtin.BoxLayout{ children = { label("No held-back places recorded yet. Let the game run for a while with the town growth control on.") } }
  end
  table.sort(towns, function(a : Engine.Entity, b : Engine.Entity) : boolean return names[a] < names[b] end)

  local chosen = towns[1]
  local townItems : {TreeNodeId} = {}
  for i, e in ipairs(towns) do
    if tostring(e) == townState:old() then chosen = e end
    townItems[i] = item(tostring(e), string.format("%s (%d)", names[e], #held.lacking(held.decode(places:old()[e]), need)))
  end
  local needItems : {TreeNodeId} = { item(ANY_NEED, "missing anything") }
  for _, name in ipairs(density.NEED_NAMES) do needItems[#needItems + 1] = item(name, "missing " .. name) end

  local rows : {TreeNodeId} = {}
  for i, p in ipairs(held.lacking(held.decode(places:old()[chosen]), need)) do
    rows[i] = builtin.Button{
      content = label(string.format("%s, missing %s (%.0f,%.0f)", density.TYPE_NAMES[p.type] or "any", table.concat(p.missing, " + "), p.x, p.y)),
      onClick = function() api.gui.camera.setManualCamera(api.type.Vec2f.new(p.x, p.y), CAMERA_METRES) end,
    }
  end
  if #rows == 0 then rows[1] = label("None in this town.") end

  return builtin.BoxLayout{
    orientation = builtin.type.Orientation.Vertical,
    children = {
      builtin.ComboBox{ value = tostring(chosen), items = townItems, onValueChange = function(v : integer | number | string) townState:set(tostring(v)) end },
      builtin.ComboBox{ value = needState:old(), items = needItems, onValueChange = function(v : integer | number | string) needState:set(tostring(v)) end },
      builtin.ScrollArea{
        horizontalPolicy = builtin.type.ScrollBarPolicy.AlwaysOff,
        verticalPolicy = builtin.type.ScrollBarPolicy.AsNeeded,
        content = builtin.Component{ layout = builtin.BoxLayout{ orientation = builtin.type.Orientation.Vertical, children = rows } },
      },
    },
  }
end)

local HeldPlacesWindow = react.RegisterWrapperRecipe("UrbanDevelopmentHeldPlacesWindow", builtin.Window, function(params : WindowParams) : TreeNodeId
  return builtin.Window{
    id = "urbanDevelopmentHeldPlaces",
    title = "Held-back places",
    closable = true,
    movable = true,
    onClose = params.onClose,
    content = HeldPlacesContent(),
  }
end)

local HeldPlacesButton = react.RegisterPluginRecipe(main_mod_button_area.MainModButtonAreaExtension, "UrbanDevelopmentHeldPlacesButton", function() : TreeNodeId
  if api.gui.game.isMapEditor() then return nil end
  -- A recipe must give a layout: a bare Button here stops the whole UI from loading.
  return builtin.BoxLayout{ children = { builtin.Button{
    meta = { tooltip = "Places the density rule holds back; click one to go there" },
    content = label("Held-back places"),
    onClick = function()
      local windows = game_react_globals.getDefaultWindowApi()
      windows.addSingletonWindow(HeldPlacesWindow, { onClose = function() windows.removeAllWindows(HeldPlacesWindow) end })
      windows.moveSingletonWindowToFront(HeldPlacesWindow)
    end,
  } } }
end)

return { HeldPlacesButton = HeldPlacesButton }
