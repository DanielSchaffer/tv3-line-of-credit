local L = ug_require "/urban_development/label_layout.tl"
local test, ok, eq = T.test, T.ok, T.eq

test("layout: with the growth bar the tab overlaps by the room under the text, no more", function()
  eq(L.tabOverlap(true), 3)
  eq(L.tabOverlap(true), L.GROWTH_BAR_SPACE)
end)

test("layout: without the growth bar the overlap shrinks by the bar's height, so the text is never covered", function()
  eq(L.tabOverlap(false), 0)
  eq(L.tabOverlap(true) - L.tabOverlap(false), L.GROWTH_BAR_SPACE)
end)

test("layout: the overlap is never negative and the variants have distinct style suffixes", function()
  ok(L.tabOverlap(false) >= 0)
  ok(L.suffix(true) ~= L.suffix(false))
end)

