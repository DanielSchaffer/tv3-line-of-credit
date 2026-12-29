local test, eq, ok = T.test, T.eq, T.ok
local site = ug_require "/town_rci/site_reading.tl"

test("site reading: stats are nearest-rank percentiles", function()
  local s = site.stats({ 5, 1, 4, 2, 3 })
  eq(s.n, 5); eq(s.min, 1); eq(s.p10, 1); eq(s.p50, 3); eq(s.p90, 5); eq(s.max, 5); eq(s.mean, 3)
  eq(site.stats({}).n, 0)
end)

test("site reading: the overlay level is clamped to the legend's steps", function()
  eq(site.overlayLevel(0, 63, 85, 12), 0)
  eq(site.overlayLevel(74, 63, 85, 12), 6)
  eq(site.overlayLevel(100, 63, 85, 12), 12)
end)

test("site reading: sites are on both sides of a street, without the built ones", function()
  local segments = { { edge = 7, x0 = 0, y0 = 0, x1 = 100, y1 = 0 } }
  local sites = site.sites(segments, { { x = 50, y = 25, type = 0, capacity = 1 } }, 20, 15, 10)
  eq(#sites, 1); eq(sites[1].x, 50); eq(sites[1].y, -20); eq(sites[1].edge, 7)
  eq(#site.sites(segments, {}, 20, 15, 1), 1)
end)

test("site reading: nearby buildings are counted with their capacity by type", function()
  local buildings = { { x = 0, y = 0, type = 0, capacity = 4 }, { x = 100, y = 0, type = 1, capacity = 3 }, { x = 500, y = 0, type = 2, capacity = 9 } }
  local count, capacity = site.near(buildings, 0, 0, 150)
  eq(count[1], 1); eq(count[2], 1); eq(count[3], 0); eq(capacity[2], 3)
end)

test("site reading: the sites in detail are the quietest, some between and the loudest, once each", function()
  eq(table.concat(site.pick(100, 2), ","), "1,2,33,67,99,100")
  eq(#site.pick(3, 4), 3)
  ok(#site.pick(0, 4) == 0)
end)
