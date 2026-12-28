-- PURE: the odds that a town is asked to build at a street segment (a "site"). No engine globals and no module loads.
-- odds = closeness x (1 + STOP_BONUS x stop score + ROAD_BONUS x road value), divided by up to OVERCROWD_DIVISOR when
-- the best stop nearby is overcrowded. Closeness is always above 0, so no site is ever ruled out. How many buildings a town gets is not decided here.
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

-- A positive stop score adds `stopBonus` x score to the bonuses. A negative one divides the whole odds, roads included, by
-- up to `overcrowdDivisor` (at -1), evenly in between.
function M.odds(closeness : number, stopScore : number, roadValue : number, stopBonus : number, roadBonus : number, overcrowdDivisor : number) : number
  if stopScore >= 0 then return closeness * (1 + stopBonus * stopScore + roadBonus * roadValue) end
  return closeness * (1 + roadBonus * roadValue) * (1 + stopScore * (1 - 1 / overcrowdDivisor))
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

return M
