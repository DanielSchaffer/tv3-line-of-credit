-- Declarations for the depot-test mod's pure module (not shipped).

-- PURE: how a depot's output follows the cargo delivered to the town industry around it (depot_rule.tl).
global record DepotRule
	-- One depot's delivery counts, saved in the game script state. Keys are cargo file names ("::/cargos/planks/planks.cargo").
	record Depot
		current : {string : integer}      -- deliveries since the last step
		buckets : {{string : integer}}    -- one per finished step, newest last, at most WINDOW_STEPS
		active : {string : boolean}       -- inputs with at least one delivery in the window at the last step
	end

	-- A depot's position, for the nearest-depot test.
	record Site
		entity : integer
		x : number
		y : number
	end

	-- A depot or market as published in the script state for Urban Development, which declares the same shape as TownDistrict.
	record District
		entity : integer
		kind : string            -- "depot" or "market"
		x : number
		y : number
		delivered : integer      -- items in the window
	end

	-- One input's change at a step: `starts` true when it began, false when it stopped.
	record Change
		cargo : string
		starts : boolean
	end

	WEIGHT : {string : number}
	GROUP : {string : string}
	INPUTS : {string}
	PER_TIER0_ITEM : number
	TWO_INPUT_BONUS : number
	STEP_DAYS : integer
	WINDOW_STEPS : integer
	WINDOW_DAYS : integer
	WAIT_DAYS_AT_CAPACITY_1 : number
	MAX_WAIT_DAYS : number

	newDepot : function() : Depot
	count : function(depot : Depot, cargo : string) : boolean
	add : function(depot : Depot, cargo : string)
	delivered : function(depot : Depot) : integer
	closeStep : function(depot : Depot) : {string : integer}, {Change}
	totals : function(depot : Depot) : {string : integer}
	output : function(totals : {string : integer}) : number, integer
	waitDays : function(productivity : number, capacity : integer) : number
	productivity : function(totals : {string : integer}, batch : integer, capacity : integer) : number
	triggerWanted : function(totals : {string : integer}) : integer
	nearest : function(sites : {Site}, x : number, y : number, radius : number) : integer, number
end
