-- PURE: tunable settings. No engine globals.
local M : TownRciConfig = {
  -- Which target the demand is measured against: "weighted" or "unweighted".
  -- Maps to computeWeightedTargetTownBuildingCapacityPerType / computeUnweightedTargetTownBuildingCapacityPerType.
  TARGET_MODE = "weighted",

  -- Diagnostic: when true each pill reads "<demand for TARGET_MODE>/<demand for the other target>", so
  -- weighted and unweighted can be compared on the label. Costs one extra call per refresh.
  DEBUG_COMPARE = false,

  -- Seconds between recomputations per town label (the label is not recomputed every frame).
  REFRESH_SECONDS = 5,
}

return M
