-- Types shared by the Urban Development modules. Not shipped with the mod: tlconfig.lua puts this folder on
-- Teal's include path, and tealdef/all_def.tl loads it.

global record TownRciConfig
	TARGET_MODE : string
	DEBUG_COMPARE : boolean
	REFRESH_SECONDS : number
end

global record TownRciDemand
	record Result
		other : {integer}
		target : {integer}
		built : {integer}
	end

	LAND_USES : {string}
	LEVELS : integer
	totals : function({{integer}}) : {integer}
	demand : function({{integer}}, {{integer}}) : {integer}
	select : function(mode : string, compare : boolean, builtPerType : {{integer}}, getWeighted : function() : {{integer}}, getUnweighted : function() : {{integer}}) : TownRciDemand.Result
end

global record TownRciLabelLayout
	OVERLAP_WITH_GROWTH_BAR : integer
	GROWTH_BAR_SPACE : integer
	SUFFIX_GROWTH_BAR : string
	SUFFIX_NO_GROWTH_BAR : string
	tabOverlap : function(developmentActive : boolean) : integer
	suffix : function(developmentActive : boolean) : string
end

global record TownRciBars
	FULL_AT_FRACTION : number
	MET_BELOW_CAPACITY : integer
	STEPS : integer
	STEP_PX : integer
	BAR_WIDTH : integer
	LINE_OVERHANG : integer
	LINE_WIDTH : integer
	AXIS_PX : integer
	fraction : function(target : integer, built : integer) : number
	steps : function(target : integer, built : integer) : integer
	allSteps : function(targets : {integer}, built : {integer}) : {integer}
	split : function(steps : integer) : {integer}
	cells : function(steps : integer) : {string}
	sameView : function(a : TownRciDemand.Result, b : TownRciDemand.Result) : boolean
	tooltip : function(targets : {integer}, built : {integer}, names : {string}, other : {integer}) : string
end

-- Town growth control: settings, pure logic and saved state.
global record TownControlConfig
	SPEED_MULTIPLIER : number
	STEP_DAYS : number
	VISIT_DAYS : number
	MAX_TOWNS_PER_STEP : integer
	MAX_CALLS_PER_VISIT : integer
	FALLBACK_BUILDING_CAPACITY : number
	SEED_BUILDINGS : integer
	NEAR_BUILDING_RADIUS : number
	CENTRE_RADIUS : number
	MAX_HOPS : integer
	MAX_CANDIDATES : integer
	CLOSENESS_HALF_METRES : number
	STOP_RANGE_METRES : number
	NO_ROOM_FACTOR : number
	OVERCROWD_DIVISOR : number
	SUB_TYPES : {TownSubType}
	FALLBACK_SUB_TYPE : TownSubType
	TOWN_SMALL_BUILDINGS : number
	TOWN_LARGE_BUILDINGS : number
	NEAR_METRES : number
	NEAR_SHOPS_FULL : number
	NEAR_HOMES_FULL : number
	NOISE_CAP : number
	FREIGHT_RANGE_METRES : number
	SUPPLY_REFRESH_DAYS : number
	DISTRICT_RADIUS : number
	DISTRICT_BONUS_MIN : number
	DISTRICT_BONUS_MAX : number
	DISTRICT_BUSY_ITEMS : number
	DISTRICT_LOG_DAYS : number
	ROAD_BONUS : number
	ROAD_SENSITIVITY_CAP : number
	FREE_FLOW_RATIO : number
	FAST_ROAD_LIMIT : number
	USAGE_SAMPLE_MS : number
	USAGE_SKIP_MS : number
	USAGE_HALF_LIFE_MS : number
	USAGE_READS_PER_SAMPLE : integer
	STOP_SEARCH_RADIUS : number
	LINES_RECHECK_MS : number
	LINES_PER_SAMPLE : integer
	ROAD_LOCK_RADIUS : number
	DEVELOP_STREETS : boolean
	UPGRADE_BUILDINGS : boolean
	DENSITY_MIN_BUILDINGS : integer
	DENSITY_REACH_METRES : number
	DENSITY_STOP_SCORE : number
	DENSITY_SHOPS : integer
	DENSITY_DELIVERED : integer
	DENSITY_EXTRA_CALLS : integer
	LOG_DAYS : number
	TOP_UP_MISS_LIMIT : integer
	SLOW_MS : number
