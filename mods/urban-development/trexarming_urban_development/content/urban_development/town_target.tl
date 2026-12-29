-- PURE: the size a town's own growth step would aim for, worked out by the mod because the base growth script
-- skips towns with development off. No engine globals and no module loads.
--
-- COPIED from the installed base file game_mechanics/towns/town_growth.script.tl (zip game_mechanics.zip):
--   constants        lines 14-17 (MaxTownDistrictFraction .. MaxMapDistrictFractionDampenFrom)
--   growth due test  lines 374-376 (floor of the new sum above the floor of the current sum)
--   weighting step   lines 414-528 (split of the extra capacity, with the per-town and per-map caps)
--   rebalance        lines 423-490 (rebalance2, a local function there)
-- tests/vanilla_match_spec.lua compares the constants and the shape of these lines with the installed copy.
local M : TownTarget = {}

M.MAX_TOWN_FRACTION = 0.5
M.MAX_TOWN_FRACTION_FROM = 0.4
M.MAX_MAP_FRACTION = 0.4
M.MAX_MAP_FRACTION_FROM = 0.32

local function clamp(x : number, lo : number, hi : number) : number
  return math.max(lo, math.min(hi, x))
end

-- The base helper mathutil.mapClamp(x, a, b, c, d): map x from [a, b] to [c, d], clamped to that range.
function M.mapClamp(x : number, a : number, b : number, c : number, d : number) : number
  local t = (x - a) / (b - a)
  local mapped = c + (d - c) * t
  return clamp(mapped, math.min(c, d), math.max(c, d))
end

local function copy(values : {number}) : {number}
  local out : {number} = {}
  for i, v in ipairs(values) do out[i] = v end
  return out
end

local function sum(values : {number}) : number
  local total : number = 0
  for _, v in ipairs(values) do total = total + v end
  return total
end

-- Moves each weight into [minW, maxW], then spreads what is left of 1.0 over the weights that still have room.
-- Returns a new list.
function M.rebalance(weights : {number}, minW : {number}, maxW : {number}) : {number}
  local w = copy(weights)
  local pinnedDown : {boolean} = {}
  local pinnedUp : {boolean} = {}
  local total : number = 0
  for i = 1, #w do
    pinnedDown[i] = w[i] < minW[i]
    if pinnedDown[i] then w[i] = minW[i] end
    pinnedUp[i] = w[i] > maxW[i]
    if pinnedUp[i] then w[i] = maxW[i] end
    total = total + w[i]
  end

  local diff = 1.0 - total
  local negative = diff < 0
  local mult = negative and -1 or 1
  local remaining = math.abs(diff)
  while true do
    local room : {number : number} = {}
    local count = 0
    for i = 1, #w do
      if diff > 0 then
        if not pinnedUp[i] then room[i] = maxW[i] - w[i]; count = count + 1 end
      else
        if not pinnedDown[i] then room[i] = w[i] - minW[i]; count = count + 1 end
      end
    end
    if count == 0 then return w end
    local allDone = true
    local perShare = remaining / count
    for i = 1, #w do
      local capacity = room[i]
      if capacity ~= nil then
        if perShare < capacity then
          w[i] = w[i] + perShare * mult
          remaining = remaining - perShare
        else
          w[i] = w[i] + capacity * mult
          remaining = remaining - capacity
          if negative then pinnedDown[i] = true else pinnedUp[i] = true end
          allDone = false
        end
      end
    end
    if allDone then return w end
  end
end

-- Is a growth step due? `initial` = the town's initialLandUseCapacities, `current` = its land use now (capacity per
-- type), `factor` = the growth factor for the town's experience. Returns whether, and the new total.
function M.growthDue(initial : {number}, current : {number}, factor : number) : boolean, number
  local newSum = sum(initial) * factor
  return math.floor(newSum) > math.floor(sum(current)), newSum
end

-- The land use after one growth step, or nil when no land use is in use (the base script then changes nothing).
--   current  land use per type now      usage  usage per type, 0..1 (line usage and cargo supply over demand)
--   world    land use per type summed over every town, this one included
--   minWeight  base config economy.townDevelopment.townGrowthMinDistrictFraction
--   newSum   the new total from growthDue
function M.step(current : {number}, usage : {number}, world : {number}, minWeight : number, newSum : number) : {number}
  local totalUsage = sum(usage)
  if totalUsage <= 0 then return nil end
  local extra = newSum - sum(current)
  local weights : {number} = {}
  local added : {number} = {}
  local newWorld : {number} = {}
  local newTown : {number} = {}
  for i = 1, 3 do
    weights[i] = usage[i] / totalUsage
    added[i] = weights[i] * extra
    newWorld[i] = world[i] + added[i]
    newTown[i] = current[i] + added[i]
  end
  local sumWorld, sumTown = sum(newWorld), sum(newTown)
  local maxW : {number} = { 1, 1, 1 }
  for i = 1, 3 do
    if sumWorld > 0 and newWorld[i] / sumWorld >= M.MAX_MAP_FRACTION_FROM then
      maxW[i] = M.mapClamp(newWorld[i] / sumWorld, M.MAX_MAP_FRACTION_FROM, M.MAX_MAP_FRACTION, 1.0, M.MAX_MAP_FRACTION)
    end
    if sumTown > 0 and newTown[i] / sumTown >= M.MAX_TOWN_FRACTION_FROM then
      local townMax = M.mapClamp(newTown[i] / sumTown, M.MAX_TOWN_FRACTION_FROM, M.MAX_TOWN_FRACTION, 1.0, M.MAX_TOWN_FRACTION)
      maxW[i] = math.min(maxW[i], townMax)
    end
  end
  local balanced = M.rebalance(weights, { minWeight, minWeight, minWeight }, maxW)
  local out : {number} = {}
  for i = 1, 3 do out[i] = current[i] + balanced[i] * extra end
  return out
end

return M
