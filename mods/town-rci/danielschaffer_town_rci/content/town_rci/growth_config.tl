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

  -- Where a town builds: the odds of a street segment are closeness x (1 + STOP_BONUS x stop score + ROAD_BONUS x road
  -- value); nothing is ever ruled out. Closeness is 1 at the centre and half at CLOSENESS_HALF_METRES.
  CLOSENESS_HALF_METRES = 300,
  -- A local stop with a working line counts for a segment within STOP_RANGE_METRES; the best one counts. Its score by
  -- share of time full: 1 at 0, 0 at half, -1 at 1. A positive score adds STOP_BONUS x score (3 times the odds at 1),
  -- lowered by up to NO_ROOM_FACTOR when all its lines have no room (never a penalty). A negative score divides the
  -- site's whole odds, roads included, by up to OVERCROWD_DIVISOR (at -1), evenly in between.
  STOP_RANGE_METRES = 250,
  STOP_BONUS = 2,
  NO_ROOM_FACTOR = 0.3,
  OVERCROWD_DIVISOR = 1.5,
  -- The road value is the lowest car-lane speed ratio (current speed over the limit) over FREE_FLOW_RATIO, at most 1:
  -- an empty street reads about 0.67 (measured in play). The bonus is smaller than STOP_BONUS.
  ROAD_BONUS = 1,
  FREE_FLOW_RATIO = 0.67,
  -- The Traffic Sensitivity setting (a multiplier, 0 Off to 3 Extreme, 1 Normal) scales ROAD_BONUS for the town, but at
  -- most to ROAD_SENSITIVITY_CAP times, so the road bonus stays below STOP_BONUS.
  ROAD_SENSITIVITY_CAP = 1.5,

  -- Stop usage: one sample of every counted stop each USAGE_SAMPLE_MS of play time (by one copy of the script; at most
  -- USAGE_READS_PER_SAMPLE stops per sample, the longest unread first), nothing in the first USAGE_SKIP_MS after a load.
  -- The share of time full halves its weight of old readings every USAGE_HALF_LIFE_MS (10 minutes of play).
  USAGE_SAMPLE_MS = 12000,
  USAGE_SKIP_MS = 60000,
  USAGE_HALF_LIFE_MS = 600000,
  USAGE_READS_PER_SAMPLE = 40,
  -- Looking for stops: each sample searches STOP_SEARCH_RADIUS around one controlled town's centre (towns in turn), enough
  -- to reach the edge of a big town.
  STOP_SEARCH_RADIUS = 1200,
  -- Which lines a stop has, whether they work and how much room they have is looked at again when the last look is at least
  -- LINES_RECHECK_MS old, for at most LINES_PER_SAMPLE stops per sample (the line calls are the costly ones). So a full
  -- pass takes records / LINES_PER_SAMPLE samples: 500 stops take about 10 minutes.
  LINES_RECHECK_MS = 60000,
  LINES_PER_SAMPLE = 10,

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
