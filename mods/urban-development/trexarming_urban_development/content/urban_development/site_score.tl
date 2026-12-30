-- PURE: the readings behind the odds that a town is asked to build at a street segment (a "site"): closeness to the centre,
-- stop score and road value. site_needs.tl turns them into odds per sub-type. No engine globals and no module loads.
local M : TownSiteScore = {}

-- 1 at the town centre, falling with distance (half at `scale` metres).
function M.closeness(distance : number, scale : number) : number
  return 1 / (1 + math.max(0, distance) / scale)
end

-- What a stop is worth, from -1 to 1, by its share of time full (the room only lowers the good side):
-- share 0 gives 1, 0.5 gives 0 (neutral), 1 gives -1. Below half it is the free share scaled to 1 at 0, times a factor
-- that falls to `noRoomFloor` when its lines have no room (`room` 0 to 1, the best of its lines). Above half it is
-- the overcrowding, whatever the room.
function M.stopScore(share : number, room : number, noRoomFloor : number) : number
  if share > 0.5 then return -(2 * share - 1) end
  return (1 - 2 * share) * (noRoomFloor + (1 - noRoomFloor) * room)
end

-- The best score among counted stops within `range` metres of (x, y); 0 when there is none. Only stops with
-- `working` count. A site with a good stop as well as a bad one gets the good one.
function M.bestStop(x : number, y : number, stops : {TownStopRecord}, range : number, noRoomFloor : number) : number
  local best : number = nil
  for _, stop in ipairs(stops) do
    if stop.working and math.sqrt((stop.x - x) ^ 2 + (stop.y - y) ^ 2) <= range then
      local v = M.stopScore(stop.share, stop.room, noRoomFloor)
      if best == nil or v > best then best = v end
    end
  end
  return best or 0
end

-- 0 to 1 from the lowest car-lane speed ratio (curSpeed / min(speedLimit, curveSpeedLimit)): 1 at `freeAt` (the
-- ratio of an empty street) or above, 0 at 0 or when nothing was read (nil).
function M.roadValue(lowestRatio : number | nil, freeAt : number) : number
  if lowestRatio == nil then return 0 end
  return math.max(0, math.min(1, lowestRatio / freeAt))
end

-- The road bonus for a town's Traffic Sensitivity setting (a multiplier: 0 for Off, 1 for Normal, 3 for Extreme): the base
-- bonus times the setting, but never above `cap` times the base, so roads never outweigh stops and no site is ruled out.
function M.roadBonus(base : number, sensitivity : number, cap : number) : number
  return base * math.max(0, math.min(sensitivity, cap))
end

-- `count` different indices drawn by weight (`rand()` gives 0 up to but not including 1). Fewer when there are fewer.
function M.pick(weights : {number}, count : integer, rand : function() : number) : {integer}
  local left : {integer} = {}
  for i = 1, #weights do left[i] = i end
  local out : {integer} = {}
  while #out < count and #left > 0 do
    local total : number = 0
    for _, i in ipairs(left) do total = total + weights[i] end
    local at = rand() * total
    local chosen = #left
    for k, i in ipairs(left) do
      at = at - weights[i]
      if at < 0 then chosen = k; break end
    end
    out[#out + 1] = left[chosen]
    table.remove(left, chosen)
  end
  return out
end

function M.median(values : {number}) : number
  local sorted : {number} = {}
  for i, v in ipairs(values) do sorted[i] = v end
  table.sort(sorted)
  local n = #sorted
  if n == 0 then return 0 end
  return (sorted[math.floor((n + 1) / 2)] + sorted[math.floor(n / 2) + 1]) / 2
end

-- The odds factor of each of a town's industry sites by the rank of its trip time among them: 2 for the quickest, 1 for
-- the median and 0.5 for the slowest, smooth between; sites with equal times share a rank. Also returns the median time.
function M.tripOdds(times : {integer : number}) : {integer : number}, number
  local sorted : {number} = {}
  for _, t in pairs(times) do sorted[#sorted + 1] = t end
  table.sort(sorted)
  local first : {number : integer} = {}
  local last : {number : integer} = {}
  for i, t in ipairs(sorted) do
    first[t] = first[t] or i
    last[t] = i
  end
  local odds : {integer : number} = {}
  for site, t in pairs(times) do
    local rank = #sorted > 1 and ((first[t] + last[t]) / 2 - 1) / (#sorted - 1) or 0.5
    odds[site] = 2 ^ (1 - 2 * rank)
  end
  return odds, M.median(sorted)
end

return M
