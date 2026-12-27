local L = ug_require "/town_rci/label_layout.tl"
local test, ok, eq = T.test, T.ok, T.eq

test("layout: with the growth bar the tab overlaps as tested in game", function()
  eq(L.tabOverlap(true), 6)
end)

test("layout: without the growth bar the overlap shrinks by the bar's height, so the text is never covered", function()
  eq(L.tabOverlap(false), 3)
  eq(L.tabOverlap(true) - L.tabOverlap(false), L.GROWTH_BAR_SPACE)
end)

test("layout: the overlap is never negative and the variants have distinct style suffixes", function()
  ok(L.tabOverlap(false) >= 0)
  ok(L.suffix(true) ~= L.suffix(false))
end)

test("layout: pills are round for 1 digit, barely wider for 2, and grow with the text up to 4 digits and a minus sign", function()
  eq(L.pillWidth("7"), L.PILL_HEIGHT)
  ok(L.pillWidth("42") <= L.PILL_HEIGHT + 2)
  ok(L.pillWidth("131") > L.PILL_HEIGHT)
  ok(L.pillWidth("-131") > L.pillWidth("131"))
  ok(L.pillWidth("1000") > L.pillWidth("999"))
  eq(L.pillWidth(""), L.PILL_HEIGHT)
end)

test("layout: width classes are bounded by PILL_MAX_CHARS", function()
  eq(L.pillWidthClass("131"), "rci-pill-w3")
  eq(L.pillWidthClass(("9"):rep(40)), "rci-pill-w" .. L.PILL_MAX_CHARS)
  eq(L.pillWidth(("9"):rep(40)), L.pillWidth(("9"):rep(L.PILL_MAX_CHARS)))
end)
