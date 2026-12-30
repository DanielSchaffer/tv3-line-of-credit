-- CI STAND-IN, written for this repository. It declares only what our mods use, loosely, so that Teal can check
-- syntax and the mods' own types without the game. It is NOT the game's declarations and does not check that
-- engine calls have the right names, arguments or return types. Used only with TL_STUBS=1.

global record Vec2f
	x : number
	y : number
end

global record Vec3f
	x : number
	y : number
	z : number
end

global record NativeLuaTable
	findPath : function(NativeLuaTable, {any}) : NativeLuaTable
	asTable : function(NativeLuaTable) : table
end

global record Edge
	transportModes : {any : boolean}
	speedLimit : number
	curveSpeedLimit : number
	curSpeed : number
end

global record EdgeId
	entity : integer
	index : integer
end

global record Engine
	type Entity = integer

	record Component
		record Town
			developmentActive : boolean
			initialLandUseCapacities : {integer}
			sizeFactors : {number}
		end

		record GameTime
			gameTime : number
		end

		record GameScript<T>
			state : T
			state_native : NativeLuaTable
		end

		record BaseEdge
			node0 : Engine.Entity
			node1 : Engine.Entity
			position0 : Vec3f
			position1 : Vec3f
			roadDevelopmentLocked : boolean
			roadTemplate : string
			distance : number
		end

		record LineVehicleInfo
			transportModes : {any : boolean}
		end

		record Line
			stops : {any}
			vehicleInfo : LineVehicleInfo
		end

		record TransportVehicle
			userStopped : boolean
		end

		record Name
			name : string
		end

		record TransportNetwork
			nodes : {any}
			edges : {Edge}
		end

		record TownBuilding
			town : Engine.Entity
			personCapacity : Engine.Entity
			parcels : {Engine.Entity}
			level : integer
		end

		record StockList
			record Stock
				type : integer
				cargoType : integer
			end
			record StockData
				consumeFrequency : number
			end
			stocks : {Stock}
			stockDatas : {StockData}
		end

		record Construction
			fileName : string
			subconstructions : {Engine.Entity}
		end

		record PersonCapacity
			record PathfindingPreference
				destinationWeight : number
				disallowedMoveModes : {integer}
			end
			type : integer
			capacity : integer
			pathfindingPreference : PathfindingPreference
		end

		record SimCargo
			cargoType : integer
		end

		record SimPerson
			targetOrAtEntity : Engine.Entity
			lastMoveMode : integer
			moveModes : {integer}
			lastNonResType : integer
			destinations : {Engine.Entity}
		end
	end
end

global record ApiTypeComponentType
	TOWN : integer
	GAME_TIME : integer
	GAME_SCRIPT : integer
	BASE_EDGE : integer
	BASE_EDGE_STREET : integer
	TOWN_BUILDING : integer
	CONSTRUCTION : integer
	STOCK_LIST : integer
	PERSON_CAPACITY : integer
	SIM_CARGO : integer
	SIM_PERSON : integer
	NAME : integer
	TRANSPORT_NETWORK : integer
	STATION : integer
	LINE : integer
	TRANSPORT_VEHICLE : integer
end

global record ApiTypeMoveMode
	WALK : integer
	DRIVE : integer
	LINES : integer
end

global record ApiTypeLandUseType
	RESIDENTIAL : integer
	COMMERCIAL : integer
	INDUSTRIAL : integer
end

global record ApiTypeDateFormat
	SHORT : integer
end

global record ApiTypeStockListType
	InputStock : integer
end

global record ApiTypeEmissionGridType
	Noise : integer
end

global record ApiTypeEmissionGrid
	Type : ApiTypeEmissionGridType
end

global record ApiTypeEnum
	StockListType : ApiTypeStockListType
	TransportMode : table
	LineProblem : table
	MoveMode : ApiTypeMoveMode
	LandUseType : ApiTypeLandUseType
	DateFormat : ApiTypeDateFormat
end

global record ApiTypeVec2f
	new : function(number, number) : Vec2f
end

global record ApiType
	ComponentType : ApiTypeComponentType
	Vec2f : ApiTypeVec2f
	EmissionGrid : ApiTypeEmissionGrid
	["enum"] : ApiTypeEnum
end

global record ApiTownCapacityUsage
	used : integer
	capacity : integer
end

global record ApiTownUtil
	getTownCapacityUsage : function(Engine.Entity) : {ApiTownCapacityUsage}
	isLineStoppingInTown : function(Engine.Entity, Engine.Entity) : boolean
	computeActualTownBuildingCapacityPerType : function(Engine.Entity) : {{integer}}
	computeWeightedTargetTownBuildingCapacityPerType : function(Engine.Entity) : {{integer}}
	computeUnweightedTargetTownBuildingCapacityPerType : function(Engine.Entity) : {{integer}}
	getTownLineUsage : function(Engine.Entity) : number
	isNeighbourTown : function(Engine.Entity, Engine.Entity) : boolean
end

global record ApiOctree
	findEntitiesInCircle : function(Vec2f, number, integer) : {Engine.Entity}
end

global record ApiUtilVehicle
	getVehicles : function() : {Engine.Entity}
	getVehicleCapacities : function(Engine.Entity) : {integer}
	getPosition : function(Engine.Entity) : Vec3f
end

global record ApiUtilStationUsage
	totalUsed : integer
	overflow : integer
	poolCapacity : integer
	terminalCapacity : integer
end

global record ApiUtilStation
	calculateStationUsage : function(Engine.Entity) : ApiUtilStationUsage
	isStationOfType : function(Engine.Entity, boolean) : boolean
