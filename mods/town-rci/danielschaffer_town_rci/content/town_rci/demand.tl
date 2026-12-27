-- PURE: demand arithmetic and label text. No engine globals and no module loads,
-- because the engine cannot resolve dotted module names.
local M : TownRciDemand = {}

-- Land-use order of the engine's per-type tables (index 1..3 = RESIDENTIAL, COMMERCIAL, INDUSTRIAL).
M.LAND_USES = { "R", "C", "I" }

-- Number of building levels in the engine's per-type tables.
M.LEVELS = 4

-- perType: {landUse -> {level -> capacity}} as returned by compute*TownBuildingCapacityPerType.
-- Returns {r, c, i}: capacity summed over levels.
function M.totals(perType : {{integer}}) : {integer}
  local out : {integer} = {}
  for landUse = 1, #M.LAND_USES do
    local sum = 0
    local levels = perType[landUse]
    if levels then
      for level = 1, M.LEVELS do sum = sum + (levels[level] or 0) end
    end
    out[landUse] = sum
  end
  return out
end

-- Demand per land use = target capacity - built capacity. Negative means built above target.
function M.demand(targetPerType : {{integer}}, builtPerType : {{integer}}) : {integer}
  local target, built = M.totals(targetPerType), M.totals(builtPerType)
  local out = {}
  for landUse = 1, #M.LAND_USES do out[landUse] = target[landUse] - built[landUse] end
  return out
end

-- Demand against the target chosen by `mode` ("weighted" or "unweighted"); with `compare`, also against the other one.
-- getWeighted / getUnweighted return the per-type target tables and are called only when needed,
-- so the second engine call happens only when `compare` is true.
-- Returns {main = {r, c, i}, other = {r, c, i} or nil}.
function M.select(mode : string, compare : boolean, builtPerType : {{integer}}, getWeighted : function() : {{integer}}, getUnweighted : function() : {{integer}}) : TownRciDemand.Result
  local mainGet, otherGet = getWeighted, getUnweighted
  if mode == "unweighted" then mainGet, otherGet = getUnweighted, getWeighted end
  local out : TownRciDemand.Result = { main = M.demand(mainGet(), builtPerType) }
  if compare then out.other = M.demand(otherGet(), builtPerType) end
  return out
end

-- {"120", "45", "-3"}: one text per land use, in R, C, I order.
-- With `other` (demand against the other target) each text is "<demand>/<other>".
function M.texts(demand : {integer}, other : {integer}) : {string}
  local out = {}
  for landUse = 1, #M.LAND_USES do
    out[landUse] = tostring(demand[landUse])
    if other then out[landUse] = out[landUse] .. "/" .. tostring(other[landUse]) end
  end
  return out
end

return M
