-- Types shared by the Town RCI Display modules. Not shipped with the mod: tlconfig.lua puts this folder on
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
	STOP_BONUS : number
	NO_ROOM_FACTOR : number
	OVERCROWD_DIVISOR : number
	ROAD_BONUS : number
	ROAD_SENSITIVITY_CAP : number
	FREE_FLOW_RATIO : number
	USAGE_SAMPLE_MS : number
	USAGE_SKIP_MS : number
	USAGE_HALF_LIFE_MS : number
	USAGE_READS_PER_SAMPLE : integer
	STOP_SEARCH_RADIUS : number
	LINES_RECHECK_MS : number
	LINES_PER_SAMPLE : integer
	DEVELOP_STREETS : boolean
	UPGRADE_BUILDINGS : boolean
	LOG_DAYS : number
	TOP_UP_MISS_LIMIT : integer
end

global record TownControlOption
	KEY : string
	isOn : function(raw : any) : boolean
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
	settle : function(calls : integer, buildingsBefore : integer, buildingsNow : integer) : integer, integer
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
end

-- One stop near a controlled town (saved in the growth script state, keyed by the station entity).
global record TownStopRecord
	x : number
	y : number
	working : boolean       -- a local line with vehicles and no fatal problem serves it (set when its lines are looked at)
	room : number           -- 0 to 1, the most room of its local lines
	classifiedMs : number   -- game time its lines were last looked at; nil when never
	share : number          -- running share of time full
	sampledMs : number      -- game time of the last reading folded into share; nil before the first
end

global record TownControlState
	version : integer
	towns : {Engine.Entity : TownControlEntry}
	stops : {integer : TownStopRecord}
	usageMs : number        -- game time of the last stop sample (the gate for the one copy that samples)
	searchCursor : integer  -- which controlled town the next sample searches around
	topUpBroken : boolean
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
	odds : function(closeness : number, stopScore : number, roadValue : number, stopBonus : number, roadBonus : number, overcrowdDivisor : number) : number
	pick : function(weights : {number}, count : integer, rand : function() : number) : {integer}
end

global record TownBuildingSite
	x : number
	y : number
	type : integer   -- 1..3 = homes, shops, industry
end

global record TownTypeSteering
	shortfalls : function(target : {number}, built : {number}) : {number}
	nearestTypes : function(points : {Vec2f}, buildings : {TownBuildingSite}) : {integer}
	choose : function(weights : {number}, siteTypes : {integer}, shortfall : {number}, count : integer, rand : function() : number) : {integer}, {boolean}
end

global record TownStopUsage
	observe : function(rec : TownStopRecord, nowMs : number, full : boolean, halfLifeMs : number)
	pickRead : function(stops : {integer : TownStopRecord}, max : integer) : {integer}
	pickClassify : function(stops : {integer : TownStopRecord}, nowMs : number, refreshMs : number, max : integer) : {integer}
	classified : function(rec : TownStopRecord, nowMs : number, working : boolean, room : number)
end

-- Engine side of the site scoring: stop sampling and road readings.
global record TownTransportReader
	sample : function(s : TownControlState, now : number, controlled : {Engine.Entity}, allTowns : {Engine.Entity})
	roadRatio : function(edge : Engine.Entity) : number | nil
end

-- Delivery-probe test build: one shop's candidate readings.
global record DeliveryProbeShop
	id : integer
	listInfo : string       -- TOWN_BUILDING.stockList and which of building and list have STOCK_LIST
	x : integer
	y : integer
	level : integer
	capacity : integer
	inCatchment : boolean
	stationDist : integer   -- metres to the nearest station catching shops of the town; -1 when there is none
	values : {string : number}
end

global record DeliveryProbeTally
	inNonZero : integer
	inRead : integer
	inSum : number
	outNonZero : integer
	outRead : integer
	outSum : number
end

global record DeliveryProbeState
	startMs : number
	nextLogMs : number
	readings : integer
	town : integer               -- the town read; -1 when none qualifies
	done : boolean
	events : {integer : integer}     -- OnCalcTicketPrice items by stockListEntity (town buildings only)
	townItems : {integer : integer}  -- items to town buildings, by town
	totals : {string : integer}      -- batches, items, townBuilding, industry, other, noStock
end

global record DeliveryProbe
	PREFIX : string
	BUILD : string
	CANDIDATES : {string}
	keys : function(shops : {DeliveryProbeShop}) : {string}
	tally : function(shops : {DeliveryProbeShop}) : {string : DeliveryProbeTally}
	tallyLines : function(town : integer, shops : {DeliveryProbeShop}) : {string}
	resultLine : function(town : integer, shops : {DeliveryProbeShop}) : string
	distanceLine : function(town : integer, key : string, shops : {DeliveryProbeShop}, bandMetres : integer, bands : integer) : string
	shopLine : function(town : integer, s : DeliveryProbeShop, keys : {string}) : string
	pickSample : function(shops : {DeliveryProbeShop}, nNear : integer, nFar : integer, nOut : integer, max : integer) : {integer}
end
