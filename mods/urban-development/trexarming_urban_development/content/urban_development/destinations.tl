-- PURE: which places industry sites are scored against, and how much each counts: every town, weighted by the cargo it
-- wants and does not get. Kept apart from the route search, so another list of places can replace it.
local M : TownDestinations = {}

-- Demand minus supply over a town's cargo types, one list per land use.
function M.unmet(demands : {{CargoTypeSupplyDemand}}) : {number}
  local out : {number} = {}
  for i, list in ipairs(demands) do
    local sum = 0.0
    for _, d in ipairs(list) do sum = sum + math.max(0, d.demand - d.supply) end
    out[i] = sum
  end
  return out
end

-- Every town with unmet demand, the most first (a town with none would weigh nothing).
function M.choose(markets : {TownMarket}) : {TownMarket}
  local out : {TownMarket} = {}
  for _, market in ipairs(markets) do
    if market.weight > 0 then out[#out + 1] = market end
  end
  table.sort(out, function(a : TownMarket, b : TownMarket) : boolean
    if a.weight ~= b.weight then return a.weight > b.weight end
    return a.id < b.id
  end)
  return out
end

return M
