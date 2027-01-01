-- Specs that render the town label's recipe in the fake game. The label has no saved state and gets no events, so of the
-- standard cases (AGENTS.md, Tests) a new game and a removed town apply.
local fake = require("fake_game")
local eq, ok = T.eq, T.ok

-- The recipe that replaces the base label's.
local function recipe(g)
  local replaced, with
  g:load("urban_development/town_label.script.tl").doReplace({ ReplaceRecipe = function(old, new) replaced, with = old, new end })
  eq(replaced, "TownHudIcon")
  return with
end

local function classes(node, out)
  out = out or {}
  local meta = node.params and node.params.meta
  if meta then out[#out + 1] = meta.class end
  for _, child in ipairs(node.params and node.params.children or {}) do classes(child, out) end
  if node.params and node.params.layout then classes(node.params.layout, out) end
  return out
end

fake.case("town label: a new town's label has the original icon with one bar per land use under it", function(g)
  g:addTown(1, { built = { { 0 }, { 0 }, { 0 } } })
  local label = recipe(g)({ entity = 1 }, true, true)
  eq(label.kind, "BoxLayout")
  eq(label.params.children[1].kind, "original")
  local bars = 0
  for _, class in ipairs(classes(label)) do if class == "rci-bar" then bars = bars + 1 end end
  eq(bars, 3)
end)

fake.case("town label: a town that is gone leaves the original label", function(g)
  g:addTown(1)
  local render = recipe(g)
  ok(render({ entity = 1 }, true, true).kind == "BoxLayout")
  g:remove(1)
  -- What the capacity call does for a removed town is not recorded; the label must stand one that throws.
  _G.api.engine.util.town.computeActualTownBuildingCapacityPerType = function() error("std::exception", 0) end
  eq(render({ entity = 1 }, true, true).params.child.kind, "original")
end)