end

-- Wall-clock timing and the slow-step log (timing.tl).
global record TownTiming
	ms : function() : number
	slow : function(part : string, since : number, town? : Engine.Entity)
	get : function<T>(state : GameScriptState<T>) : T
	set : function<T>(state : GameScriptState<T>, s : T)
end

global record TownControlOption
	KEY : string
	DENSITY_KEY : string
	isOn : function(raw : any) : boolean
	isDensityOn : function(raw : any) : boolean
end

global record TownTarget
	MAX_TOWN_FRACTION : number
	MAX_TOWN_FRACTION_FROM : number
	MAX_MAP_FRACTION : number
	MAX_MAP_FRACTION_FROM : number
	mapClamp : function(x : number, a : number, b : number, c : number, d : number) : number
	rebalance : function(weights : {number}, minW : {number}, maxW : {number}) : {number}
	growthDue : function(initial : {number}, current : {number}, factor : number) : boolean, number
	step : function(current : {number}, usage : {number}, world : {number}, minWeight : number, newSum : number) : {number}
end

global record TownXp
	rawXp : function(amount : number, tier : integer) : integer
	accrue : function(carry : number, raw : number, factor : number) : integer, number
	passengerTier : function(fromKnown : boolean, fromIsTown : boolean, sameTown : boolean, neighbour : boolean) : integer
	percentageXp : function(currentLevelExp : number, nextLevelExp : number, amount : number) : integer
	checkTopUp : function(expected : number, actual : number, misses : integer, limit : integer) : integer, boolean
end

global record TownPace
	record Visit
		id : integer
		lastMs : number
	end

	callsNeeded : function(built : {number}, target : {number}, buildings : integer, fallbackCapacity : number, speed : number, maxCalls : integer) : integer
	settle : function(calls : integer, buildingsBefore : integer, buildingsNow : integer, held : integer) : integer, integer
	nextStreak : function(streak : integer, calls : integer, added : integer) : integer
	pickDue : function(towns : {Visit}, nowMs : number, intervalMs : number, maxCount : integer) : {integer}
	pickBatch : function(count : integer, cursor : integer, batch : integer) : {integer}, integer
end

global record TownRoads
	collect : function(seeds : {integer}, neighbours : function(integer) : {integer}, usable : function(integer) : boolean, maxHops : integer, maxCount : integer) : {integer}
end

global record TownControlLog
	record Summary
		date : string
		name : string
		xp : integer
		level : integer
		factor : number
		target : {number}
		built : {number}
		engineTarget : {number}
		buildings : integer
		calls : integer
		added : integer
		empty : integer
		streak : integer
		steered : integer
		unsteered : integer
		held : integer
		speed : number
	end

	PREFIX : string
	summaryLine : function(s : Summary) : string
	problem : function(text : string) : string
end

-- One town the mod controls (saved in the growth script state, keyed by the town entity).
global record TownControlEntry
	initial : {number}          -- initialLandUseCapacities when the mod took the town over (the base of the target); nil in old saves
	initialEstimated : boolean  -- initial was estimated from the live values, not captured
	landUse : {number}          -- the mod's target per land use (R, C, I), in capacity units
	takenAtMs : number
	confirmedOff : boolean      -- development was seen switched off
	lastMs : number             -- game time of the last visit
	xpPending : integer         -- experience worked out but not yet passed on
	xpCarry : number
	xpExpected : number         -- the base experience value we expect after our last pass-on
	xpMisses : integer
	seedCursor : integer
	roads : integer             -- country roads around the town: 0 not locked yet, 1 locks sent, 2 checked
	pendingCalls : integer      -- calls made at the last visit, not yet settled
	buildingsAtCall : integer
	calls : integer             -- all calls made
	added : integer             -- buildings those calls added
	empty : integer             -- calls that added no building
	streak : integer            -- visits in a row with calls (or no road) that added nothing; for a "needs more road" alert
	noRoad : integer            -- visits that wanted a building and found no road
	lastLogMs : number
	steered : integer           -- calls sent to a site whose nearest building is of a short type
	unsteered : integer         -- calls sent without that (no short type had a site)
	pendingHeld : integer       -- of pendingCalls, those sent with upgrades off by the density rule
	held : integer              -- all calls sent with upgrades off by the density rule
	lastDensityMs : number      -- game time of the last density line in the log
	heldPlaces : string         -- the places the density rule holds back (held_places.tl); nil until the first visit that looks
