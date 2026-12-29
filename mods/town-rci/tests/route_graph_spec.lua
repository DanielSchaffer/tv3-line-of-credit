local test, eq = T.test, T.eq
local graph = ug_require "/town_rci/route_graph.tl"

local function arc(to, len, speed, junction) return { to = to, len = len, speed = speed, junction = junction } end

-- a -> c direct (100 m at 10 m/s), or a -> b -> c by a faster road (160 m at 40 m/s) through a junction at b
local arcs = {
  a = { arc("c", 100, 10), arc("b", 80, 40) },
  b = { arc("c", 80, 40, true) },
}

local function run(search)
  while not graph.advance(search, 1) do end
  return search
end

test("route graph: quickest takes the longer fast road, and counts the junction delay apart from driving", function()
  local s = run(graph.start(arcs, { "a" }, 40, 1))
  eq(s.len.c, 160); eq(s.time.c, 4); eq(s.cost.c, 5)
end)

test("route graph: a long junction delay sends the trip the direct way", function()
  local s = run(graph.start(arcs, { "a" }, 40, 7))
  eq(s.len.c, 100); eq(s.cost.c, 10)
end)

test("route graph: a slow truck does not gain from the fast road", function()
  local s = run(graph.start(arcs, { "a" }, 5, 0))
  eq(s.len.c, 100); eq(s.time.c, 20)
end)

test("route graph: a search is finished only when every reachable node has its cost", function()
  local s = graph.start(arcs, { "a" }, 40, 0)
  eq(graph.advance(s, 1), false)
  eq(graph.advance(s, 100), true)
end)

-- a segment from s1 to s2 (100 m at 10 m/s) on a loop through the destination d
local street = {
  s2 = { arc("d", 50, 10) },
  d = { arc("s1", 30, 10) },
  s1 = { arc("s2", 100, 10) },
}
local segment = { { from = "s1", to = "s2", len = 100, speed = 10 } }

local back = {}
for from, list in pairs(street) do
  for _, a in ipairs(list) do graph.add({}, back, from, a) end
end

test("route graph: a trip from a single segment starts in its middle and leaves by the far end", function()
  local out = graph.trip(run(graph.start(back, { "d" }, 10, 0)), segment, true)
  eq(out.len, 100); eq(out.time, 10)
end)

test("route graph: a trip to a single segment arrives by the near end", function()
  local out = graph.trip(run(graph.start(street, { "d" }, 10, 0)), segment, false)
  eq(out.len, 80); eq(out.time, 8)
end)

test("route graph: a two-way segment takes the better of its lanes, an unreached one gives nil", function()
  local s = run(graph.start(arcs, { "a" }, 40, 0))
  local two = { { from = "c", to = "b", len = 80, speed = 40 }, { from = "b", to = "c", len = 80, speed = 40 } }
  eq(graph.trip(s, two, false).len, 120)
  eq(graph.trip(s, { { from = "x", to = "y", len = 10, speed = 10 } }, false), nil)
end)

test("route graph: spread gives nearest ranks", function()
  eq(table.concat(graph.spread({ 10, 1, 9, 2, 8, 3, 7, 4, 6, 5 }), "/"), "1/1/5/9/10")
  eq(graph.spread({}), nil)
end)
