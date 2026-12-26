-- PURE: tunable settings. No engine globals.
local M = {}

-- Which target the demand is measured against: "weighted" or "unweighted".
-- Maps to computeWeightedTargetTownBuildingCapacityPerType / computeUnweightedTargetTownBuildingCapacityPerType.
M.TARGET_MODE = "weighted"

-- Seconds between recomputations per town label (the label is not recomputed every frame).
M.REFRESH_SECONDS = 5

return M