end

-- One stop near a controlled town (saved in the growth script state, keyed by the station entity).
global record TownStopRecord
	x : number
	y : number
	working : boolean       -- a local line with vehicles and no fatal problem serves it (set when its lines are looked at)
	room : number           -- 0 to 1, the most room of its local lines
	carries : {integer : boolean}  -- cargo type ids carried by its working lines, passengers excluded; nil in old saves
	classifiedMs : number   -- game time its lines were last looked at; nil when never
	share : number          -- running share of time full
	sampledMs : number      -- game time of the last reading folded into share; nil before the first
end

-- PURE: how a depot's output follows the deliveries around it (depot_rule.tl).
global record DepotRule
	-- One depot's or market's delivery counts, saved in the depots script's state.
	record Tally
		current : integer       -- deliveries since the last step
		buckets : {integer}     -- one per finished step, newest last, at most WINDOW_STEPS
	end

	PER_ITEM : number
	STEP_DAYS : integer
	WINDOW_STEPS : integer
	WINDOW_DAYS : integer
	WAIT_DAYS_AT_CAPACITY_1 : number
	MAX_WAIT_DAYS : number

	newTally : function() : Tally
	add : function(tally : Tally)
	delivered : function(tally : Tally) : integer
	closeStep : function(tally : Tally) : integer
	output : function(delivered : integer) : number
	waitDays : function(productivity : number, capacity : integer) : number
	productivity : function(delivered : integer, batch : integer, capacity : integer) : number
	triggerWanted : function(delivered : integer) : integer
	nearest : function(sites : {TownDistrict}, kind : string, x : number, y : number, radius : number) : integer
end

-- A depot or market, as the depots script publishes it in its script state (`districts`).
global record TownDistrict
	entity : integer        -- the INDUSTRY entity
	kind : string           -- "depot" or "market"
	x : number
	y : number
	delivered : integer     -- items delivered in the window: inputs to the industry around a depot, the product to a market
end

-- PURE: the seed decision and the odds near depots and markets (districts.tl).
global record TownDistricts
	record Params
		radius : number
		bonusMin : number
		bonusMax : number
		busy : number
	end
	record Home
		con : integer
		x : number
		y : number
		level : integer
	end
	PREFIX : string
	TYPE_OF : {string : integer}
	served : function(list : {TownDistrict}, kind : string, x : number, y : number, radius : number, least : integer) : boolean
	within : function(d : TownDistrict, x : number, y : number, radius : number) : boolean
	bonus : function(delivered : number, p : Params) : number
	factor : function(list : {TownDistrict}, landUse : integer, x : number, y : number, p : Params) : number, TownDistrict
	seedDecision : function(sameType : integer, shortfall : number, homes : integer) : boolean, string
	homeOrder : function(d : TownDistrict, homes : {Home}) : {Home}
end

-- One home turned into a shop or industry building (saved in the growth script state, keyed by the depot or market).
global record TownDistrictSeed
	phase : string          -- sent (swap sent), needs (cargo needs sent), placed, failed
	kind : string
	district : integer
	town : integer
	landUse : integer       -- 2 shops, 3 industry
	con : integer           -- the construction; its id may change with the swap
	x : number
	y : number
	file : string           -- what the home becomes
	sentMs : number
	needsMs : number
	balance : number        -- the player's, at the last look before the swap was seen; nil when money is infinite
	witness : integer       -- construction of the town's own nearest building of the type at the time of the swap
	compared : boolean      -- logged beside a building the town built near it
	nextLogMs : number
end

