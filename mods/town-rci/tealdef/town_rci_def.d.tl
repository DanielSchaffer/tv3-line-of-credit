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

global record TownRciLabelLayout
	OVERLAP_WITH_GROWTH_BAR : integer
	GROWTH_BAR_SPACE : integer
	SUFFIX_GROWTH_BAR : string
	SUFFIX_NO_GROWTH_BAR : string
	PILL_HEIGHT : integer
	PILL_PADDING : integer
	PILL_CHAR_WIDTH : integer
	PILL_MAX_CHARS : integer
	pillWidth : function(text : string) : integer
	pillWidthClass : function(text : string) : string
	tabOverlap : function(developmentActive : boolean) : integer
	suffix : function(developmentActive : boolean) : string
end
