-- PURE: cheapest routes over a directed graph of truck lanes (Dijkstra with a binary heap), from one destination to
-- every node, a few nodes at a time so that it can be spread over updates. Test build only: the route times test.
-- A node is a lane end, "entity:index". A search over the reversed arcs (see `add`) gives the way to its starts instead of from them.

local record Item
  cost : number
  node : string
end

local type Arc = TownRouteGraph.Arc
local type Lane = TownRouteGraph.Lane
local type Trip = TownRouteGraph.Trip
local type Search = TownRouteGraph.Search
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

-- A search from any of `starts` for trucks of at most `top` m/s, `delay` seconds added at each junction.
function M.start(arcs : {string : {Arc}}, starts : {string}, top : number, delay : number) : Search
  local search : Search = { arcs = arcs, top = top, delay = delay, cost = {}, time = {}, len = {}, heap = {} }
  for _, s in ipairs(starts) do
    search.cost[s], search.time[s], search.len[s] = 0, 0, 0
    push(search.heap as {Item}, { cost = 0, node = s })
  end
  return search
end

-- Settles up to `count` more nodes; true when every node that can be reached has its cost.
function M.advance(search : Search, count : integer) : boolean
  local heap = search.heap as {Item}
  local cost, time, len = search.cost, search.time, search.len
  while #heap > 0 and count > 0 do
    local item = pop(heap)
    if item.cost <= cost[item.node] then
      count = count - 1
      for _, arc in ipairs(search.arcs[item.node] or {}) do
        local drive = arc.len / math.min(arc.speed, search.top)
        local total = item.cost + drive + (arc.junction and search.delay or 0)
        if cost[arc.to] == nil or total < cost[arc.to] then
          cost[arc.to] = total
          time[arc.to] = time[item.node] + drive
          len[arc.to] = len[item.node] + arc.len
          push(heap, { cost = total, node = arc.to })
        end
      end
    end
  end
  return #heap == 0
end

-- Adds an arc to the graph and its reverse to `back`, so no pass over the whole graph is needed to turn it round.
function M.add(arcs : {string : {Arc}}, back : {string : {Arc}}, from : string, arc : Arc)
  local out = arcs[from] or {}
  out[#out + 1] = arc
  arcs[from] = out
  local into = back[arc.to] or {}
  into[#into + 1] = { to = from, len = arc.len, speed = arc.speed, junction = arc.junction }
  back[arc.to] = into
end

-- The cheapest trip between the search's starts and the middle of one segment, given the segment's truck lanes.
-- A forward search reaches a lane at its `from` end; a reverse search (`reversed`) leaves it at its `to` end.
-- `time` is driving alone, `cost` includes the junction delays. nil when no lane is reached.
function M.trip(search : Search, lanes : {Lane}, reversed : boolean) : Trip
  local best : Trip = nil
  for _, lane in ipairs(lanes) do
    local node = reversed and lane.to or lane.from
    if search.cost[node] then
      local half = lane.len / 2 / math.min(lane.speed, search.top)
      local cost = search.cost[node] + half
      if best == nil or cost < best.cost then
        best = { cost = cost, time = search.time[node] + half, len = search.len[node] + lane.len / 2 }
      end
    end
  end
  return best
end

-- Smallest, 10th percentile, median, 90th percentile and largest (nearest rank); nil for no values.
function M.spread(values : {number}) : {number}
  local n = #values
  if n == 0 then return nil end
  local sorted : {number} = {}
  for i, v in ipairs(values) do sorted[i] = v end
  table.sort(sorted)
  local function at(p : number) : number return sorted[math.max(1, math.ceil(p * n))] end
  return { sorted[1], at(0.1), at(0.5), at(0.9), sorted[n] }
end

return M
