-- Types shared by the Town RCI Display modules. Not shipped with the mod: tlconfig.lua puts this folder on
-- Teal's include path, and tealdef/all_def.tl loads it.

global record TownRciConfig
	TARGET_MODE : string
	DEBUG_COMPARE : boolean
	REFRESH_SECONDS : number
end

global record TownRciDemand
	record Result
		main : {integer}
		other : {integer}
	end

	LAND_USES : {string}
	LEVELS : integer
	totals : function({{integer}}) : {integer}
	demand : function({{integer}}, {{integer}}) : {integer}
	select : function(mode : string, compare : boolean, builtPerType : {{integer}}, getWeighted : function() : {{integer}}, getUnweighted : function() : {{integer}}) : TownRciDemand.Result
	texts : function(demand : {integer}, other : {integer}) : {string}
end

-- EXPERIMENT (town-growth-test): settings and pure logic for the growth test.
global record TownGrowthTestConfig
	ENABLED : boolean
	TOWN_NAME : string
	DEVELOPMENT_OFF : boolean
	INTERVAL_DAYS : number
	BATCH_SIZE : integer
	TOWN_RADIUS : number
	NEAR_BUILDING_RADIUS : number
	DEVELOP_STREETS : boolean
	UPGRADE_BUILDINGS : boolean
	DRIVE_SIZE : boolean
	SIZE_EVERY_N_CYCLES : integer
	SIZE_STEP : number
	SIZE_MAX_GAIN : number
end

global record TownGrowthTest
	record Sample
		cycle : integer
		kind : string
		date : string
		segments : integer
		radiusSegments : integer
		buildings : integer
		target : {integer}
		built : {integer}
		size : {number}
		developmentActive : boolean
		developCalls : integer
		sizeCalls : integer
	end

	PREFIX : string
	isDue : function(nowMs : number, lastMs : number, intervalMs : number) : boolean
	cycleKind : function(cycle : integer, driveSize : boolean, everyN : integer) : string
	pickBatch : function(count : integer, cursor : integer, batch : integer) : {integer}, integer
	nextSizeFactors : function(current : {number}, start : {number}, step : number, maxGain : number) : {number}, boolean
	sampleLine : function(s : Sample) : string
	verdict : function(first : Sample, last : Sample) : string
	summaryLine : function(first : Sample, last : Sample) : string
end

-- Persisted state of the growth experiment (game script state).
global record TownGrowthTestState
	version : integer
	townEntity : Engine.Entity
	townName : string
	developmentDisabledByUs : boolean
	sizeDriven : boolean
	sizeStart : {number}
	sizeNow : {number}
	cycle : integer
	cursor : integer
	lastRunMs : number
	developCalls : integer
	sizeCalls : integer
	first : TownGrowthTest.Sample
end
