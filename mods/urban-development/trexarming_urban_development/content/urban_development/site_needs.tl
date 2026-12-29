-- PURE: what each kind of building wants of a site, and the odds that follow. No engine globals and no module loads.
-- A sub-type (growth_config.tl, SUB_TYPES) is one entry of a list: the building type it belongs to, how strongly its sites
-- are pulled to the town centre, what it wants (a strength per want) and its share of the type by town size.
-- The odds of a site are its pull to the centre times one factor per want. A factor of 1 is neutral and none is ever 0 (or
-- negative), so no site is ruled out. How many buildings a town gets is not decided here.
local M : TownSiteNeeds = {}

-- The share of a type that sub-type `sub` draws in a town of `buildings` buildings: `shareSmall` up to `small` buildings,
-- `shareLarge` from `large`, evenly in between.
function M.share(sub : TownSubType, buildings : integer, small : number, large : number) : number
  local at = math.max(0, math.min(1, (buildings - small) / (large - small)))
  return sub.shareSmall + (sub.shareLarge - sub.shareSmall) * at
end

-- One sub-type of `kind` (1..3) drawn by share (`rand()` gives 0 up to but not including 1); nil when the list has none of that type.
function M.drawSubType(list : {TownSubType}, kind : integer, buildings : integer, small : number, large : number, rand : function() : number) : TownSubType
  local ofKind : {TownSubType} = {}
  local total : number = 0
  for _, sub in ipairs(list) do
    if sub.type == kind then
      ofKind[#ofKind + 1] = sub
      total = total + M.share(sub, buildings, small, large)
    end
  end
  local at = rand() * total
  for _, sub in ipairs(ofKind) do
    at = at - M.share(sub, buildings, small, large)
    if at < 0 then return sub end
  end
  return ofKind[#ofKind]
end

-- Where each site of `pool` stands among the pool on `values[i]` (higher is worse, e.g. noise): 0 for the lowest, 1 for the
-- highest, evenly by rank, sites with equal values sharing the middle of their ranks. A pool of one gives 0.5.
function M.ranks(values : {integer : number}, pool : {integer}) : {integer : number}
  local sorted : {integer} = {}
  for k, i in ipairs(pool) do sorted[k] = i end
  table.sort(sorted, function(a : integer, b : integer) : boolean
    if values[a] ~= values[b] then return values[a] < values[b] end
    return a < b
  end)
  local out : {integer : number} = {}
  local n = #sorted
  local k = 1
  while k <= n do
    local last = k
    while last < n and values[sorted[last + 1]] == values[sorted[k]] do last = last + 1 end
    local middle = n > 1 and ((k + last) / 2 - 1) / (n - 1) or 0.5
    for j = k, last do out[sorted[j]] = middle end
    k = last + 1
  end
  return out
end

-- The factors of one site for one sub-type; each is 1 when the sub-type has no such want or the value was not read.
function M.factors(sub : TownSubType, v : TownSiteValues, p : TownNeedsParams) : TownSiteFactors
  local w = sub.wants
  local f : TownSiteFactors = { pull = v.closeness ^ sub.pull, stop = 1, road = 1 + p.roadBonus * (w.fastRoads and not p.routes and v.fastRoad or v.road), shops = 1, homes = 1, quiet = 1, supply = 1, trip = 1 }
  -- A stop with room raises the odds by up to `stop`; an overcrowded one divides them by up to `crowdDivisor`, evenly from neutral.
  if v.stop >= 0 then
    f.stop = 1 + (w.stop or 0) * v.stop
  else
    f.stop = 1 + v.stop * (1 - 1 / sub.crowdDivisor)
  end
  if w.shops and v.shops then f.shops = 1 + w.shops * math.min(1, v.shops / p.shopsFull) end
  -- Many homes, few shops: by the homes' share of the homes and shops around. A count of shops would not do: these sites
  -- are next to a shop, and in a shopping street all of them have dozens nearby.
  if w.homesNotShops and v.homes and v.shops and v.homes > 0 then
    f.homes = 1 + w.homesNotShops * math.min(1, v.homes / p.homesFull) * v.homes / (v.homes + v.shops)
  end
  -- Noise: `quiet` times the odds for the quietest site and divided by it for the loudest, scaled by the noise sensitivity
  -- (0 removes it; the strength is `quiet` ^ sensitivity, at most `noiseCap`).
  if w.quiet and v.noiseRank then
    local strength = math.min(p.noiseCap, w.quiet ^ p.noiseSensitivity)
    f.quiet = strength ^ (1 - 2 * v.noiseRank)
  end
  if w.supply and v.supply then f.supply = 1 + w.supply * v.supply end
  if w.trip and v.trip then f.trip = v.trip end
  return f
end

function M.odds(sub : TownSubType, v : TownSiteValues, p : TownNeedsParams) : number
  local f = M.factors(sub, v, p)
  return f.pull * f.stop * f.road * f.shops * f.homes * f.quiet * f.supply * f.trip
end

return M
