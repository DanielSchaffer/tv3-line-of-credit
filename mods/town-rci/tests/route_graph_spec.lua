local test, eq = T.test, T.eq
local graph = ug_require "/town_rci/route_graph.tl"

-- a -> c direct (short, slow), or a -> b -> c by highway (longer, quicker)
local arcs = {
  a = { { to = "c", len = 100, time = 10, fast = 0 }, { to = "b", len = 80, time = 2, fast = 80 } },
  b = { { to = "c", len = 80, time = 2, fast = 80 } },
}

test("route graph: shortest by length takes the direct road", function()
  local r = graph.cheapest(arcs, { "a" }, { c = true }, "len")
  eq(r.len, 100); eq(r.time, 10); eq(r.fast, 0); eq(r.arcs, 1)
end)

test("route graph: quickest takes the longer highway", function()
  local r = graph.cheapest(arcs, { "a" }, { c = true }, "time")
  eq(r.len, 160); eq(r.time, 4); eq(r.fast, 160); eq(r.arcs, 2)
end)

test("route graph: arcs are one way, no route is nil", function()
  eq(graph.cheapest(arcs, { "c" }, { a = true }, "len"), nil)
end)
