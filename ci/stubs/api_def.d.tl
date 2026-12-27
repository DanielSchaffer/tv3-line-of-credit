-- CI STAND-IN, written for this repository. It declares only what our mods use, loosely, so that Teal can check
-- syntax and the mods' own types without the game. It is NOT the game's declarations and does not check that
-- engine calls have the right names, arguments or return types. Used only with TL_STUBS=1.

global record Engine
	type Entity = integer
end

global record ApiTownUtil
	computeActualTownBuildingCapacityPerType : function(Engine.Entity) : {{integer}}
	computeWeightedTargetTownBuildingCapacityPerType : function(Engine.Entity) : {{integer}}
	computeUnweightedTargetTownBuildingCapacityPerType : function(Engine.Entity) : {{integer}}
end

global record ApiEngineUtil
	town : ApiTownUtil
end

global record ApiEngine
	util : ApiEngineUtil
end

global record Api
	engine : ApiEngine
end

global api : Api

global ug_require : function(string) : any
