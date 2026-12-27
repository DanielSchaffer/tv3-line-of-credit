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
	AXIS_PX : integer
	fraction : function(target : integer, built : integer) : number
	steps : function(target : integer, built : integer) : integer
	allSteps : function(targets : {integer}, built : {integer}) : {integer}
	split : function(steps : integer) : {integer}
	sameView : function(a : TownRciDemand.Result, b : TownRciDemand.Result) : boolean
	tooltip : function(targets : {integer}, built : {integer}, names : {string}, other : {integer}) : string
end