global record TownDistrictState
	seen : {string : boolean}           -- depots and markets already logged
	notes : {string : string}           -- last logged reason for no seed, per depot or market and town
	seeds : {string : TownDistrictSeed}
end

global record TownControlState
	districts : TownDistrictState
	version : integer
	towns : {Engine.Entity : TownControlEntry}
	stops : {integer : TownStopRecord}
	usageMs : number        -- game time of the last stop sample (the gate for the one copy that samples)
	searchCursor : integer  -- which controlled town the next sample searches around
	topUpBroken : boolean
	lockedRoads : {string : boolean}   -- country road sections the mod locked, by their two nodes "low:high"
end

global record TownRoadLock
	open : function(x : number, y : number, radius : number) : {Engine.Entity}
	lock : function(x : number, y : number, radius : number, locked : {string : boolean}, save : function()) : integer, string
	unlock : function(locked : {string : boolean}) : integer, string
end

global record TownControlStateLogic
	fresh : function(version : integer) : TownControlState
	migrate : function(s : TownControlState, current : integer) : TownControlState
	startSession : function(s : TownControlState)
	giveBackExperience : function(pending : integer, passOnBroken : boolean, baseRecordExists : boolean) : integer
	initialFor : function(wanted : {number}, sizeFactors : {number}) : {integer}
	giveBackInitial : function(built : {number}, sizeFactors : {number}, saved : {number} | nil) : {integer}
	giveEachBack : function(list : {Engine.Entity}, giveOne : function(Engine.Entity)) : {Engine.Entity}, {{Engine.Entity, string}}
	saveOnError : function(s : TownControlState, save : function(TownControlState), fn : function())
	estimateInitial : function(live : {number}, sizeFactors : {number}) : {number}
end

global record TownSiteScore
	closeness : function(distance : number, scale : number) : number
	stopScore : function(share : number, room : number, noRoomFloor : number) : number
	bestStop : function(x : number, y : number, stops : {TownStopRecord}, range : number, noRoomFloor : number) : number
	roadValue : function(lowestRatio : number | nil, freeAt : number) : number
	roadBonus : function(base : number, sensitivity : number, cap : number) : number
	pick : function(weights : {number}, count : integer, rand : function() : number) : {integer}
end

global record TownBuildingSite
	x : number
	y : number
	type : integer   -- 1..3 = homes, shops, industry
end

-- What a kind of building wants of a site (growth_config.tl, SUB_TYPES).
global record TownSubType
	record Wants
		stop : number            -- a stop with room raises the odds by up to 1 + this
		shops : number           -- shops nearby: up to 1 + this
		homesNotShops : number   -- many homes and few shops nearby: up to 1 + this
		quiet : number           -- noise: this times the odds for the quietest site, divided by it for the loudest (at Normal sensitivity)
		supply : number          -- freight supply: up to 1 + this
		fastRoads : boolean      -- the road factor uses fastRoad instead of road
	end

	name : string
	type : integer           -- 1 homes, 2 shops, 3 industry (0 for the fallback)
	pull : number            -- closeness to the centre is raised to this power
	crowdDivisor : number    -- an overcrowded stop divides the odds by up to this
	shareSmall : number      -- share of its type in the smallest towns
	shareLarge : number      -- and in the largest
	wants : Wants
end

-- What was read at one site; a field is nil when it was not read.
global record TownSiteValues
	closeness : number
	stop : number            -- the best stop's score, -1 to 1
	road : number            -- 0 to 1
	fastRoad : number        -- 0..1, how fast traffic moves (free flow and speed limit)
	shops : number           -- count within NEAR_METRES
	homes : number
	noiseRank : number       -- 0 the quietest of the pool, 1 the loudest
	supply : number          -- 1 when supplied, else 0
end

global record TownNeedsParams
	roadBonus : number
	shopsFull : number
	homesFull : number
	noiseSensitivity : number
	noiseCap : number
end

global record TownSiteFactors
	pull : number
	stop : number
	road : number
	shops : number
	homes : number
	quiet : number
	supply : number
end

