-- Specs that run the held-back places window in the fake game: the button opens it, a click on a row moves the camera.
-- It has no saved state and gets no events, so of the standard cases (AGENTS.md, Tests) a new game applies; a town cannot
-- be removed in a running game, and the button is not there in the map editor.
local fake = require("fake_game")
local eq, ok = T.eq, T.ok
local GROWTH_SCRIPT = "trexarming_urban_development::/urban_development/town_growth.gs"

local function find(node, kind, out)
  out = out or {}
  if type(node) ~= "table" then return out end
  if node.kind == kind then out[#out + 1] = node.params end
  for _, child in pairs(node) do find(child, kind, out) end
  return out
end

-- Loads the window, with `towns` as the growth script saved them, and clicks the button.
local function open(g, towns)
  g:addSavedScript(GROWTH_SCRIPT, function() return towns and { towns = towns } end)
  local button = g:load("urban_development/held_places_window.script.tl").HeldPlacesButton
  find(button(), "Button")[1].onClick()
end

fake.case("held places window: lists the first town's places without a stop; a click moves the camera there", function(g)
  g:addTown(1, { name = "Twickenham" }); g:addTown(2, { name = "Bootle" }); g:addTown(3, { name = "Orange" })
  open(g, { [1] = { heldPlaces = "-3832,7527,1,stop" }, [2] = { heldPlaces = "5,6,3,freight;7,8,2,stop+shops" }, [3] = {} })
  local rows = find(g.window(), "Button")
  eq(#rows, 1); eq(rows[1].content.params.text, "shops, missing stop + shops (7,8)")
  local combos = find(g.window(), "ComboBox")
  table.sort(combos, function(a, b) return #a.items < #b.items end)
  eq(combos[1].items[1].params.content.params.text, "Bootle (1)"); eq(#combos[1].items, 2, "a town without a list is left out")
  combos[1].onValueChange("1")
  rows = find(g.window(), "Button")
  eq(#rows, 1)
  rows[1].onClick()
  eq(g.camera.x, -3832); eq(g.camera.y, 7527); eq(g.camera.distance, 300)
  combos[2].onValueChange("freight")
  eq(#find(g.window(), "Button"), 0)
  g.window().params.onClose()
  eq(g.window, nil)
end)

fake.case("held places window: in a new game, before the growth script has saved, says nothing is recorded", function(g)
  open(g, nil)
  eq(#find(g.window(), "Button"), 0)
  ok(find(g.window(), "TextView")[1].text:find("No held-back places", 1, true))
end)
