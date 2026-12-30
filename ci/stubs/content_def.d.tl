-- CI STAND-IN, see api_def.d.tl. Declares the GUI types our mods use, loosely.

global type TreeNodeId = integer

global record Recipe3<A, B, C>
end

global record Recipe0
	metamethod __call : function(Recipe0) : TreeNodeId
end

global record Recipe<T>
	metamethod __call : function(Recipe<T>, T) : TreeNodeId
end

global record ExtensionPoint0
end

global record MainModButtonArea
	MainModButtonAreaExtension : ExtensionPoint0
end

global record ReactReplacementApi
	ReplaceRecipe : function<RecipeType>(original : RecipeType, replacement : RecipeType)
end

global record ReactStateT<T>
	old : function(ReactStateT<T>) : T
	set : function(ReactStateT<T>, T)
end

global record React
	RegisterRecipe : function(string, function() : TreeNodeId) : Recipe0
	RegisterRecipe : function<T1, T2, T3>(string, function(T1, T2, T3) : TreeNodeId) : Recipe3<T1, T2, T3>
	RegisterWrapperRecipe : function<T, W>(string, Recipe<W>, function(T) : TreeNodeId) : Recipe<T>
	RegisterPluginRecipe : function(ExtensionPoint0, string, function() : TreeNodeId) : Recipe0
	useState : function(any) : any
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
		ScrollBarPolicy : Builtin.ScrollBarPolicy
	end

	record ScrollBarPolicy
		AlwaysOff : ScrollBarPolicy
		AsNeeded : ScrollBarPolicy
	end

	record ButtonParam
		content : TreeNodeId
		onClick : function()
		meta : Builtin.Meta
	end

	record ComboBoxItemParam
		value : integer | number | string
		content : TreeNodeId
	end

	record ComboBoxParam
		value : integer | number | string
		items : {TreeNodeId}
		onValueChange : function(integer | number | string)
	end

	record ScrollAreaParam
		content : TreeNodeId
		horizontalPolicy : Builtin.ScrollBarPolicy
		verticalPolicy : Builtin.ScrollBarPolicy
	end

	record WindowParam
		id : string
		title : string
		closable : boolean
		movable : boolean
		onClose : function()
		content : TreeNodeId
	end

	record WindowAPI
		addSingletonWindow : function<T>(Recipe<T>, T)
		moveSingletonWindowToFront : function<T>(Recipe<T>)
		removeAllWindows : function<T>(Recipe<T>)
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
	Button : function(Builtin.ButtonParam) : TreeNodeId
	ComboBoxItem : function(Builtin.ComboBoxItemParam) : TreeNodeId
	ComboBox : function(Builtin.ComboBoxParam) : TreeNodeId
	ScrollArea : function(Builtin.ScrollAreaParam) : TreeNodeId
	Window : Recipe<Builtin.WindowParam>
end

global record GameReactGlobals
	getDefaultWindowApi : function() : Builtin.WindowAPI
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
	cargoTypeId : integer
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

global record TownUtil
	LineUsageRatingMultiplier : number
	getCargoSupplyDemands : function(Engine.Entity) : CargoTypeSupplyDemands
	getXpFactor : function(Engine.Entity) : number
	externalGetTownState : function(Engine.Entity) : any
	getRatingSensitivity : function(any, string) : number
end

global record TownCargoUtil
	growthPerTick : number
	getGrowthFactor : function(Engine.Entity, TownsGrowthState) : number
	getLevelAndFraction : function(exp : integer) : integer, number, integer, integer
end
