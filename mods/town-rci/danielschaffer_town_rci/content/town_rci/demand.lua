-- PURE: demand arithmetic and label text. No engine globals.
local config = require "town_rci.config"

local M = {}

-- perType: {landUse -> {level -> capacity}} as returned by compute*TownBuildingCapacityPerType.
-- Returns {r, c, i}: capacity summed over levels.
function M.totals(perType)
  local out = {}
  for landUse = 1, #config.LAND_USES do
    local sum = 0
    local levels = perType[landUse]
    if levels then
      for level = 1, config.LEVELS do sum = sum + (levels[level] or 0) end
    end
    out[landUse] = sum
  end
  return out
end

-- Demand per land use = target capacity - built capacity. Negative means built above target.
function M.demand(targetPerType, builtPerType)
  local target, built = M.totals(targetPerType), M.totals(builtPerType)
  local out = {}
  for landUse = 1, #config.LAND_USES do out[landUse] = target[landUse] - built[landUse] end
  return out
end

-- "R 120  C 45  I -3"
function M.format(demand)
  local parts = {}
  for landUse, name in ipairs(config.LAND_USES) do
    parts[#parts + 1] = name .. " " .. tostring(demand[landUse])
  end
  return table.concat(parts, "  ")
end

return M
