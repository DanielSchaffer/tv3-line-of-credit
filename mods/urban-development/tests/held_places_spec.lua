-- Specs for the list of places the density rule holds back (held_places.tl).
local test, eq = T.test, T.eq
local held = ug_require "/urban_development/held_places.tl"

local function place(x, y, type, ...) return { x = x, y = y, type = type, missing = { ... } } end
local function names(places)
  local out = {}
  for i, p in ipairs(places) do out[i] = string.format("%d:%s", p.x, table.concat(p.missing, "+")) end
  return table.concat(out, " ")
end

test("held places: written and read back, without the places that lack nothing", function()
  local text = held.encode({ place(-3832.4, 7527.3, 1, "stop"), place(10, 20, 3), place(-0.2, 5, 0, "stop", "shops") })
  eq(text, "-3832,7527,1,stop;-0,5,0,stop+shops")
  local back = held.decode(text)
  eq(#back, 2)
  eq(back[1].x, -3832); eq(back[1].y, 7527); eq(back[1].type, 1); eq(back[1].missing[1], "stop")
  eq(back[2].type, 0); eq(back[2].missing[2], "shops")
  eq(#held.decode(""), 0); eq(#held.decode(nil), 0)
end)

test("held places: a place looked at again replaces the old entry, and goes when it lacks nothing", function()
  local text = held.encode({ place(1, 1, 1, "stop"), place(2, 2, 1, "stop"), place(3, 3, 1, "freight") })
  text = held.update(text, { place(1.3, 1, 1), place(2, 2, 1, "shops"), place(4, 4, 2, "stop") })
  eq(names(held.lacking(held.decode(text), "")), "2:shops 3:freight 4:stop")
  eq(held.update(text, {}), text)
end)

test("held places: filtered by need, those a single thing would free first", function()
  local places = { place(1, 1, 1, "stop", "shops"), place(3, 1, 1, "stop"), place(2, 1, 1, "stop"), place(4, 1, 3, "freight") }
  eq(names(held.lacking(places, "stop")), "2:stop 3:stop 1:stop+shops")
  eq(names(held.lacking(places, "depot")), "")
end)
