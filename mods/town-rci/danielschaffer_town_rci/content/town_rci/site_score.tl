-- PURE: the odds that a town is asked to build at a street segment (a "site"). No engine globals and no module loads.
-- odds = closeness x (1 + STOP_BONUS x stop value + ROAD_BONUS x road value). Closeness is always above 0 and the
-- bonuses only add, so no site is ever ruled out. How many buildings a town gets is not decided here.
local M : TownSiteScore = {}

-- 1 at the town centre, falling with distance (half at `scale` metres).
function M.closeness(distance : number, scale : number) : number
  return 1 / (1 + math.max(0, distance) / scale)
end

-- What a stop is worth: its weight (1 - the share of time it was full) times a factor that falls to `noRoomFloor` when
-- its lines have no room (`room` 0 to 1, the best of its lines).
function M.stopValue(share : number, room : number, noRoomFloor : number) : number
  return (1 - share) * (noRoomFloor + (1 - noRoomFloor) * room)
end

-- The best counted stop within `range` metres of (x, y): its value, its index in `stops` and its distance
-- (0, nil, nil when there is none). Only stops with `working` count.
function M.bestStop(x : number, y : number, stops : {TownStopRecord}, range : number, noRoomFloor : number) : number, integer, number
  local best : number = 0
  local bestIndex : integer = nil
  local bestDistance : number = nil
  for i, stop in ipairs(stops) do
    if stop.working then
      local d = math.sqrt((stop.x - x) ^ 2 + (stop.y - y) ^ 2)
      if d <= range then
        local v = M.stopValue(stop.share, stop.room, noRoomFloor)
        if bestIndex == nil or v > best then best, bestIndex, bestDistance = v, i, d end
      end
    end
  end
  return best, bestIndex, bestDistance
end

-- 0 to 1 from the lowest car-lane speed ratio (curSpeed / min(speedLimit, curveSpeedLimit)): 1 at `freeAt` (the
-- ratio of an empty street) or above, 0 at 0 or when nothing was read (nil).
function M.roadValue(lowestRatio : number | nil, freeAt : number) : number
  if lowestRatio == nil then return 0 end
  return math.max(0, math.min(1, lowestRatio / freeAt))
end

function M.odds(closeness : number, stopValue : number, roadValue : number, stopBonus : number, roadBonus : number) : number
  return closeness * (1 + stopBonus * stopValue + roadBonus * roadValue)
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
