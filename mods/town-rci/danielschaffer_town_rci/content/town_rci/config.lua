-- PURE: tunable settings. No engine globals.
local M = {}

-- Which target the demand is measured against: "weighted" or "unweighted".
-- Maps to computeWeightedTargetTownBuildingCapacityPerType / computeUnweightedTargetTownBuildingCapacityPerType.
M.TARGET_MODE = "weighted"

-- Seconds between recomputations per town label (the label is not recomputed every frame).
M.REFRESH_SECONDS = 5

-- Land-use order of the engine's per-type tables (index 1..3 = RESIDENTIAL, COMMERCIAL, INDUSTRIAL).
M.LAND_USES = { "R", "C", "I" }

-- Number of building levels in the engine's per-type tables.
M.LEVELS = 4

return M
