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
			cargoNeeds : {{{any}}}
			sizeFactors : {number}
		end

		record Construction
			fileName : string
			params : table
			transf : {number}
			townBuildings : {Engine.Entity}
		end

		record GameTime
			gameTime : integer
			updateCount : integer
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

		record BaseEdgeStreet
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
			stockList : Engine.Entity
			construction : Engine.Entity
			blockedDevelopment : boolean
		end

		record StockList
			record Stock
				type : integer
				cargoType : integer
				capacity : integer
			end
			record StockData
				consumeFrequency : number
			end
			record Rule
				output : {integer : integer}
				capacity : integer
			end
			record Modifiers
				productivity : number
			end
			stocks : {Stock}
			stockDatas : {StockData}
			rules : {Rule}
			modifiers : Modifiers
		end

		record Industry
			construction : Engine.Entity
		end

		record PersonCapacity
			type : integer
			capacity : integer
		end

		record SimCargo
			cargoType : integer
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
	PLAYER_OWNED : integer
	PERSON_CAPACITY : integer
	SIM_CARGO : integer
	SIM_PERSON : integer
	NAME : integer
	TRANSPORT_NETWORK : integer
	STATION : integer
	LINE : integer
	TRANSPORT_VEHICLE : integer
	CONSTRUCTION : integer
	INDUSTRY : integer
end

global record ApiTypeMoveMode
	LINES : integer
end

global record ApiTypeDateFormat
	SHORT : integer
end

global record ApiTypeStockListType
	InputStock : integer
	OutputStock : integer
end

global record ApiTypeEmissionGridType
	Noise : integer
end

global record ApiTypeEmissionGrid
	Type : ApiTypeEmissionGridType
end

global record BaseEdgeType
	NORMAL : BaseEdgeType
	BRIDGE : BaseEdgeType
	TUNNEL : BaseEdgeType
end

global record ApiTypeEnum
	BaseEdgeType : BaseEdgeType
	StockListType : ApiTypeStockListType
	TransportMode : table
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

global record ApiTypeStockListModifiers
	new : function() : Engine.Component.StockList.Modifiers
end

global record ApiTypeStockList
	Modifiers : ApiTypeStockListModifiers
end

global record SegmentAndEntity
	entity : Engine.Entity
	comp : Engine.Component.BaseEdge
	type : integer
	streetEdge : Engine.Component.BaseEdgeStreet
end

global record StreetProposal
	edgesToRemove : {Engine.Entity}
	edgesToAdd : {SegmentAndEntity}
end

global record SimpleProposal
	streetProposal : StreetProposal
end

global record ApiTypeSegmentAndEntity
	new : function() : SegmentAndEntity
end

global record ApiTypeSimpleProposal
	new : function() : SimpleProposal
end

global record ApiType
	SegmentAndEntity : ApiTypeSegmentAndEntity
	SimpleProposal : ApiTypeSimpleProposal
	Clock : Clock
	StockList : ApiTypeStockList
	ComponentType : ApiTypeComponentType
	Vec2f : ApiTypeVec2f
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

global record ProposalErrorState
	critical : boolean
	messages : {string}
	warnings : {string}
end

global record ProposalData
	errorState : ProposalErrorState
	data : table
end

global record Proposal
	data : table
end

global record ApiUtilProposal
	refreshConstruction : function(Engine.Entity, string) : Proposal
	makeProposalData : function(Proposal) : ProposalData
end

global record ApiUtilFinance
	getPlayersBalance : function(Engine.Entity) : integer
end

global record ApiEngineUtil
	proposal : ApiUtilProposal
	finance : ApiUtilFinance
	getPlayer : function() : Engine.Entity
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

global record ApiSimEntityAtStockSystem
	getStockCount : function(Engine.Entity, integer) : integer
end

global record ApiStreetConnectorSystem
	getConstructionEntityForEdge : function(Engine.Entity) : Engine.Entity
end

global record ApiEngineSystem
	streetConnectorSystem : ApiStreetConnectorSystem
	simEntityAtStockSystem : ApiSimEntityAtStockSystem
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

global record ApiCmdDebug
	makeStockSetCargoAmountCmd : function(Engine.Entity, integer, integer, string) : any
end

global record ApiCmd
	debug : ApiCmdDebug
	sendCommand : function(any)
	makeEntitySetPlayerCmd : function(Engine.Entity, Engine.Entity) : any
	makeStockListSetModifiersCmd : function(Engine.Entity, Engine.Component.StockList.Modifiers) : any
	makeTownSetDevelopmentActiveCmd : function(Engine.Entity, boolean) : any
	makeTownSetInitialLandUseCapacitiesCmd : function(Engine.Entity, {integer}) : any
	makeTownUpdateCargoNeedsCmd : function(Engine.Entity, {{integer}}, boolean) : any
	makeWorldBuildProposalCmd : function(any, any, boolean, boolean) : any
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
	find : function(string) : integer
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

global record ConstructionDescParcelSize
	x : integer
	y : integer
end

global record ConstructionDescTownBuildingParams
	level : integer
	landUseType : integer
	parcelSize : ConstructionDescParcelSize
end

global record ConstructionDescAvailability
	yearFrom : integer
	yearTo : integer
end

global record ConstructionDesc
	townBuildingParams : ConstructionDescTownBuildingParams
	availability : ConstructionDescAvailability
end

global record ApiResConstructionRep
	find : function(string) : integer
	get : function(integer) : ConstructionDesc
	getAll : function(boolean) : {integer : string}
end

global record StreetTemplate
	country : boolean
	simBuildable : boolean
end

global record ApiResStreetTemplateRep
	find : function(string) : integer
	get : function(integer) : StreetTemplate
end

global record ApiRes
	streetTemplateRep : ApiResStreetTemplateRep
	constructionRep : ApiResConstructionRep
	modelRep : ApiResModelRep
	genericRep : ApiResGenericRep
	cargoTypeRep : ApiResCargoTypeRep
	economyRep : ApiResEconomyRep
	getBaseConfig : function() : ApiResBaseConfig
end

global record ApiGuiCamera
	setManualCamera : function(Vec2f, number)
end

global record ApiGuiGame
	isMapEditor : function() : boolean
end

global record ApiGui
	camera : ApiGuiCamera
	game : ApiGuiGame
end

global record Api
	gui : ApiGui
	engine : ApiEngine
	type : ApiType
	cmd : ApiCmd
	util : ApiUtil
	res : ApiRes
end

global api : Api

global ug_require : function(string) : any
