-- PURE: how a depot steers where a town's industry goes, and a market where its shops go. No engine globals and no module loads.
-- Types are 1..3 = homes, shops, industry, as in type_steering.tl. Nothing here changes how much a town builds.
local M : TownDistricts = {}

-- Every log line about depots and markets starts with this.
M.PREFIX = "TDIST"

-- The building type each kind attracts.
M.TYPE_OF = { market = 2, depot = 3 }

function M.within(d : TownDistrict, x : number, y : number, radius : number) : boolean
  return (d.x - x) ^ 2 + (d.y - y) ^ 2 <= radius ^ 2
end

-- Whether a point is in the catchment of a depot or market (`kind`) that got at least `least` items.
function M.served(list : {TownDistrict}, kind : string, x : number, y : number, radius : number, least : integer) : boolean
  for _, d in ipairs(list) do
    if d.kind == kind and d.delivered >= least and M.within(d, x, y, radius) then return true end
  end
  return false
end

-- What standing in the catchment multiplies a site's odds by: from `bonusMin` without deliveries, evenly up to `bonusMax`
-- at `busy` delivered items or more.
function M.bonus(delivered : number, p : TownDistricts.Params) : number
  local share = math.max(0, math.min(1, delivered / p.busy))
  return p.bonusMin + (p.bonusMax - p.bonusMin) * share
end

-- The factor for a site of this type and the depot or market it comes from; 1 and nil outside every catchment.
-- Where catchments overlap the highest one counts, so several side by side do not add up.
function M.factor(list : {TownDistrict}, landUse : integer, x : number, y : number, p : TownDistricts.Params) : number, TownDistrict
  local best : number = 1
  local from : TownDistrict = nil
  for _, d in ipairs(list) do
    if M.TYPE_OF[d.kind] == landUse and M.within(d, x, y, p.radius) then
      local b = M.bonus(d.delivered, p)
      if from == nil or b > best then best, from = b, d end
    end
  end
  return best, from
end

-- Whether to turn a home into the first building of the type, and why not. `sameType` and `homes` count buildings in the
-- catchment; `shortfall` is above 0 when the town has built less of the type than its target.
function M.seedDecision(sameType : integer, shortfall : number, homes : integer) : boolean, string
  if sameType > 0 then return false, "its catchment already has a building of its type" end
  if shortfall <= 0 then return false, "waiting: the town wants no more of its type now" end
  if homes == 0 then return false, "no home of the town in its catchment" end
  return true, "seed"
end

-- The homes in the order they are tried: the lowest level first, then the nearest to the depot or market.
function M.homeOrder(d : TownDistrict, homes : {TownDistricts.Home}) : {TownDistricts.Home}
  local out : {TownDistricts.Home} = {}
  for i, h in ipairs(homes) do out[i] = h end
  local function far(h : TownDistricts.Home) : number return (h.x - d.x) ^ 2 + (h.y - d.y) ^ 2 end
  table.sort(out, function(a : TownDistricts.Home, b : TownDistricts.Home) : boolean
    if a.level ~= b.level then return a.level < b.level end
    return far(a) < far(b)
  end)
  return out
end

return M
