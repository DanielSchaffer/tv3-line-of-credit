-- Runs the real held-back places window against a fake UI: the button opens it, a click on a row moves the camera.
local test, eq = T.test, T.eq
local SCRIPT = "urban_development/held_places_window.script.tl"

local function find(node, kind, out)
  out = out or {}
  if type(node) ~= "table" then return out end
  if node.kind == kind then out[#out + 1] = node end
  for _, child in pairs(node) do find(child, kind, out) end
  return out
end

-- As the game does: a recipe gives a layout or nothing, a wrapper recipe what it wraps, and a Component's layout is a layout
-- (docs/api/gui-react-plugins.md, "What a recipe may return").
local function isLayout(node) return type(node) == "table" and node.kind:match("Layout$") ~= nil end
local function recipe(name, fn)
  return function(...)
    local node = fn(...)
    if node ~= nil and not isLayout(node) then error("Recipe child must be a layout: " .. name .. " gives a " .. tostring(node.kind)) end
    return node
  end
end
local function wrapper(name, wrapped, fn)
  return function(...)
    local node = fn(...)
    if node.kind ~= wrapped({}).kind then error("Wrapper recipe " .. name .. " gives a " .. tostring(node.kind)) end
    return node
  end
end

local function setup(towns)
  local w = { states = {} }
  local at
  local builtin = setmetatable({ type = setmetatable({}, { __index = function() return setmetatable({}, { __index = function(_, k) return k end }) end }) },
    { __index = function(_, kind) return function(p)
      p.kind = kind
      if p.layout ~= nil and not isLayout(p.layout) then error("Component layout is a " .. tostring(p.layout.kind)) end
      return p
    end end })
  local fakes = {
    ["::/gui/main/builtin.lua"] = builtin,
    ["::/gui/main/react.lua"] = {
      RegisterRecipe = recipe,
      RegisterWrapperRecipe = wrapper,
      RegisterPluginRecipe = function(_, name, fn) return recipe(name, fn) end,
      useState = function(first)
        at = at + 1
        local i = at
        if w.states[i] == nil then w.states[i] = first end
        return { old = function() return w.states[i] end, set = function(_, v) w.states[i] = v end }
      end,
    },
    ["::/gui/main/engine_react_util.tl"] = { useStepStateTimer = function(fn) local v = fn(); return { old = function() return v end } end },
    ["::/gui/main/main_mod_button_area.tl"] = {},
    ["::/gui/main/game_react_globals.tl"] = { getDefaultWindowApi = function()
      return { addSingletonWindow = function(recipe, params) w.window = function() at = 0; return recipe(params) end end,
        moveSingletonWindowToFront = function() end, removeAllWindows = function() w.window = nil end }
    end },
  }
  _G.api = {
    type = { ComponentType = {}, Vec2f = { new = function(x, y) return { x = x, y = y } end } },
    gui = { game = { isMapEditor = function() return false end }, camera = { setManualCamera = function(p, d) w.camera = { p.x, p.y, d } end } },
    engine = {
      system = { gameScriptSystem = { getEntityForGameScript = function() return 99 end } },
      util = { getEntityName = function(e) return ({ "Twickenham", "Bootle" })[e] end },
      getComponent = function() return { state_native = { findPath = function() return { asTable = function() return towns end } end } } end,
    },
  }
  local realRequire = _G.ug_require
  _G.ug_require = function(path) return fakes[path] or realRequire(path) end
  LOADER.loaded[SCRIPT] = nil
  w.button = realRequire("trexarming_urban_development::/" .. SCRIPT).HeldPlacesButton
  _G.ug_require = realRequire
  return w
end

test("held places window: lists the first town's places without a stop; a click moves the camera there", function()
  local w = setup({ [1] = { heldPlaces = "-3832,7527,1,stop" }, [2] = { heldPlaces = "5,6,3,freight;7,8,2,stop+shops" }, [3] = {} })
  find(w.button(), "Button")[1].onClick()
  local rows = find(w.window(), "Button")
  eq(#rows, 1); eq(rows[1].content.text, "shops, missing stop + shops (7,8)")
  local combos = find(w.window(), "ComboBox")
  table.sort(combos, function(a, b) return #a.items < #b.items end)
  eq(combos[1].items[1].content.text, "Bootle (1)"); eq(#combos[1].items, 2, "a town without a list is left out")
  combos[1].onValueChange("1")
  rows = find(w.window(), "Button")
  eq(#rows, 1)
  rows[1].onClick()
  eq(w.camera[1], -3832); eq(w.camera[2], 7527); eq(w.camera[3], 300)
  combos[2].onValueChange("freight")
  eq(#find(w.window(), "Button"), 0)
  w.window().onClose()
  eq(w.window, nil)
  _G.api = nil
end)

test("held places window: says so when nothing is recorded yet", function()
  local w = setup({ [1] = {} })
  find(w.button(), "Button")[1].onClick()
  eq(#find(w.window(), "Button"), 0)
  eq(find(w.window(), "TextView")[1].text:match("^No held%-back places"), "No held-back places")
  _G.api = nil
end)
