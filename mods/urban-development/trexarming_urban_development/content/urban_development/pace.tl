-- PURE: how many buildings to ask for, and the books on whether the calls worked. No engine globals, no module loads.
local M : TownPace = {}

-- Calls to make now. `built`/`target` are capacity per land use (R, C, I). Only the totals count: once total built
-- reaches total target nothing is asked for, even when one type is short, because the engine picks the type of each
-- building itself and a short type would otherwise draw the other types far past the target (Golden Glades, seen in play).
-- `buildings` is the town's building count, used for the average capacity of one building (`fallbackCapacity` when 0).
-- A gap of less than half an average building asks for nothing, so the town does not overshoot its target.
-- `speed` scales the cap `maxCalls`; the result is at most that and 0 when the town is at or above its target.
function M.callsNeeded(built : {number}, target : {number}, buildings : integer, fallbackCapacity : number, speed : number, maxCalls : integer) : integer
  local targetTotal : number = 0
  local builtTotal : number = 0
  for i = 1, 3 do
    targetTotal = targetTotal + (target[i] or 0)
    builtTotal = builtTotal + (built[i] or 0)
  end
  local gap = targetTotal - builtTotal
  if gap <= 0 then return 0 end
  local average = buildings > 0 and builtTotal / buildings or fallbackCapacity
  if average < 1 then average = 1 end
  local need = math.floor(gap / average + 0.5)
  local cap = math.max(1, math.floor(maxCalls * speed + 0.5))
  return math.min(need, cap)
end

-- The adaptive cap on calls for one town's next visit, 1 to `maxCalls`. `current` is the last one (0 for a town without one
-- starts at `maxCalls`), `sent` the calls made at the last visit and `gained` the built capacity added since. Calls that
-- gained nothing halve it, a gain doubles it, no calls leave it.
function M.nextPace(current : integer, sent : integer, gained : number, maxCalls : integer) : integer
  local at = (current >= 1 and current <= maxCalls) and current or maxCalls
  if sent <= 0 then return at end
  if gained > 0 then return math.min(maxCalls, at * 2) end
  return math.max(1, math.floor(at / 2))
end

-- Buildings added since the calls were made, and how many calls added none (the calls the engine ignored or could
-- not place). Another source of buildings can only make `wasted` smaller. `held` of the calls were sent with upgrades off by the
-- density rule: they are expected to build nothing in a full district, so they are never counted as wasted.
function M.settle(calls : integer, buildingsBefore : integer, buildingsNow : integer, held : integer) : integer, integer
  local added = math.max(0, buildingsNow - buildingsBefore)
  if added > calls then added = calls end
  return added, math.max(0, calls - held - added)
end

-- Visits in a row that made calls and added nothing. Visits without calls leave it as it is (`calls` leaves out the ones
-- the density rule held back, see settle).
function M.nextStreak(streak : integer, calls : integer, added : integer) : integer
  if added > 0 then return 0 end
  if calls <= 0 then return streak end
  return streak + 1
end

-- Ids of the towns due for a visit, longest-waiting first, at most `maxCount`. A town never visited (lastMs nil) is due.
function M.pickDue(towns : {TownPace.Visit}, nowMs : number, intervalMs : number, maxCount : integer) : {integer}
  local due : {TownPace.Visit} = {}
  for _, t in ipairs(towns) do
    if t.lastMs == nil or nowMs - t.lastMs >= intervalMs then due[#due + 1] = t end
  end
  table.sort(due, function(a : TownPace.Visit, b : TownPace.Visit) : boolean
    local la, lb = a.lastMs or -math.huge, b.lastMs or -math.huge
    if la ~= lb then return la < lb end
    return a.id < b.id
  end)
  local out : {integer} = {}
  for i = 1, math.min(maxCount, #due) do out[i] = due[i].id end
  return out
end

-- `batch` indices (1-based) into a list of `count` items, continuing after `cursor`, wrapping round.
-- Returns the indices and the new cursor (the last index used, 0 for an empty list).
function M.pickBatch(count : integer, cursor : integer, batch : integer) : {integer}, integer
  local out : {integer} = {}
  if count <= 0 then return out, 0 end
  local n = math.min(batch, count)
  local at = cursor % count
  for i = 1, n do
    at = at % count + 1
    out[i] = at
  end
  return out, at
end

return M