end

global record ApiUtilLineUsage
	used : number
	capacity : number
end

global record ApiUtilLine
	getLineCapacityUsages : function(Engine.Entity, boolean) : {integer : ApiUtilLineUsage}
	getMaxFrequency : function(Engine.Entity) : number
	getLineTransportModesUnion : function(Engine.Entity) : {any : boolean}
	getLineProblems : function() : {{any}}
end

global record ApiUtilCargoData
	countTotal : integer
end

global record ApiUtilCargo
	getCargoQualityDataAtStation : function(Engine.Entity, integer) : ApiUtilCargoData
end

global record ApiEngineUtil
	vehicle : ApiUtilVehicle
	station : ApiUtilStation
	line : ApiUtilLine
	town : ApiTownUtil
	cargo : ApiUtilCargo
	octree : ApiOctree
	getWorld : function() : Engine.Entity
	getEntityName : function(Engine.Entity) : string
	getCalendarDate : function(number) : any
end

global record ApiTownBuildingSystem
	getTown2BuildingMap : function() : {Engine.Entity : {Engine.Entity}}
	getCargoSupplyAndLimit : function(Engine.Entity, integer) : {integer : {number}}
end

global record ApiSimPersonSystem
	getCount : function() : integer
	getSimPersonsForDestination : function(Engine.Entity) : {Engine.Entity}
end

global record ApiStreetConnectorSystem
	getConstructionEntityForSubconstruction : function(Engine.Entity) : Engine.Entity
	getConstructionClosestTown : function(Engine.Entity) : Engine.Entity
	getTownClosestConstructions : function(Engine.Entity) : {Engine.Entity}
end

global record ApiStreetSystem
	getNode2StreetEdgeMap : function() : {Engine.Entity : {Engine.Entity}}
end

global record ApiGameScriptSystem
	getEntityForGameScript : function(string) : Engine.Entity
end

global record ApiCatchmentAreaSystem
	getStation2edgesMap : function() : {Engine.Entity : {{any}}}
end

global record ApiLineSystem
	getLineStopsForStation : function(Engine.Entity) : {{Engine.Entity}}
	getStationGroup2LineStopsMap : function() : {Engine.Entity : {{Engine.Entity}}}
end

global record ApiTransportVehicleSystem
	getLineVehicles : function(Engine.Entity) : {Engine.Entity}
	getNoPathVehicles : function() : {Engine.Entity}
end

global record ApiEmissionGridSystem
	getInterpolatedEmission : function(Vec2f, boolean, integer) : number
end

global record ApiEngineSystem
	simPersonSystem : ApiSimPersonSystem
	streetConnectorSystem : ApiStreetConnectorSystem
	emissionGridSystem : ApiEmissionGridSystem
	lineSystem : ApiLineSystem
	transportVehicleSystem : ApiTransportVehicleSystem
	catchmentAreaSystem : ApiCatchmentAreaSystem
	townBuildingSystem : ApiTownBuildingSystem
	streetSystem : ApiStreetSystem
	gameScriptSystem : ApiGameScriptSystem
end

global record ApiEngineConfig
	getModParams : function() : {string : table}
end

global record ApiEngine
	util : ApiEngineUtil
	system : ApiEngineSystem
	config : ApiEngineConfig
	getComponent : function(Engine.Entity, integer) : any
	entityExists : function(Engine.Entity) : boolean
	forEachEntityWithComponent : function(function(Engine.Entity), integer)
	getEntitiesWithComponent : function(integer) : {Engine.Entity}
end

global record ApiCmd
	sendCommand : function(any)
	makeTownSetDevelopmentActiveCmd : function(Engine.Entity, boolean) : any
	makeTownSetInitialLandUseCapacitiesCmd : function(Engine.Entity, {integer}) : any
	makeTownDevelopAtCmd : function(Vec2f, boolean, boolean) : any
	makeScriptingSendEventCmd : function(string, string, string, any) : any
end

global record ApiUtil
	formatDate : function(any, integer) : string
	getDefaultDayDuration : function() : number
end

global record ApiResCargoCategory
	tier : integer
end

global record ApiResEconomy
	cargoCategories : {string : ApiResCargoCategory}
end

global record ApiResCargoType
	category : string
end

global record ApiResData
	data : table
end

global record ApiResGenericRep
	find : function(string) : integer
	get : function(integer) : ApiResData
end

global record ApiResCargoTypeRep
	get : function(integer) : ApiResCargoType
	getName : function(integer) : string
	getPassengerCargoTypeId : function() : integer
end

global record ApiResEconomyRep
	find : function(string) : integer
	get : function(integer) : ApiResEconomy
end

global record ApiResTownDevelopment
	townGrowthMinDistrictFraction : number
end

global record ApiResBaseEconomy
	townDevelopment : ApiResTownDevelopment
end

global record ApiResBaseConfig
	economyId : string
	economy : ApiResBaseEconomy
end

global record ApiResModelRep
	get : function(integer) : table
end

global record ApiResConstructionRep
	find : function(string) : integer
end

global record ApiRes
	constructionRep : ApiResConstructionRep
	modelRep : ApiResModelRep
	genericRep : ApiResGenericRep
	cargoTypeRep : ApiResCargoTypeRep
	economyRep : ApiResEconomyRep
	getBaseConfig : function() : ApiResBaseConfig
end

global record Api
	engine : ApiEngine
	type : ApiType
	cmd : ApiCmd
	util : ApiUtil
	res : ApiRes
end

global api : Api

global ug_require : function(string) : any
