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

global record TransportMode
end

global type CargoTypeId = integer

global record NodeId
	entity : integer
	index : integer
end

global record EdgeGeometry
	length : number
end

global record Station
	record Terminal
		vehicleNodeId : NodeId
	end
	terminals : {Terminal}
end

global record ModelMetadata
	record CargoEntry
		cargoTypeSet : table
	end
	record LoadConfig
		cargoEntry : CargoEntry
	end
	record Compartment
		loadConfigs : {LoadConfig}
	end
	record TransportVehicle
		carrier : any
		transportModes : {TransportMode}
		compartments : {Compartment}
	end
	record LandVehicle
		topSpeed : number
	end
	record Availability
		yearFrom : integer
		yearTo : integer
	end
end

global record Edge
	conns : {NodeId}
	geometry : EdgeGeometry
	forwardOnly : boolean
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
			type : BaseEdgeType
			distance : number
		end

		record LineVehicleInfo
			transportModes : {any : boolean}
		end

		record MovePath
			record Path
				edges : {{EdgeId, boolean}}
				endOffset : integer
			end
			record PathPos
				edgeIndex : integer
			end
			record Dyn
				speed : number
				pathPos : PathPos
			end
			path : Path
			dyn : Dyn
		end

		record StationGroup
			stations : {Engine.Entity}
		end

		record Line
			record Stop
				stationGroup : Engine.Entity
				station : integer
				terminal : integer
			end
			stops : {Stop}
			vehicleInfo : LineVehicleInfo
		end

		record TransportVehicle
			record Part
				record Model
					modelId : integer
				end
				part : Model
			end
			record Config
				vehicles : {Part}
			end
			userStopped : boolean
			stopIndex : integer
			sectionTimes : {number}
			transportVehicleConfig : Config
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

		record PersonCapacity
			type : integer
			capacity : integer
		end

		record SimCargo
			cargoType : integer
			sourceEntity : Engine.Entity
			startTime : integer
			pickupTime : integer
			deliveryExtensionDuration : integer
		end

		record SimPerson
			targetOrAtEntity : Engine.Entity
			lastMoveMode : integer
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
	STOCK_LIST : integer
	PERSON_CAPACITY : integer
	SIM_CARGO : integer
	SIM_PERSON : integer
	NAME : integer
	TRANSPORT_NETWORK : integer
	STATION : integer
	LINE : integer
	TRANSPORT_VEHICLE : integer
	BASE_NODE : integer
	BASE_NODE_TRAFFIC_LIGHT : integer
	MOVE_PATH : integer
	STATION_GROUP : integer
end

global record ApiTypeMoveMode
	LINES : integer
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

global record ApiTypeCarrier
	ROAD : integer
end

global record ApiTypeTransportMode
	TRUCK : TransportMode
	BUS : TransportMode
	CAR : TransportMode
	TRAM : TransportMode
	ELECTRIC_TRAM : TransportMode
	TRAIN : TransportMode
	ELECTRIC_TRAIN : TransportMode
end

global record ApiTypeNodeId
	new : function(Engine.Entity, integer) : NodeId
end

global record BaseEdgeType
	NORMAL : BaseEdgeType
	BRIDGE : BaseEdgeType
	TUNNEL : BaseEdgeType
end

global record ApiTypeEnum
	BaseEdgeType : BaseEdgeType
	Carrier : ApiTypeCarrier
	StockListType : ApiTypeStockListType
	TransportMode : ApiTypeTransportMode
	LineProblem : table
	MoveMode : ApiTypeMoveMode
	DateFormat : ApiTypeDateFormat
end

global record ApiTypeVec2f
	new : function(number, number) : Vec2f
end

global record Clock
	new : function() : Clock
	getTime : function(Clock) : integer
end

global record ApiType
	Clock : Clock
	ComponentType : ApiTypeComponentType
	Vec2f : ApiTypeVec2f
	NodeId : ApiTypeNodeId
	EmissionGrid : ApiTypeEmissionGrid
	["enum"] : ApiTypeEnum
end

global record ApiTownUtil
	isLineStoppingInTown : function(Engine.Entity, Engine.Entity) : boolean
	computeActualTownBuildingCapacityPerType : function(Engine.Entity) : {{integer}}
	computeWeightedTargetTownBuildingCapacityPerType : function(Engine.Entity) : {{integer}}
	computeUnweightedTargetTownBuildingCapacityPerType : function(Engine.Entity) : {{integer}}
	getTownLineUsage : function(Engine.Entity) : number
	isNeighbourTown : function(Engine.Entity, Engine.Entity) : boolean
end

global record ApiOctree
	findEntitiesInCircle : function(Vec2f, number, integer) : {Engine.Entity}
	findTransportNetworkNodesInCircle : function(Vec2f, number) : {NodeId}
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

global record ApiPathfinding
	findPathNodeToNode : function({NodeId}, {NodeId}, {TransportMode}) : {{EdgeId, boolean}}
end

global record ApiUtilStock
	getAdjustedDeliveryTime : function(integer) : integer
end

global record ApiEngineUtil
	pathfinding : ApiPathfinding
	stock : ApiUtilStock
	getYear : function() : integer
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
end

global record ApiStreetSystem
	getNode2StreetEdgeMap : function() : {Engine.Entity : {Engine.Entity}}
	getNodeStreetSegments : function(Engine.Entity) : {Engine.Entity}
end

global record ApiGameScriptSystem
	getEntityForGameScript : function(string) : Engine.Entity
end

global record ApiCatchmentAreaSystem
	getStation2edgesMap : function() : {Engine.Entity : {{any}}}
end

global record ApiLineSystem
	getLineStopsForStation : function(Engine.Entity) : {{Engine.Entity}}
	getLines : function() : {Engine.Entity}
	getStationGroup2LineStopsMap : function() : {Engine.Entity : {{Engine.Entity}}}
end

global record LineCargoInfo
	realSectionTimes : {{number, integer}}
	sectionTimes : {number}
	frequency : number
	driveRealSectionTimes : {{number, integer}}
	driveSectionTimes : {number}
	numVehicles : integer
	totalCapacity : integer
end

global record ApiTransportVehicleSystem
	getLineVehicles : function(Engine.Entity) : {Engine.Entity}
	getNoPathVehicles : function() : {Engine.Entity}
	getLineCargoInfo : function(Engine.Entity, integer) : LineCargoInfo
end

global record ApiEmissionGridSystem
	getInterpolatedEmission : function(Vec2f, boolean, integer) : number
end

global record ApiEngineSystem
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
	getPassengerCargoTypeId : function() : integer
	getAll : function() : {integer : string}
	getName : function(integer) : string
	hasCargoType : function(table, integer) : boolean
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
	record Model
		metadata : {string : any}
	end
	get : function(integer) : Model
	find : function(string) : integer
	forEachModelWithMetadata : function(string, function(string))
end

global record ApiRes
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
