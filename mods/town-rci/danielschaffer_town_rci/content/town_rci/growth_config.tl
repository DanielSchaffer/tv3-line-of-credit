-- PURE: settings for the town growth experiment (town-growth-test). No engine globals.
-- Edit, save, then reload the save to apply. Off by default.
local M : TownGrowthTestConfig = {
  -- Master switch. false: the experiment does nothing, and if it had turned development off it turns it back on.
  ENABLED = false,

  -- Exact name of the one town to test, as shown on its label ("" = none). Other towns are never touched.
  TOWN_NAME = "",

  -- true: switch the town's own development off and drive it from here (the experiment).
  -- false: leave development on and only add the extra DevelopAt calls (comparison).
  DEVELOPMENT_OFF = true,

  -- Game days between cycles.
  INTERVAL_DAYS = 10,

  -- Trigger points per cycle, taken in turn along the town's street segments.
  BATCH_SIZE = 5,

  -- Street segments within this many metres of the town centre count as the town's streets.
  TOWN_RADIUS = 400,

  -- Arguments of makeTownDevelopAtCmd(position, developStreets, upgradeBuildings).
  DEVELOP_STREETS = false,
  UPGRADE_BUILDINGS = true,

  -- Only with DEVELOPMENT_OFF: the base growth script stops raising the town's size while development is off, so raise it here.
  DRIVE_SIZE = true,
  -- Every Nth cycle is a size-only cycle with no DevelopAt calls, so the log shows whether a size update alone adds streets.
  SIZE_EVERY_N_CYCLES = 3,
  -- Fraction each size factor grows by on a size cycle (0.02 = 2 %).
  SIZE_STEP = 0.02,
  -- Stop raising once the size is this fraction above where the test started (0.3 = 30 %).
  SIZE_MAX_GAIN = 0.3,
}

return M
