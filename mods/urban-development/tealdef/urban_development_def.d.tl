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
	DEVELOP_STREETS : boolean
	UPGRADE_BUILDINGS : boolean
	LOG_DAYS : number
	TOP_UP_MISS_LIMIT : integer
	ROUTE_TIME_FACTOR : number
	ROUTE_STOP_SECONDS : number
	ROUTE_POWER : number
	ROUTE_CAP : number
	ROUTE_SITE_RADIUS : number
	ROUTE_START_MS : number
	ROUTE_REFRESH_MS : number
	ROUTE_BUDGET_MS : number
	ROUTE_BEAT_MS : number
	ROUTE_TAKEOVER_MS : number
	ROUTE_PROGRESS_MS : number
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
	carries : {integer : boolean}  -- cargo type ids carried by its working lines, passengers excluded; nil in old saves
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
	routes : TownRouteState  -- nil until the first search of industry routes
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
	tripRate : function(straight : number, there : number, back : number, factor : number, stops : number) : number
	median : function(values : {number}) : number
	tripFactor : function(score : number | nil, median : number, power : number, cap : number) : number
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
		trip : boolean           -- truck routes to the towns that want cargo (industry)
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
	trip : number            -- the factor from the site's truck route score, 1 when it has none
end

global record TownNeedsParams
	roadBonus : number
	shopsFull : number
	homesFull : number
	noiseSensitivity : number
	noiseCap : number
	routes : boolean         -- the town has route scores, so fastRoads counts free flow only
end

global record TownSiteFactors
	pull : number
	stop : number
	road : number
	shops : number
	homes : number
	quiet : number
	supply : number
	trip : number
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
end

global record TownTypeSteering
	shortfalls : function(target : {number}, built : {number}) : {number}
	nearestTypes : function(points : {Vec2f}, buildings : {TownBuildingSite}) : {integer}
	choose : function(siteTypes : {integer}, shortfall : {number}, count : integer, rand : function() : number, weigh : function(integer, {integer}) : function(integer) : number) : {TownPick}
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

-- Truck route search (route_graph.tl). A node is a lane end, "entity:index".
global record TownRouteGraph
	record Arc
		to : string
		len : number
		speed : number          -- m/s
	end
	record Lane
		from : string
		to : string
		len : number
		speed : number
	end
	record Search
		arcs : {string : {Arc}}
		top : number            -- the truck's top speed
		time : {string : number}
		heap : {any}
	end

	start : function(arcs : {string : {Arc}}, starts : {string}, top : number) : Search
	advance : function(search : Search, count : integer) : boolean
	add : function(arcs : {string : {Arc}}, back : {string : {Arc}}, from : string, arc : Arc)
	trip : function(search : Search, lanes : {Lane}, reversed : boolean) : number | nil
end

-- A place industry may send cargo to.
global record TownMarket
	id : integer
	name : string
	x : number
	y : number
	weight : number          -- unmet demand
	unmet : {number}         -- per land use (R, C, I)
end

global record TownDestinations
	unmet : function(demands : {{CargoTypeSupplyDemand}}) : {number}
	choose : function(markets : {TownMarket}) : {TownMarket}
end

-- The industry route search, saved in the growth script state.
global record TownRouteState
	owner : string           -- the copy of the script searching now; nil between rounds
	beatMs : number          -- when it last said so
	doneMs : number          -- when the last round ended
	scores : {integer : {integer : number}}   -- per town, per street segment
end

global record TownRouteHooks
	isOn : function() : boolean
	siteOf : function(Engine.Entity) : TownBuildingSite
end

-- Engine side of the industry route search.
global record TownRouteReader
	update : function(state : GameScriptState<TownControlState>, now : number, hooks : TownRouteHooks)
end
