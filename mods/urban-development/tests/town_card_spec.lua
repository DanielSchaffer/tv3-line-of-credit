-- Specs that render the town window's level card in the fake game. The card has no saved state and gets no events, so of
-- the standard cases (AGENTS.md, Tests) a new game and a removed town apply.
local fake = require("fake_game")
local eq = T.eq

local GROWTH = "trexarming_urban_development::/urban_development/town_growth.gs"

-- The recipe that replaces the base level card's.
local function recipe(g)
  local replaced, with
  g:load("urban_development/town_card.script.tl").doReplace({ ReplaceRecipe = function(old, new) replaced, with = old, new end })
  eq(replaced, "TownLevelPlugin")
  return with
end

local function render(card, e)
  return card({ entityId = e, setCollapsibleExpanded = function() end, getCollapsibleExpanded = function() return false end,
    gameCtx = {}, showCalloutOnRightSide = false })
end

local function find(node, kind, out)
  out = out or {}
  if node.kind == kind then out[#out + 1] = node.params end
  for _, child in ipairs(node.params and node.params.children or {}) do find(child, kind, out) end
  for _, key in ipairs({ "layout", "child" }) do
    if node.params and node.params[key] then find(node.params[key], kind, out) end
  end
  return out
end

fake.case("town card: a managed town shows the level progress bar and that the mod manages its growth", function(g)
  g:addTown(1, { active = false })
  g.experience.townState[1].experience = 250
  g:addSavedScript(GROWTH, function() return { version = 1, towns = { [1] = {} } } end)
  local card = find(render(recipe(g), 1), "ContentCard")[1]
  local widget = card.recipeAndParamPermanent.recipe(card.recipeAndParamPermanent.params)
  eq(find(widget, "ProgressBar")[1].value, 0.25)
  eq(find(widget, "ProgressBar")[1].meta.tooltip, "25% Towards Level 2")
  local texts = find(widget, "TextView")
  eq(texts[#texts].text, "Growth Managed by Urban Development")
end)

fake.case("town card: in a new game, and for a town the player switched off, the base card is shown", function(g)
  g:addTown(1)
  g:addTown(2, { active = false })
  g:addSavedScript(GROWTH, function() return {} end)
  local card = recipe(g)
  eq(render(card, 1).params.child.kind, "original")
  eq(render(card, 2).params.child.kind, "original")
end)

fake.case("town card: a removed town gets the base card", function(g)
  g:addTown(1, { active = false })
  g:addSavedScript(GROWTH, function() return { version = 1, towns = { [1] = {} } } end)
  local card = recipe(g)
  g:remove(1)
  eq(render(card, 1).params.child.kind, "original")
end)
