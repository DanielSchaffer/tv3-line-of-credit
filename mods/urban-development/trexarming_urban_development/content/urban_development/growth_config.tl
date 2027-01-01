-- PURE: tunable settings of the town growth control. No engine globals. Edit, then reload the save.
-- The on/off switch is not here: it is a mod option saved with each save (mod.json "params", growth_option.tl).
-- Strengths of what each sub-type wants (see SUB_TYPES below). A want raises the odds of a site by up to 1 + the number
-- (so 2 is up to 3 times), except the noise want, which is the factor itself: x3 for the quietest site, divided by 3 for the loudest.
local STOP_STRONG <const> = 2          -- a stop with room: up to x3
local STOP_WEAK <const> = 0.5          -- up to x1.5
local STOP_FAINT <const> = 0.25        -- up to x1.25
local SHOPS_NEAR <const> = 1           -- shops within NEAR_METRES: up to x2
local HOMES_NOT_SHOPS <const> = 2      -- many homes and few shops within NEAR_METRES: up to x3
local QUIET <const> = 3                -- quieter than the town's other sites, at Normal noise sensitivity
local SUPPLY <const> = 2               -- freight supply for industry: up to x3
local OVERCROWD_DIVISOR <const> = 1.5  -- an overcrowded stop divides the odds of homes and shops by up to this

