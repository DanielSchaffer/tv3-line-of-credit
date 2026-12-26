-- PURE: tunable settings. No engine globals.
local M = {}

-- Which target the demand is measured against: "weighted" or "unweighted".
-- Maps to computeWeightedTargetTownBuildingCapacityPerType / computeUnweightedTargetTownBuildingCapacityPerType.
M.TARGET_MODE = "weighted"

-- Diagnostic: when true each pill reads "<demand for TARGET_MODE>/<demand for the other target>", so
-- weighted and unweighted can be compared in game without the debug panel. Costs one extra call per refresh.
M.DEBUG_COMPARE = false

-- Seconds between recomputations per town label (the label is not recomputed every frame).
M.REFRESH_SECONDS = 5

return M
