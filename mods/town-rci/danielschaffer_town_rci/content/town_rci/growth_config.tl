-- PURE: tunable settings of the town growth control. No engine globals. Edit, then reload the save.
-- The on/off switch is not here: it is a mod option saved with each save (mod.json "params", growth_option.tl).
local M : TownControlConfig = {
  -- Speed multiplier for how many buildings a town may be given per visit (the cap MAX_CALLS_PER_VISIT times this).
  -- The pace itself comes from the target, so this only limits how fast a town catches up. 1 = default.
  SPEED_MULTIPLIER = 1,

  -- Game time between work steps; a step visits the towns that are due.
  STEP_DAYS = 0.5,
  -- A town is visited at most this often, and a step visits at most MAX_TOWNS_PER_STEP towns.
  VISIT_DAYS = 3,
  MAX_TOWNS_PER_STEP = 2,

  -- Most makeTownDevelopAtCmd calls for one town in one visit, before SPEED_MULTIPLIER.
  MAX_CALLS_PER_VISIT = 4,
  -- Capacity of one building when the town has none yet.
  FALLBACK_BUILDING_CAPACITY = 12,

  -- Roads: buildings sampled per visit (taken in turn), metres around each, metres around the town centre,
  -- how many connected segments to follow from those, and the most segments kept.
  SEED_BUILDINGS = 24,
  NEAR_BUILDING_RADIUS = 60,
  CENTRE_RADIUS = 150,
  MAX_HOPS = 6,
  MAX_CANDIDATES = 120,

  -- Arguments of makeTownDevelopAtCmd(position, developStreets, upgradeBuildings). Streets stay off.
  DEVELOP_STREETS = false,
  UPGRADE_BUILDINGS = true,

  -- Game days between the per-town summary lines in the log.
  LOG_DAYS = 30,

  -- Growth measurement (TGMEAS lines, also with the option off): days between samples of one town, days
  -- between measuring steps, the most buildings read per step (the work of one sample is spread over steps), how
  -- far apart (metres) a removed and an added building may be and still count as one plot when they share no
  -- parcel, and the two radii (metres) around the town centre in which street segments are counted.
  MEASURE_DAYS = 10,
  MEASURE_STEP_DAYS = 0.1,
  MEASURE_READS_PER_STEP = 250,
  PLOT_TOLERANCE = 6,
  STREET_RADIUS_NEAR = 400,
  STREET_RADIUS_FAR = 1000,

  -- Passing experience on: how many checks in a row may find it missing before the mod stops trying.
  TOP_UP_MISS_LIMIT = 3,
}

return M
