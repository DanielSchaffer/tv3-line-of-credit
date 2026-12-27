-- Types for the Line of Credit modules. Not shipped with the mod: tlconfig.lua puts this folder on Teal's
-- include path, and tealdef/all_def.tl loads it. Money and month values are whole numbers, declared `number`
-- because the arithmetic mixes integer and float results.

global record LocTier
	tier : number
	minScore : number
	limitFactor : number
	rate : {number}
	term : {number}
	grace : {number}
end

global record LocConfig
	STATE_VERSION : integer
	defaults : {string : any}
	rolloverModes : {string : boolean}
	tiers : {LocTier}
	paramValues : {string : {any}}
	settingsFromParams : function(params : any) : {string : any}
end

-- The terms of an open line; also the shape of the `terms` argument of openLine and rollover.
global record LocLine
	limit : number
	ratePct : number
	termMonths : number
	graceMonths : number
	tier : number
end

global record LocBatch
	id : number
	drawMonth : number
	principalRemaining : number
	interestRemaining : number
	monthsRemaining : number
	firstPayMonth : number
	ratePct : number
	termMonths : number
	graceMonths : number
	auto : boolean
end

-- kind is "draw", "payment", "fee" or "repay".
global record LocEffect
	kind : string
	amount : number
	principal : number
	interest : number
	batchId : number
	month : number
	auto : boolean
	coversLoCPayments : boolean
end

global record LocState
	record AutoDraw
		enabled : boolean
		triggerBelow : number
		targetBalance : number
	end

	record LastTurn
		month : number
		payments : number
		autoChecked : boolean
	end

	record AutoDrawCover
		months : {number}
	end

	record History
		points : number
		baseLoansRepaid : number
		locPrincipalRepaid : number
		locPrincipalDrawn : number
		locCreditableRepaid : number
		locLimitMultiples : number
	end

	version : number
	month : number
	line : LocLine
	batches : {LocBatch}
	nextBatchId : number
	autoDraw : LocState.AutoDraw
	lastTurn : LocState.LastTurn
	autoDrawCover : LocState.AutoDrawCover
	history : LocState.History
end

global record LocButton
	amount : number
	enabled : boolean
	all : boolean
end

global record LocAutoDrawWarning
	active : boolean
	count : number
	window : number
end

global record LocDrawOpts
	drawFeePct : number
end

-- Mutating operations return `newState, effects`, or `nil, errorMessage` on failure.
global record LocLedger
	STATE_VERSION : integer
	AUTO_DRAW_COVER_WINDOW : integer
	round : function(number) : integer
	copy : function(any) : any
	newState : function() : LocState
	migrate : function(state : any) : LocState, string
	totalOwed : function(LocState) : number
	totalInterestRemaining : function(LocState) : number
	available : function(LocState) : number
	batchPayment : function(LocBatch) : number, number, number
	minimumPayment : function(LocState) : number
	nextGraceExit : function(LocState) : number
	isInGrace : function(LocState, LocBatch) : boolean
	ladder : function(total : number) : {number}
	repayButtons : function(state : LocState, cash : number) : {LocButton}
	drawButtons : function(LocState) : {LocButton}
	advanceTo : function(state : LocState, now : number) : LocState, {LocEffect} | string
	draw : function(state : LocState, now : number, amount : number, opts : LocDrawOpts) : LocState, {LocEffect} | string
	repay : function(state : LocState, now : number, amount : number, cash : number) : LocState, {LocEffect} | string
	setAutoDraw : function(state : LocState, enabled : boolean, triggerBelow : number, targetBalance : number) : LocState, {LocEffect} | string
	autoDrawAmount : function(state : LocState, cash : number) : number
	autoDraw : function(state : LocState, now : number, cash : number, opts : LocDrawOpts) : LocState, {LocEffect} | string
	autoDrawWarning : function(state : LocState, window : number) : LocAutoDrawWarning
	openLine : function(state : LocState, now : number, terms : LocLine) : LocState, {LocEffect} | string
	closeLine : function(state : LocState, now : number) : LocState, {LocEffect} | string
	rollover : function(state : LocState, now : number, terms : LocLine, mode : string) : LocState, {LocEffect} | string
	recordBaseLoanRepaid : function(state : LocState, count : number) : LocState, {LocEffect} | string
end