local M : TownControlConfig = {
  -- Speed multiplier for how many buildings a town may be given per visit (the cap MAX_CALLS_PER_VISIT times this).
  -- The pace itself comes from the target, so this only limits how fast a town catches up. 1 = default.
  SPEED_MULTIPLIER = 1,

  -- Game time between work steps; a step visits the towns that are due.
  STEP_DAYS = 0.5,
  -- A town is visited at most this often, and a step visits at most MAX_TOWNS_PER_STEP towns.
  VISIT_DAYS = 3,
  MAX_TOWNS_PER_STEP = 1,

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

  -- Country roads within this many metres of a town's centre are locked when the mod takes the town over, so its
  -- buildings' calls do not turn them into town streets (road_lock.tl).
  ROAD_LOCK_RADIUS = 1500,

  -- Where a town builds: the odds of a street segment are its pull to the centre times a factor per want (SUB_TYPES below,
  -- site_needs.tl); nothing is ever ruled out. Closeness is 1 at the centre and half at CLOSENESS_HALF_METRES.
  CLOSENESS_HALF_METRES = 300,
  -- A local stop with a working line counts for a segment within STOP_RANGE_METRES; the best one counts. Its score by
  -- share of time full: 1 at 0, 0 at half, -1 at 1. A positive score raises the odds by the sub-type's stop want (up to 3
  -- times for a strong one at 1), lowered by up to NO_ROOM_FACTOR when all its lines have no room (never a penalty). A negative
  -- score divides the site's whole odds, roads included, by up to the sub-type's crowdDivisor (at -1), evenly in between.
  STOP_RANGE_METRES = 250,
  NO_ROOM_FACTOR = 0.3,
  OVERCROWD_DIVISOR = OVERCROWD_DIVISOR,
  -- The road value is the lowest car-lane speed ratio (current speed over the limit) over FREE_FLOW_RATIO, at most 1:
  -- an empty street reads about 0.67 (measured in play). Roads raise the odds of every sub-type by up to 1 + ROAD_BONUS.
  ROAD_BONUS = 1,
  FREE_FLOW_RATIO = 0.67,
  -- A sub-type that wants fast roads (industry) reads the lowest car-lane speed itself instead: full for a free-flowing street
  -- with this speed limit (metres per second; 27.78 is 100 km/h, the slowest highway) or faster, less for a slower or jammed
  -- one. Shipped speed limits: town streets 30 to 60 km/h, country roads 60 and 80, highways 100 and 120 (street templates).
  FAST_ROAD_LIMIT = 27.78,
  -- A part of the growth control's work that takes longer (real time) is logged (timing.tl).
  SLOW_MS = 30,
  -- The Traffic Sensitivity setting (a multiplier, 0 Off to 3 Extreme, 1 Normal) scales ROAD_BONUS for the town, but at
  -- most to ROAD_SENSITIVITY_CAP times.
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

  -- Location needs. The odds of a site are its pull to the centre times one factor per want of the sub-type drawn for the
  -- request (site_needs.tl): `pull` is the power closeness is raised to (1 as before, 0 for none); `crowdDivisor` is how far an
  -- overcrowded stop divides the odds (1 for never); the share is of the building type, in the smallest and the largest towns.
  -- Wants: stop (best stop nearby has room), shops (shops nearby), homesNotShops (many homes and few shops nearby), quiet
  -- (noise rank among the candidates), supply (freight supply), fastRoads (the road factor counts speed, not only free flow).
  -- Roads work for every sub-type (ROAD_BONUS, Traffic Sensitivity).
  -- To add a sub-type, add an entry; type is 1 homes, 2 shops, 3 industry.
  SUB_TYPES = {
    { name = "city homes", type = 1, pull = 1, crowdDivisor = OVERCROWD_DIVISOR, shareSmall = 1 / 3, shareLarge = 2 / 3,
      wants = { stop = STOP_STRONG, shops = SHOPS_NEAR } },
    { name = "quiet homes", type = 1, pull = 0.5, crowdDivisor = OVERCROWD_DIVISOR, shareSmall = 2 / 3, shareLarge = 1 / 3,
      wants = { quiet = QUIET, stop = STOP_WEAK } },
    { name = "centre shops", type = 2, pull = 1, crowdDivisor = OVERCROWD_DIVISOR, shareSmall = 1 / 3, shareLarge = 2 / 3,
      wants = { stop = STOP_STRONG } },
    { name = "neighbourhood shops", type = 2, pull = 0, crowdDivisor = OVERCROWD_DIVISOR, shareSmall = 2 / 3, shareLarge = 1 / 3,
      wants = { homesNotShops = HOMES_NOT_SHOPS, stop = STOP_WEAK } },
    { name = "industry", type = 3, pull = 0.25, crowdDivisor = 1, shareSmall = 1, shareLarge = 1,
      wants = { supply = SUPPLY, stop = STOP_FAINT, fastRoads = true } },
  },
  -- Used when no short type has a site (calls are then not aimed at a type): pull as before and a stop with room.
  FALLBACK_SUB_TYPE = { name = "any", type = 0, pull = 1, crowdDivisor = OVERCROWD_DIVISOR, shareSmall = 1, shareLarge = 1,
    wants = { stop = STOP_STRONG } },
  -- Town size for the shares: buildings in the town at which the small-town and the large-town share apply.
  TOWN_SMALL_BUILDINGS = 50,
  TOWN_LARGE_BUILDINGS = 1500,
  -- "Nearby" and when it counts as full: shops within NEAR_METRES of a site, at NEAR_SHOPS_FULL of them the city homes' want
  -- is at full strength; NEAR_HOMES_FULL homes count as "many" for neighbourhood shops.
  NEAR_METRES = 300,
  NEAR_SHOPS_FULL = 40,
  NEAR_HOMES_FULL = 30,
  -- The noise sensitivity (a multiplier, 0 Off, 1 Normal) scales the noise want, but never above NOISE_CAP times / below 1/NOISE_CAP.
  NOISE_CAP = 5,
  -- Freight: a station with a working line carrying a cargo the town's industry needs supplies sites within
  -- FREIGHT_RANGE_METRES of it. Whether the nearest industry is being supplied is read again after SUPPLY_REFRESH_DAYS.
  FREIGHT_RANGE_METRES = 200,
  SUPPLY_REFRESH_DAYS = 7,

  -- Depots and markets (districts.tl). A site for industry within DISTRICT_RADIUS of a depot, or for shops within it of a market, has
  -- its odds multiplied by DISTRICT_BONUS_MIN without deliveries, evenly up to DISTRICT_BONUS_MAX at DISTRICT_BUSY_ITEMS items
  -- delivered in the window (depot_rule.tl, 60 days; a depot with one busy truck line saw about 40).
  DISTRICT_RADIUS = 300,
  DISTRICT_BONUS_MIN = 2,
  DISTRICT_BONUS_MAX = 5,
  DISTRICT_BUSY_ITEMS = 40,
  -- Game days between the log lines that compare a seed with the town's own buildings.
  DISTRICT_LOG_DAYS = 30,

  -- Density needs (density.tl): what a place must have before its buildings may go up a level. A town with fewer buildings than
  -- DENSITY_MIN_BUILDINGS is exempt. New towns start with about 35 to 50 buildings, and in the growth measurement the towns that
  -- grew had 162 or more, those that stood still 127 or fewer: 100 lets a village roughly double before it needs a plan.
  DENSITY_MIN_BUILDINGS = 100,
  -- An upgrade can hit any building this near to the requested point: requests at a road hit buildings 11 to 39 m away, requests
  -- at a building 0 to 25 m (seen in the density and Bootle test runs).
  DENSITY_REACH_METRES = 40,
  -- "Local stop with room": the best stop score within STOP_RANGE_METRES must be above this. NO_ROOM_FACTOR is the most a stop
  -- can score whose lines are all full, so such a stop never counts, nor does one that is full half the time.
  DENSITY_STOP_SCORE = 0.3,
  -- "Shops nearby": this many within NEAR_METRES, enough for a small local centre (NEAR_SHOPS_FULL is a busy one).
  DENSITY_SHOPS = 5,
  -- "Supplied" market and "active" depot: this many items delivered in the window (depot_rule.tl, 60 days).
  DENSITY_DELIVERED = 1,
  -- Held-back requests often build nothing, so a visit goes on drawing sites until MAX_CALLS_PER_VISIT of them may upgrade, but
  -- sends at most this many calls more, and never more than the buildings the town is short of.
  DENSITY_EXTRA_CALLS = 4,

  -- Arguments of makeTownDevelopAtCmd(position, developStreets, upgradeBuildings). Streets stay off.
  DEVELOP_STREETS = false,
  UPGRADE_BUILDINGS = true,

  -- Game days between the per-town summary lines in the log.
  LOG_DAYS = 30,

  -- Passing experience on: how many checks in a row may find it missing before the mod stops trying.
  TOP_UP_MISS_LIMIT = 3,
}

return M
