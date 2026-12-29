-- PURE: cheapest route over a directed graph (Dijkstra with a binary heap). Test build only: the route times test
-- compares the engine's route with the shortest and the quickest one.

local record Item
  cost : number
  node : string
end

local type Arc = TownRouteGraph.Arc
local type Route = TownRouteGraph.Route
local M : TownRouteGraph = {}

local function push(heap : {Item}, item : Item)
  local i = #heap + 1
  while i > 1 do
    local parent = math.floor(i / 2)
    if heap[parent].cost <= item.cost then break end
    heap[i] = heap[parent]
    i = parent
  end
  heap[i] = item
end

local function pop(heap : {Item}) : Item
  local top = heap[1]
  local last = table.remove(heap)
  local n = #heap
  if n == 0 then return top end
  local i = 1
  while 2 * i <= n do
    local child = 2 * i
    if child < n and heap[child + 1].cost < heap[child].cost then child = child + 1 end
    if heap[child].cost >= last.cost then break end
    heap[i] = heap[child]
    i = child
  end
  heap[i] = last
  return top
end

-- The route from any of `starts` to any of `goals` with the least total length ("len") or time ("time"); nil when none.
function M.cheapest(arcs : {string : {Arc}}, starts : {string}, goals : {string : boolean}, weight : string) : Route
  local best : {string : number} = {}
  local via : {string : {string, Arc}} = {}
  local heap : {Item} = {}
  for _, s in ipairs(starts) do
    best[s] = 0
    push(heap, { cost = 0, node = s })
  end
  while #heap > 0 do
    local item = pop(heap)
    if item.cost <= best[item.node] then
      if goals[item.node] then
        local route : Route = { len = 0, time = 0, fast = 0, arcs = 0 }
        local node = item.node
        while via[node] do
          local arc = via[node][2]
          route.len, route.time = route.len + arc.len, route.time + arc.time
          route.fast, route.arcs = route.fast + arc.fast, route.arcs + 1
          node = via[node][1]
        end
        return route
      end
      for _, arc in ipairs(arcs[item.node] or {}) do
        local cost = item.cost + (weight == "len" and arc.len or arc.time)
        if best[arc.to] == nil or cost < best[arc.to] then
          best[arc.to] = cost
          via[arc.to] = { item.node, arc }
          push(heap, { cost = cost, node = arc.to })
        end
      end
    end
  end
  return nil
end

return M