global record TownSiteNeeds
	share : function(sub : TownSubType, buildings : integer, small : number, large : number) : number
	drawSubType : function(list : {TownSubType}, kind : integer, buildings : integer, small : number, large : number, rand : function() : number) : TownSubType
	ranks : function(values : {integer : number}, pool : {integer}) : {integer : number}
	factors : function(sub : TownSubType, v : TownSiteValues, p : TownNeedsParams) : TownSiteFactors
	odds : function(sub : TownSubType, v : TownSiteValues, p : TownNeedsParams) : number
end

global record TownPick
	site : integer           -- index of the site
	type : integer           -- the type drawn (1..3), 0 when the call was not aimed at a type
	steered : boolean
	upgrades : boolean       -- its call may upgrade buildings; set by the growth script (density.tl)
end

-- PURE: what a place needs before its buildings may go up a level, and the log lines about it (density.tl).
global record TownDensity
	record Building
		type : integer       -- 1..3 = homes, shops, industry
		level : integer      -- 1..4
	end
	PREFIX : string
	NEEDS : {{{string}}}     -- per type and level
	NEED_NAMES : {string}
	TYPE_NAMES : {string}
	missing : function(reach : {Building}, has : function(string) : boolean) : {string}
	levelText : function(levels : {integer}) : string
	requestLine : function(town : string, type : integer, x : number, y : number, reach : {Building}, missing : {string}) : string
	townLine : function(town : string, levels : {integer}, missingPerSite : {{string}}) : string
end

-- PURE: the places the density rule holds back, as kept in the growth script state (held_places.tl).
global record TownHeldPlaces
	record Place
		x : number
		y : number
		type : integer       -- of the nearest building: 1..3 = homes, shops, industry; 0 = none
		missing : {string}   -- density.NEED_NAMES
	end
	encode : function(places : {Place}) : string
	decode : function(text : string) : {Place}
	update : function(text : string, places : {Place}) : string
	lacking : function(places : {Place}, need : string) : {Place}
end

global record TownTypeSteering
	shortfalls : function(target : {number}, built : {number}) : {number}
	nearestTypes : function(points : {Vec2f}, buildings : {TownBuildingSite}) : {integer}
	choose : function(siteTypes : {integer}, shortfall : {number}, count : integer, rand : function() : number, weigh : (function(integer, {integer}) : (function(integer) : number)), enough? : function(TownPick) : boolean) : {TownPick}
end

global record TownStopUsage
	observe : function(rec : TownStopRecord, nowMs : number, full : boolean, halfLifeMs : number)
	pickRead : function(stops : {integer : TownStopRecord}, max : integer) : {integer}
	pickClassify : function(stops : {integer : TownStopRecord}, nowMs : number, refreshMs : number, max : integer) : {integer}
	classified : function(rec : TownStopRecord, nowMs : number, working : boolean, room : number, carries : {integer : boolean})
end

-- Engine side of the site scoring: stop sampling and road readings.
global record TownTransportReader
	sample : function(s : TownControlState, now : number, controlled : {Engine.Entity}, allTowns : {Engine.Entity})
	roadRatio : function(edge : Engine.Entity) : number | nil, number | nil
end

-- ENGINE: reads depots and markets, sends the swaps and logs what they did (district_seeds.tl).
global record TownDistrictSeeds
	record Visit
		s : TownControlState
		now : number
		town : Engine.Entity
		list : {TownDistrict}
		buildings : {Engine.Entity}        -- the town's
		allBuildings : {Engine.Entity : {Engine.Entity}}
		shortfall : {number}
		siteOf : function(Engine.Entity) : TownBuildingSite
	end
	read : function() : {TownDistrict}
	notePlaced : function(s : TownControlState, list : {TownDistrict}, buildings : {Engine.Entity : {Engine.Entity}}, siteOf : function(Engine.Entity) : TownBuildingSite)
	visit : function(v : Visit) : boolean
	follow : function(s : TownControlState, now : number, restoreTargets : function(integer)) : boolean
end

global record TownReputationHook
  record ScriptRef
    fileName : string
  end

  -- What town.gs.lua and the other game script resources return from data().
  record GameScriptDesc
    updateScript : ScriptRef
    handleEventScript : ScriptRef
  end

  runFn : function(captureParams : any)
end
