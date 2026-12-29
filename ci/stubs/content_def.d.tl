-- CI STAND-IN, see api_def.d.tl. Declares the GUI types our mods use, loosely.

global type TreeNodeId = integer

global record Recipe3<A, B, C>
end

global record ReactReplacementApi
	ReplaceRecipe : function<RecipeType>(original : RecipeType, replacement : RecipeType)
end

global record ReactStateT<T>
	old : function(ReactStateT<T>) : T
end

global record React
	RegisterRecipe : function<T1, T2, T3>(string, function(T1, T2, T3) : TreeNodeId) : Recipe3<T1, T2, T3>
	setMouseTransparent : function(boolean)
end

global record Builtin
	record HudIconParam
		entity : Engine.Entity
	end

	record Meta
		class : string
		tooltip : string
	end

	record Orientation
		Horizontal : Orientation
		Vertical : Orientation
	end

	record Type
		Orientation : Builtin.Orientation
	end

	record BoxLayoutParam
		orientation : Builtin.Orientation
		children : {TreeNodeId}
		meta : Builtin.Meta
	end

	record ComponentParam
		layout : TreeNodeId
		meta : Builtin.Meta
	end

	record TextViewParam
		text : string
		meta : Builtin.Meta
	end

	type : Builtin.Type
	BoxLayout : function(Builtin.BoxLayoutParam) : TreeNodeId
	Component : function(Builtin.ComponentParam) : TreeNodeId
	TextView : function(Builtin.TextViewParam) : TreeNodeId
end

global record EngineReactUtil
	useStepStateTimer : function<T>(getFromEngine : function() : T, interval : number) : ReactStateT<T>
end

global record TownHudReactUtil
	TownHudIcon : Recipe3<Builtin.HudIconParam, boolean, boolean>
end

-- Base-script types used by the town growth control (stand-ins; the real ones are in the game's declarations).
global type NativeTable = table

global record GameScriptState<T>
	get : function(GameScriptState<T>) : T
	set : function(GameScriptState<T>, T)
	subscribeToEvent : function(GameScriptState<T>, string)
end

global record GameScript<T>
	update : function(userParams : table, state : GameScriptState<T>, dt : number) : any
	handleEvent : function(userParams : table, state : GameScriptState<T>, src : string, id : string, name : string, param : any) : any
end

global record TownsGrowthState
	record TownData
		experience : integer
		level : integer
	end
	townState : {Engine.Entity : TownData}
end

global record TownGrowthConfig
	expPerCargoItemToTown : integer
	expPerPersonArriveAtTown : integer
end

global record CalcTicketPriceCargoEvent
	stockListEntity : Engine.Entity
	simEntity : Engine.Entity
end

global record CargoTypeSupplyDemand
	supply : number
	demand : number
end

global record CargoTypeSupplyDemands
	residential : {CargoTypeSupplyDemand}
	commercial : {CargoTypeSupplyDemand}
	industrial : {CargoTypeSupplyDemand}
end

global record EntityUtil
	getPosition : function(Engine.Entity) : Vec2f
end

global record TownState
	record CachedRating
		value : number
	end
	cachedRatings : {string : CachedRating}
	ratingSensitivity : {string : number}
end

global record TownUtil
	LineUsageRatingMultiplier : number
	getCargoSupplyDemands : function(Engine.Entity) : CargoTypeSupplyDemands
	getXpFactor : function(Engine.Entity) : number
	externalGetTownState : function(Engine.Entity) : TownState
	getRatingSensitivity : function(TownState, string) : number
end

global record TownCargoUtil
	growthPerTick : number
	getGrowthFactor : function(Engine.Entity, TownsGrowthState) : number
	getLevelAndFraction : function(exp : integer) : integer, number, integer, integer
end
