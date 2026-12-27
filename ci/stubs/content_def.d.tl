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
