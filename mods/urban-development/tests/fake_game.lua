-- The one fake of the game for the specs that run the engine-facing scripts. It behaves as the game was seen to behave,
-- and refuses everything else: a call, component type, enum value or base-module function that is not here fails with its
-- name. Before adding one, find out what the game does, write it in docs/api/, and add both in the same change. It is no
-- simulator: it holds what the scripts use, nothing more.
--
-- Each behaviour names its source: [game] seen in the running game, [files] read from the game's files, [inferred]
-- follows from one of those. A plain stand-in value (a noise level, a rating) has no tag.
--
--   local g = fake.new()                              a world with only the world entity (0), the player (5) and the base scripts
--   g:addTown(1, { x = 0, y = 0 }); g:remove(1)       entities are tables of components in g.entities[id]
--   local s = g:start("urban_development/depots.script.tl")
--   s:step(1000); s:event(id, name, param)            s.state.value is what the script has saved
--   g.sent, g:sentOf(kind), g.log, g:logged(text)     commands sent, lines printed
--   g:restore()                                       always, also after a failure: fake.case does it
local M = {}

local OUR_MOD = "trexarming_urban_development"
local TOWN_CARGO_SCRIPT = "::/game_mechanics/towns/town_cargo.gs"
local WORLD, PLAYER = 0, 5
local LAST_CARGO_ID = 36
local REAL = { require = _G.ug_require, print = _G.print }
-- Component fields that read as nil when absent: the scripts read whichever of a script's two states is there.
local OPTIONAL = { ["GAME_SCRIPT.state"] = true, ["GAME_SCRIPT.state_native"] = true }

-- The scripts that keep engine data in module variables: loaded again for every world.
local ENGINE_MODULES = {
  "depots.script.tl", "district_seeds.tl", "road_lock.tl", "held_places_window.script.tl", "timing.tl", "town_growth.script.tl", "town_label.script.tl",
  "town_reputation.script.tl", "transport_reader.tl",
}

-- ---- helpers ----------------------------------------------------------------------------------------------------

local current   -- the world in use

-- Fails, and is remembered: a script that catches its errors must not hide it.
local function unrecorded(what, level)
  local text = "fake_game: " .. what .. " has no recorded behaviour (see the top of tests/fake_game.lua)"
  if current then current.unknown = current.unknown or text end
  error(text, level or 3)
end

local function absentField(kind, k)
  local name = kind .. "." .. tostring(k)
  if not OPTIONAL[name] then unrecorded(name, 4) end
end

-- A table (and the tables in it) in which reading an absent field is an error that names it.
local function strict(name, t)
  for k, v in pairs(t) do
    if type(v) == "table" and type(k) == "string" and getmetatable(v) == nil then strict(name .. "." .. k, v) end
  end
  return setmetatable(t, { __index = function(_, k)
    unrecorded(name .. "." .. tostring(k))
  end })
end
M.strict = strict

local function copy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = copy(x) end
  return out
end

-- table_util.copy as the town functions use it: the top level only matters to them.
local function shallow(t)
  local out = {}
  for k, v in pairs(t) do out[k] = v end
  return out
end

local function names(list)
  local out = {}
  for name in list:gmatch("%S+") do out[name] = name end
  return out
end

local function sortedKeys(t)
  local out = {}
  for k in pairs(t) do out[#out + 1] = k end
  table.sort(out)
  return out
end

-- What a `state_native` gives: findPath, with the found table behind asTable(). [files] and [game] docs/api/towns.md
local function native(read)
  return strict("state_native", { findPath = function(_, path)
    local v = read()
    for _, key in ipairs(path) do
      if v == nil then return nil end
      v = v[key]
    end
    if v == nil then return nil end
    return strict("NativeLuaTable", { asTable = function() return copy(v) end })
  end })
end

-- A script's saved state. Before the first save it is an empty table, not nil. [game] docs/api/game-script-lifecycle.md
-- get and set copy: the copies of a script module are separate Lua states that share it. [inferred]
local function newState(value)
  local state = strict("state", {
    get = function(self) return copy(self.value) end,
    set = function(self, v) self.value = copy(v) end,
    subscribeToEvent = function() end,
  })
  state.value = value or {}   -- after strict(): any field of a saved state may be absent
  return state
end

-- ---- components -------------------------------------------------------------------------------------------------

-- An object of no size at a point. getPosition is the middle of the box. [files] entity_util.tl
local function box(x, y) return { bbox = { min = { x = x, y = y, z = 0 }, max = { x = x, y = y, z = 0 } } } end

local World = {}
World.__index = World

function World:add(id, components)
  assert(self.entities[id] == nil, "entity " .. id .. " exists")
  self.entities[id] = components
  return components
end

-- A removed entity: getComponent throws for it from now on.
function World:remove(id) self.entities[id] = nil end

-- The state the base towns script makes for a town it has none for. [files] town_legacy_util.tl
local function baseTownState(id)
  return {
    townEntity = { entity = id, revision = { num = { 1, 0, 0 } } },
    constructionBoni = { xpIncrease = 0, trafficRatingIncrease = 0, reputationRecoveryBoost = 0 },
    eventFactors = {
      score = 1, marketingInitiatedTimestamp = 0, marketingParams = { durationMs = 0, lineCostFactor = 0.5 },
      itemDelivery = 1, numItemsDelivered = 0, averageItemsDelivered = 0, onTimeItemDelivery = 1, reasonToPenalty = {},
    },
    authorityScore = 1, cachedRatings = {},
  }
end

-- opts: x, y, active, initial, sizeFactors, cargoNeeds, name, built, target (per land use and level), demands (industrial),
-- noExperience (the base has no experience record for it).
function World:addTown(id, opts)
  opts = opts or {}
  self:add(id, {
    TOWN = { developmentActive = opts.active ~= false, initialLandUseCapacities = opts.initial or { 10, 10, 10 },
      sizeFactors = opts.sizeFactors or { 1, 1, 1 }, cargoNeeds = opts.cargoNeeds or { {}, {}, {} } },
    BOUNDING_VOLUME = box(opts.x or 0, opts.y or 0),
    name = opts.name or ("town" .. id),
    built = opts.built or { { 5 }, { 5 }, { 5 } }, target = opts.target or { { 10 }, { 10 }, { 10 } },
    demands = opts.demands or {},
  })
  local towns = self.townsState.value
  towns.townStates[#towns.townStates + 1] = baseTownState(id)
  towns.townEntity2index[id] = #towns.townStates
  if not opts.noExperience then self.experience.townState[id] = { experience = 0, level = 1, initialLevel = 1 } end
end

-- A town building with its construction (id + 2000) and person capacity (id + 1000).
-- opts: town, x, y, type (0 homes, 1 shops, 2 industry), level, file, stockList (-1: none, as in the game [game]).
function World:addBuilding(id, opts)
  self:add(id, {
    TOWN_BUILDING = { town = opts.town, level = opts.level or 1, personCapacity = id + 1000, stockList = opts.stockList or -1,
      construction = id + 2000, blockedDevelopment = false },
    BOUNDING_VOLUME = box(opts.x, opts.y),
  })
  self:add(id + 1000, { PERSON_CAPACITY = { type = opts.type, capacity = 5 } })
  self:add(id + 2000, { CONSTRUCTION = { fileName = opts.file or "", params = {}, townBuildings = { id },
    transf = { [13] = opts.x, [14] = opts.y } } })
end

function World:removeBuilding(id)
  for _, e in ipairs({ id, id + 1000, id + 2000 }) do self:remove(e) end
end

-- An industry with its construction (id + 1000) and stocks. stocks: { { cargoType, type, capacity }, ... }
function World:addIndustry(id, opts)
  self:add(id, { INDUSTRY = { construction = id + 1000 },
    STOCK_LIST = { stocks = opts.stocks, rules = opts.rules or {}, modifiers = { productivity = 1 } }, stockCounts = {} })
  self:add(id + 1000, { CONSTRUCTION = { fileName = "", params = {}, townBuildings = {}, transf = { [13] = opts.x, [14] = opts.y } } })
end

function World:removeIndustry(id) self:remove(id); self:remove(id + 1000) end

-- A street segment of no length, its two nodes both its first id. type: 0 normal, 1 bridge, 2 tunnel. opts: country (the
-- template), tram (the tram_new template), locked, owned (by the player), construction (the entity it belongs to).
function World:addEdge(id, x, y, kind, opts)
  opts = opts or {}
  local components = self:add(id, {
    BASE_EDGE = { node0 = id, node1 = id, type = kind or 0, roadDevelopmentLocked = opts.locked or false, position0 = { x = x, y = y },
      position1 = { x = x, y = y }, roadTemplate = opts.tram and "tram" or opts.country and "country" or "town" },
    BASE_EDGE_STREET = {}, TRANSPORT_NETWORK = { edges = {} }, BOUNDING_VOLUME = box(x, y),
  })
  if opts.owned then components.PLAYER_OWNED = { player = PLAYER } end
  self.edgeConstructions[id] = opts.construction
end

-- The BaseEdge of the segment at the node `node`, whatever entity it is now.
function World:edgeAt(node)
  for _, c in pairs(self.entities) do
    if c.BASE_EDGE and c.BASE_EDGE.node0 == node then return c.BASE_EDGE end
  end
end

-- opts: x, y, lines (ids), overflow, capacity
function World:addStation(id, opts)
  self:add(id, { STATION = {}, BOUNDING_VOLUME = box(opts.x, opts.y), lines = opts.lines,
    usage = { overflow = opts.overflow, terminalCapacity = opts.capacity } })
end

-- opts: modes, stops (a number), vehicles (ids), towns (ids it stops in), usage: { [cargo id] = { used, capacity } }
function World:addLine(id, opts)
  local stops = {}
  for i = 1, opts.stops do stops[i] = i end
  self:add(id, { LINE = { stops = stops, vehicleInfo = { transportModes = opts.modes } }, vehicles = opts.vehicles,
    towns = opts.towns or {}, usage = opts.usage })
end

-- ---- api --------------------------------------------------------------------------------------------------------

M.ENUM = {
  -- Values from the game's declarations. [files]
  StockListType = { InputStock = 0, OutputStock = 1 },
  BaseEdgeType = { NORMAL = 0, BRIDGE = 1, TUNNEL = 2 },
  -- Values of our own: the scripts only compare them.
  TransportMode = { CAR = 1, BUS = 2, TRAM = 3, ELECTRIC_TRAM = 4, TRAIN = 5, ELECTRIC_TRAIN = 6, TRUCK = 7 },
  LineProblem = { NOTHING = 0, NO_PATH = 1, ZERO_OR_ONE_STATION = 2, INCOMPATIBLE_STATIONS = 3, DOUBLE_STATIONS = 4 },
  DateFormat = { SHORT = 0 },
  MoveMode = { LINES = 0, WALK = 1 },
}

-- A C++ exception reaches Lua with this text only. [game] docs/api/game-script-lifecycle.md, "Errors inside engine callbacks"
local function engineException() error("std::exception", 0) end

local function makeApi(g)
  local function entity(e)
    local found = g.entities[e]
    if found == nil then error("Invalid entity", 0) end
    return found
  end

  -- Throws "Invalid entity" [game], for a removed entity [inferred]; nil when the entity exists without the component [game].
  -- docs/api/game-script-lifecycle.md, "Entity lookup". A field the component here does not have is an error.
  local function getComponent(e, kind)
    if kind == nil then unrecorded("getComponent without a component type") end
    local component = entity(e)[kind]
    if component and getmetatable(component) == nil then
      setmetatable(component, { __index = function(_, k) absentField(kind, k) end })
    end
    return component
  end

  -- An entity's own data for a call that takes it. What the call does for a removed entity is not recorded.
  local function data(e, field, call)
    local found = g.entities[e]
    if found == nil or found[field] == nil then unrecorded(call .. " for entity " .. tostring(e) .. " without " .. field) end
    return found[field]
  end

  -- The town calls. Only existing towns are recorded.
  local function perTown(field, call) return function(e) return copy(data(e, field, call)) end end

  local function position(e)
    local b = g.entities[e].BOUNDING_VOLUME.bbox
    return (b.max.x + b.min.x) / 2, (b.max.y + b.min.y) / 2
  end

  local function construction(id)
    local desc = g.constructions[id]
    if desc == nil then unrecorded("constructionRep.get(" .. tostring(id) .. ")") end
    return desc
  end
  local function findConstruction(name)
    for id, desc in pairs(g.constructions) do if desc.fileName == name then return id end end
    return -1   -- [files] the base scripts test for < 0
  end

  -- A road component is a copy, as the engine hands out: changing it changes no road. [inferred]
  local function componentCopy(e, kind)
    local component = getComponent(e, kind)
    if kind == "BASE_EDGE" and component then return setmetatable(copy(component), getmetatable(component)) end
    return component
  end
  local function command(kind, fields)
    fields.kind = kind
    return fields
  end
  -- A command for a town, building or industry that must exist: what it does for a removed one is not recorded.
  local function entityCommand(kind, e, component, fields)
    data(e, component, kind)
    fields.e = e
    return command(kind, fields)
  end

  local effects = {
    development = function(c) g.entities[c.e].TOWN.developmentActive = c.active end,
    initial = function(c) g.entities[c.e].TOWN.initialLandUseCapacities = copy(c.v) end,
    modifiers = function(c) g.entities[c.e].STOCK_LIST.modifiers = { productivity = c.value } end,
    stockAmount = function(c) g.entities[c.e].stockCounts[c.index] = c.n end,
    -- The segment is built anew: a new entity between the same nodes, not player owned. [inferred]
    road = function(c)
      local sp = c.p.streetProposal
      for i, old in ipairs(sp.edgesToRemove) do
        local components = g.entities[old]
        g.entities[old] = nil
        g.nextEdge = g.nextEdge + 1
        components.BASE_EDGE = copy(sp.edgesToAdd[i].comp)
        g.entities[g.nextEdge] = components
      end
    end,
    -- The construction stays and gets the other file; the building gets its type and level. [game] docs/api/builder-proposals.md
    proposal = function(c)
      if g.refuseProposals then return end
      local desc = construction(findConstruction(c.p.file))
      local con = g.entities[c.p.con].CONSTRUCTION
      con.fileName = c.p.file
      local building = g.entities[con.townBuildings[1]].TOWN_BUILDING
      building.level = desc.townBuildingParams.level
      g.entities[building.personCapacity].PERSON_CAPACITY.type = desc.townBuildingParams.landUseType
      g.balance = g.balance - 100
    end,
  }

  return strict("api", {
    gui = {
      game = { isMapEditor = function() return false end },
      -- Moves the camera to a map position. [game] docs/api/gui-react-plugins.md, "Camera"
      camera = { setManualCamera = function(at, distance) g.camera = { x = at.x, y = at.y, distance = distance } end },
    },
    type = {
      ComponentType = names([[BASE_EDGE BASE_EDGE_STREET BOUNDING_VOLUME CONSTRUCTION GAME_SCRIPT GAME_TIME INDUSTRY LINE
        PERSON_CAPACITY PLAYER_OWNED SIM_CARGO SIM_PERSON STATION STOCK_LIST TOWN TOWN_BUILDING TRANSPORT_NETWORK TRANSPORT_VEHICLE]]),
      Vec2f = { new = function(x, y) return { x = x, y = y } end },
      Clock = { new = function() return { getTime = function() return 0 end } end },   -- microseconds [game]
      StockList = { Modifiers = { new = function() return {} end } },
      EmissionGrid = { Type = { Noise = 0 } },
      enum = copy(M.ENUM),
      SegmentAndEntity = { new = function() return {} end },
      SimpleProposal = { new = function() return { streetProposal = {} } end },
    },
    util = {
      getDefaultDayDuration = function() return 1000 end,
      getDefaultYearDuration = function() return 365000 end,
      formatDate = function(date) return date end,
    },
    res = {
      -- `country` marks country road, highway and tram_new templates; of those, only the plain country roads are
      -- `simBuildable`. [files] the street templates
      streetTemplateRep = { find = function(name) return name end, get = function(name)
        return { country = name == "country" or name == "tram", simBuildable = name ~= "tram" }
      end },
      getBaseConfig = function()
        return { economyId = "economy", economy = { townDevelopment = { townGrowthMinDistrictFraction = 0 } } }
      end,
      cargoTypeRep = {
        -- Ids start at 0, which is passengers. [game] docs/api/transport-stops-lines.md
        getPassengerCargoTypeId = function() return 0 end,
        find = function(name) return g.cargoIds[name] end,
        getName = function(id) return "cargo" .. id end,
        get = function(id) return { category = id } end,
      },
      constructionRep = {
        find = findConstruction, get = construction,
        getAll = function()
          local out = {}
          for id, desc in pairs(g.constructions) do out[id] = desc.fileName end
          return out
        end,
      },
      genericRep = {
        find = function(name) return name end,
        get = function(name)
          if name ~= "::/game_mechanics/towns/town_growth_config.res" then unrecorded("genericRep " .. tostring(name)) end
          return { data = { expPerCargoItemToTown = 1, expPerPersonArriveAtTown = 1, expBaseTownLevel = g.expBaseTownLevel } }
        end,
      },
      economyRep = {
        find = function(name) return name end,
        get = function() return { cargoCategories = setmetatable({}, { __index = function() return { tier = 1 } end }) } end,
      },
    },
    engine = {
      getComponent = componentCopy,
      entityExists = function(e) return g.entities[e] ~= nil end,
      -- Only the types our scripts loop over. The game refuses PERSON_CAPACITY [game] and LINE [inferred: seen through
      -- getEntitiesWithComponent, docs/api/transport-signals.md]. An error in `fn` is logged, and the caller only gets
      -- "std::exception" [game].
      forEachEntityWithComponent = function(fn, kind)
        if kind ~= "TOWN" and kind ~= "INDUSTRY" and kind ~= "CONSTRUCTION" then
          unrecorded("forEachEntityWithComponent for " .. tostring(kind))
        end
        for _, e in ipairs(sortedKeys(g.entities)) do
          if g.entities[e] and g.entities[e][kind] ~= nil then
            local passed, err = pcall(fn, e)
            if not passed then
              g.log[#g.log + 1] = "Error message: " .. tostring(err)
              engineException()
            end
          end
        end
      end,
      config = { getModParams = function() return g.modParams end },
      util = {
        getWorld = function() return WORLD end,
        getPlayer = function() return PLAYER end,
        getEntityName = function(e) return data(e, "name", "getEntityName") end,
        getCalendarDate = function(ms) return "day " .. math.floor(ms / 1000) end,
        finance = { getPlayersBalance = function() return g.balance end },   -- nil with infinite money [files]
        octree = { findEntitiesInCircle = function(at, radius, kind)
          if kind ~= "STATION" and kind ~= "BASE_EDGE" then unrecorded("findEntitiesInCircle for " .. tostring(kind)) end
          g.searches[#g.searches + 1] = { x = at.x, y = at.y, kind = kind }
          local out = {}
          for _, e in ipairs(sortedKeys(g.entities)) do
            if g.entities[e][kind] ~= nil then
              local x, y = position(e)
              if (x - at.x) ^ 2 + (y - at.y) ^ 2 <= radius ^ 2 then out[#out + 1] = e end
            end
          end
          return out
        end },
        proposal = {
          -- Drops the last extension of the name, and gives nil when it finds no such file. [game] docs/api/builder-proposals.md
          refreshConstruction = function(con, file)
            local name = file:gsub("%.[^.]*$", "")
            if g.entities[con] == nil or findConstruction(name) < 0 then return nil end
            return { con = con, file = name }
          end,
          makeProposalData = function(p)
            if p == nil then unrecorded("makeProposalData(nil)") end
            return { errorState = { critical = true, messages = { "Collision" }, warnings = {} } }
          end,
        },
        station = {
          -- Throws for a removed stop [game] and for an entity without STATION [files]. docs/api/transport-stops-lines.md
          calculateStationUsage = function(e)
            if g.entities[e] == nil or g.entities[e].STATION == nil then engineException() end
            g.usageReads = g.usageReads + 1
            return copy(g.entities[e].usage)
          end,
        },
        line = {
          getLineProblems = function() return g.lineProblems end,   -- rows of line, problem, location [game]
          -- Keyed by cargo type id + 1, with a row for every cargo type. [game] docs/api/transport-stops-lines.md
          getLineCapacityUsages = function(line, flag)
            if flag ~= false then unrecorded("getLineCapacityUsages with " .. tostring(flag)) end
            local usage, out = data(line, "usage", "getLineCapacityUsages"), {}
            for id = 0, LAST_CARGO_ID do
              local u = usage[id] or { 0, 0 }
              out[id + 1] = { used = u[1], capacity = u[2] }
            end
            return out
          end,
        },
        town = {
          getTownLineUsage = function() return 0 end,
          computeActualTownBuildingCapacityPerType = perTown("built", "computeActualTownBuildingCapacityPerType"),
          computeWeightedTargetTownBuildingCapacityPerType = perTown("target", "computeWeightedTargetTownBuildingCapacityPerType"),
          computeUnweightedTargetTownBuildingCapacityPerType = perTown("target", "computeUnweightedTargetTownBuildingCapacityPerType"),
          isLineStoppingInTown = function(line, town)
            for _, t in ipairs(data(line, "towns", "isLineStoppingInTown")) do if t == town then return true end end
            return false
          end,
          isNeighbourTown = function() return true end,
        },
      },
      system = {
        gameScriptSystem = { getEntityForGameScript = function(name)
          return g.scripts[name] or unrecorded("getEntityForGameScript(" .. tostring(name) .. ")")
        end },
        streetSystem = { getNode2StreetEdgeMap = function()
          local out = {}
          for _, e in ipairs(sortedKeys(g.entities)) do
            local edge = g.entities[e].BASE_EDGE
            if edge then
              out[edge.node0] = out[edge.node0] or {}
              table.insert(out[edge.node0], e)
            end
          end
          return out
        end },
        -- Negative for a road of no construction. [files] view_manager_util.tl, mission_savegame_util.tl
        streetConnectorSystem = { getConstructionEntityForEdge = function(e) return g.edgeConstructions[e] or -1 end },
        townBuildingSystem = { getTown2BuildingMap = function()
          local out = {}
          for _, e in ipairs(sortedKeys(g.entities)) do
            local building = g.entities[e].TOWN_BUILDING
            if building then
              out[building.town] = out[building.town] or {}
              table.insert(out[building.town], e)
            end
          end
          return out
        end },
        emissionGridSystem = { getInterpolatedEmission = function() return 1 end },
        -- `index` counts from 0. Throws for an entity without STOCK_LIST. [game] docs/api/cargo-industry-stocks.md
        simEntityAtStockSystem = { getStockCount = function(e, index)
          local found = g.entities[e]
          if found == nil or found.STOCK_LIST == nil or found.STOCK_LIST.stocks[index + 1] == nil then engineException() end
          return found.stockCounts[index] or 0
        end },
        -- Rows of line, stop index. [game]
        lineSystem = { getLineStopsForStation = function(e)
          local out = {}
          for _, line in ipairs(data(e, "lines", "getLineStopsForStation")) do out[#out + 1] = { line, 1 } end
          return out
        end },
        transportVehicleSystem = { getLineVehicles = function(line) return data(line, "vehicles", "getLineVehicles") end },
      },
    },
    cmd = {
      makeEntitySetPlayerCmd = function(e, player) return entityCommand("owner", e, "INDUSTRY", { player = player }) end,
      makeStockListSetModifiersCmd = function(e, m) return entityCommand("modifiers", e, "STOCK_LIST", { value = m.productivity }) end,
      debug = { makeStockSetCargoAmountCmd = function(e, index, n)
        return entityCommand("stockAmount", e, "STOCK_LIST", { index = index, n = n })
      end },
      makeTownSetDevelopmentActiveCmd = function(e, active) return entityCommand("development", e, "TOWN", { active = active }) end,
      makeTownSetInitialLandUseCapacitiesCmd = function(e, v) return entityCommand("initial", e, "TOWN", { v = v }) end,
      makeTownUpdateCargoNeedsCmd = function(e, needs, update) return entityCommand("needs", e, "TOWN", { needs = needs, update = update }) end,
      makeTownDevelopAtCmd = function(at, streets, upgrades)
        return command("develop", { x = at.x, y = at.y, streets = streets, upgrades = upgrades })
      end,
      -- Throws for nil, which refreshConstruction gives when it fails. [game] docs/api/builder-proposals.md
      makeWorldBuildProposalCmd = function(p)
        if p == nil then error("Error decoding argument #2", 0) end
        return command(p.streetProposal and "road" or "proposal", { p = p })
      end,
      makeScriptingSendEventCmd = function(_, id, name, param)
        return command("event", { id = id, name = name, param = param, e = param.entity })
      end,
      -- Refuses a callback. [game] for update, docs/api/game-script-lifecycle.md; no script of ours needs one elsewhere.
      sendCommand = function(c, callback)
        if callback ~= nil then error("Callbacks are currently disallowed", 0) end
        if g.refuse(c.kind, c.e, c.active) then error("refused " .. c.kind .. " " .. tostring(c.e), 0) end
        g.sent[#g.sent + 1] = c
        if effects[c.kind] then effects[c.kind](c) end
      end,
    },
  })
end

-- ---- base modules -----------------------------------------------------------------------------------------------

local LEVELS = { [0] = "VeryPoor", "Poor", "Mediocre", "Good", "VeryGood", "Excellent" }
local AUTHORITY_XP = { VeryPoor = 0, Poor = 0.2, Mediocre = 0.4, Good = 0.6, VeryGood = 0.8, Excellent = 1 }

local function makeModules(g)
  local entity_util = {}
  -- Reads BOUNDING_VOLUME, so it throws "Invalid entity" for a removed entity too. [files] entity_util.tl
  function entity_util.getPosition(e)
    local volume = _G.api.engine.getComponent(e, "BOUNDING_VOLUME")
    if volume == nil then return nil end
    local a, b = volume.bbox.min, volume.bbox.max
    return { x = (a.x + b.x) / 2, y = (a.y + b.y) / 2, z = (a.z + b.z) / 2 }
  end
  -- nil for a removed entity. [files] entity_util.tl
  function entity_util.makeEntityAndRevision(e)
    if g.entities[e] == nil then return nil end
    return { entity = e, revision = { num = { 1, 0, 0 } } }
  end

  -- [files] town_util.tl, all of it: the arithmetic follows the game's functions.
  local town = { LineUsageRatingMultiplier = 2.0, SeveredConnectionPenalty = 1 / 3, GrowthLevelCacheKey = "growth_level" }
  -- Gives nil without a state or for a removed town, -1 for a town the state does not have.
  function town.findTownState(s, e)
    if s == nil or s.townStates == nil or g.entities[e] == nil then return nil end
    local index = s.townEntity2index[e]
    if index == nil or s.townStates[index] == nil then return -1 end
    return index, s.townStates[index]
  end
  function town.externalGetTownState(e)
    local _, t = town.findTownState(g.townsState:get(), e)
    return t
  end
  -- Indexes the town's state without a check.
  -- The authority factor of the town's growth level (town_cargo_util.tl) times its construction bonus.
  function town.getXpFactor(e)
    local t = town.externalGetTownState(e)
    local cached = t.cachedRatings[town.GrowthLevelCacheKey]
    local level = town.getRatingLevel(cached and cached.value or town.calculateGrowthLevelMultiplier(e, t))
    return AUTHORITY_XP[level] * (1 + (t.constructionBoni.xpIncrease or 0))
  end
  function town.getRatingSensitivity(_, name) return strict("rating", { traffic_congestion = 1, noise = 0 })[name] end
  function town.getCargoSupplyDemands(e) return { residential = {}, commercial = {}, industrial = g.entities[e].demands } end

  local reputation = { key = "urban_care", getRating = function(_, t) return t.eventFactors.score end }
  local noise = { key = "noise", getRating = function() return g.noiseRating end }
  function town.getAllRatings() return { reputation, noise } end
  function town.getRatingFromCache(r, e, t) return t.cachedRatings[r.key] or { value = r.getRating(e, t), critical = false } end
  function town.getRatingLevel(n) return LEVELS[math.min(n, 5)] end
  function town.getFactorRatingLevel(v) return LEVELS[math.min(5, math.floor(v * 6))] end
  function town.getRatingDeliveries() return { ratingLevelNumber = g.deliveryLevel } end
  function town.calculateGrowthLevelMultiplier() return 5 end   -- the top level, an experience factor of 1
  function town.getSeveredMainConnections() return g.severed end
  function town.logAuthorityRatings() end
  function town.getProposalStats(proposal) return { townStats = proposal } end

  function town.isMarketingActive(at, f)
    if at and f and f.marketingInitiatedTimestamp and f.marketingParams.durationMs then
      return at < f.marketingInitiatedTimestamp + f.marketingParams.durationMs
    end
    return false
  end
  function town.changeTownAuthorityPenalty(f, reason, delta, max)
    if not f.reasonToPenalty then return nil end
    local current = f.reasonToPenalty[reason] or 0
    local new = math.max(math.min(current + delta, math.max(max or 1, current)), 0)
    f.reasonToPenalty[reason] = new
    return new - current
  end
  function town.recoverReputation(f, amount, overrides)
    if f.score >= 1 then return end
    local kept = 0
    for reason, penalty in pairs(overrides) do kept = kept + math.min(f.reasonToPenalty[reason] or 0, penalty) end
    local open = 1 - f.score - kept
    local fraction = open <= 0 and 0 or 1 - math.min(amount, open) / open
    f.score = open <= 0 and 1 - kept or math.min(f.score + math.min(amount, open), 1)
    for reason, penalty in pairs(f.reasonToPenalty) do
      if overrides[reason] == nil then f.reasonToPenalty[reason] = fraction > 0 and penalty * fraction or nil
      elseif penalty > overrides[reason] and open > 0 then
        f.reasonToPenalty[reason] = overrides[reason] + fraction * (penalty - overrides[reason])
      end
    end
  end
  -- A new table, which has the campaign's two fields only while the campaign runs. The end of one stopped the game when a
  -- script read them from the new table. [game] docs/api/towns.md
  function town.applyEventDecay(f, sinceMs, now, bonus)
    local function towards1(v, step) return v < 1 and math.min(1, v + step) or math.max(1, v - step) end
    local out = { score = f.score, reasonToPenalty = f.reasonToPenalty, numItemsDelivered = 0 }
    if (f.marketingInitiatedTimestamp or -1) > 0 and now < f.marketingInitiatedTimestamp + (f.marketingParams.durationMs or 0) then
      out.marketingInitiatedTimestamp, out.marketingParams = f.marketingInitiatedTimestamp, f.marketingParams
    end
    local year = _G.api.util.getDefaultYearDuration()
    local window = year / 2
    out.averageItemsDelivered = sinceMs < window and f.averageItemsDelivered * (1 - sinceMs / window) + f.numItemsDelivered
      or f.numItemsDelivered * window / sinceMs
    out.onTimeItemDelivery = out.averageItemsDelivered < 50 and towards1(f.onTimeItemDelivery, sinceMs / (year * 2)) or f.onTimeItemDelivery
    out.itemDelivery = towards1(f.itemDelivery, 0.000001 * (1 + (bonus or 0)) * sinceMs)
    return out
  end
  -- `stats.impact` stands for the penalty the game computes from what was demolished.
  function town.applyEventStats(f, stats)
    local out = shallow(f)
    out.score = math.max(0, out.score - town.changeTownAuthorityPenalty(out, "DemolishedTownBuilding", stats.impact, 1))
    return out
  end
  function town.applyMarketingCampaign(f, params)
    local out = shallow(f)
    out.marketingInitiatedTimestamp, out.marketingParams = g.now, shallow(params)
    return out
  end

  local cargo = { growthPerTick = 0 }   -- [files] town_cargo_util.tl
  function cargo.getGrowthFactor() return 1 end
  function cargo.getLevelAndFraction(experience)
    if experience >= g.expBaseTownLevel then unrecorded("getLevelAndFraction above level 1") end
    return 1, experience / g.expBaseTownLevel, 0, g.expBaseTownLevel
  end

  -- The base towns script: makes its state in a new game [files]; what it does to the towns is left out.
  local base = {
    update = function(_, state, dt)
      g.baseCalls[#g.baseCalls + 1] = "update " .. dt
      if next(state:get()) == nil then
        local s = { townStates = {}, townEntity2index = {} }
        for _, e in ipairs(sortedKeys(g.entities)) do
          if g.entities[e].TOWN then
            s.townStates[#s.townStates + 1] = baseTownState(e)
            s.townEntity2index[e] = #s.townStates
          end
        end
        state:set(s)
      end
      return "base result"
    end,
    handleEvent = function(_, _, _, id, name)
      g.baseCalls[#g.baseCalls + 1] = id .. "/" .. name
      return "base result"
    end,
  }

  -- The GUI modules, as far as the town label and the held-back places window use them. [files] gui/main
  -- A recipe must give a layout or nothing: a bare widget stops the whole UI from loading [game]. A wrapper recipe gives
  -- what it wraps, and a Component's layout is a layout [files]. docs/api/gui-react-plugins.md, "What a recipe may return"
  local function isLayout(n) return type(n) == "table" and n.kind:match("Layout$") ~= nil end
  local function node(kind) return function(t)
    if kind == "Component" and t.layout ~= nil and not isLayout(t.layout) then error("Component layout is a " .. t.layout.kind, 2) end
    return { kind = kind, params = t }
  end end
  local function recipe(name, fn)
    return function(...)
      local n = fn(...)
      -- "original" stands for the replaced recipe, which gives a layout.
      if n ~= nil and n.kind ~= "original" and not isLayout(n) then error("Recipe child must be a layout: " .. name .. " gives a " .. n.kind, 0) end
      return n
    end
  end
  local react = strict("react", {
    RegisterRecipe = recipe,
    RegisterPluginRecipe = function(_, name, fn) return recipe(name, fn) end,
    -- A render of the window starts its states from the first again.
    RegisterWrapperRecipe = function(name, _, fn)
      return function(...)
        g.stateIndex = 0
        local n = fn(...)
        if n.kind ~= "Window" then error("Wrapper recipe " .. name .. " gives a " .. n.kind, 0) end
        return n
      end
    end,
    useState = function(first)
      g.stateIndex = g.stateIndex + 1
      local i = g.stateIndex
      if g.uiStates[i] == nil then g.uiStates[i] = first end
      return { old = function() return g.uiStates[i] end, set = function(_, v) g.uiStates[i] = v end }
    end,
    CallOriginalRecipe = function(original) return { kind = "original", recipe = original } end,
    setMouseTransparent = function() end,
  })
  local builtin = { type = { Orientation = { Horizontal = 0, Vertical = 1 }, ScrollBarPolicy = { AlwaysOff = 0, AsNeeded = 1 } } }
  for _, kind in ipairs({ "BoxLayout", "Button", "ComboBox", "ComboBoxItem", "Component", "ScrollArea", "TextView", "Window" }) do
    builtin[kind] = node(kind)
  end
  -- One window per recipe. g.window() renders the open one. [files] gui/main/game.tl
  local windows = strict("window_api", {
    addSingletonWindow = function(window, params) g.window = function() return window(params) end end,
    moveSingletonWindowToFront = function() end,
    removeAllWindows = function() g.window = nil end,
  })
  return {
    ["::/scripts/entity_util.tl"] = strict("entity_util", entity_util),
    ["::/game_mechanics/towns/town_util.tl"] = strict("town_util", town),
    ["::/game_mechanics/towns/town_cargo_util.tl"] = strict("town_cargo_util", cargo),
    ["::/game_mechanics/towns/towns.script.tl"] = base,
    ["::/game_mechanics/notifications/notification_util.tl"] = strict("notification_util", { defaultAutoDismissDurationMs = 1 }),
    ["::/gui/main/react.lua"] = react,
    ["::/gui/main/builtin.lua"] = strict("builtin", builtin),
    ["::/gui/main/main_mod_button_area.tl"] = strict("main_mod_button_area", { MainModButtonAreaExtension = "MainModButtonAreaExtension" }),
    ["::/gui/main/game_react_globals.tl"] = strict("game_react_globals", { getDefaultWindowApi = function() return windows end }),
    -- The first value is read at once; :old() gives the current one. [files] engine_react_util.tl
    ["::/gui/main/engine_react_util.tl"] = strict("engine_react_util", { useStepStateTimer = function(read)
      local value = read()
      return { old = function() return value end }
    end }),
    ["::/gui/main/town_hud_react_util.tl"] = strict("town_hud_react_util", { TownHudIcon = "TownHudIcon" }),
  }
end

-- ---- worlds and scripts -----------------------------------------------------------------------------------------

function M.new()
  local g = setmetatable({
    entities = {}, scripts = {}, sent = {}, log = {}, searches = {}, usageReads = 0, baseCalls = {}, now = 0, updateCount = 0,
    balance = 1000, modParams = { [""] = {}, [OUR_MOD] = {} }, constructions = {}, lineProblems = {},
    cargoIds = strict("cargo type", {}), expBaseTownLevel = 1000,
    noiseRating = 1, deliveryLevel = 3, severed = {}, refuseProposals = false, edgeConstructions = {}, nextEdge = 70000,
    refuse = function() return false end,   -- (kind, entity, active): whether a command throws
    uiStates = {}, stateIndex = 0,
  }, World)
  current = g
  g:add(WORLD, setmetatable({}, { __index = function(_, k)
    return k == "GAME_TIME" and { gameTime = g.now, updateCount = g.updateCount } or nil
  end }))
  g.townsState = newState({ townStates = {}, townEntity2index = {} })
  g.experience = { townState = {} }
  g:addScript(TOWN_CARGO_SCRIPT, { state = g.experience })
  g.modules = makeModules(g)
  _G.api = makeApi(g)
  _G.print = function(text) g.log[#g.log + 1] = tostring(text) end
  return g
end

local nextScript = 90000
-- A game script's entity, found by its resource name. [game] docs/api/game-script-lifecycle.md
function World:addScript(name, component)
  nextScript = nextScript + 1
  self:add(nextScript, { GAME_SCRIPT = component })
  self.scripts[name] = nextScript
end

-- Another script's saved state, read through state_native: nil until it has saved. `read` returns the state.
function World:addSavedScript(name, read)
  self:addScript(name, setmetatable({}, { __index = function(_, k)
    if k == "state_native" and next(read() or {}) ~= nil then return native(read) end
    absentField("GAME_SCRIPT", k)
    return nil
  end }))
end

-- Loads one of our modules fresh, with the base modules it asks for.
function World:load(file)
  for _, name in ipairs(ENGINE_MODULES) do LOADER.loaded["urban_development/" .. name] = nil end
  _G.ug_require = function(path)
    if path:sub(1, 3) == "::/" then
      return self.modules[path] or error("fake_game: base module " .. path .. " is not faked", 2)
    end
    return REAL.require(path)
  end
  local loaded, result = pcall(REAL.require, OUR_MOD .. "::/" .. file)
  _G.ug_require = REAL.require
  if not loaded then error(result, 0) end
  return result
end

-- Loads a game script. `state`: what it saved earlier, or a state object; none is a new game.
function World:start(file, state)
  local g = self
  local s = { script = g:load(file), state = state and rawget(state, "get") and state or newState(state) }
  function s:step(ms, dt)
    g.now, g.updateCount = g.now + ms, g.updateCount + 1
    return self.script.update({}, self.state, dt or 1)
  end
  function s:event(id, name, param) return self.script.handleEvent({}, self.state, "", id, name, param) end
  -- Delivers one item. The event has no other fields than these: `distance` is declared, but absent. [game]
  local nextItem = 80000
  function s:deliver(to, cargoType)
    nextItem = nextItem + 1
    g:add(nextItem, { SIM_CARGO = { cargoType = cargoType } })
    return self:event("TransportVehicleSystem", "OnCalcTicketPrice",
      { strict("CalcTicketPriceCargoEvent", { simEntity = nextItem, stockListEntity = to }) })
  end
  -- One person arrives by line at a building, from `from`.
  function s:arrive(to, from)
    nextItem = nextItem + 1
    g:add(nextItem, { SIM_PERSON = { targetOrAtEntity = to, lastMoveMode = M.ENUM.MoveMode.LINES, destinations = { from, to }, lastNonResType = 1 } })
    return self:event("SimPersonSystem", "OnToArriveAtDestination", { entities = { nextItem } })
  end
  return s
end

function World:sentOf(kind, e)
  local out = {}
  for _, c in ipairs(self.sent) do
    if (c.kind == kind or c.name == kind or c.id == kind) and (e == nil or c.e == e) then out[#out + 1] = c end
  end
  return out
end

-- The first printed line with this text, or nil. Our scripts catch their errors and print them with "PROBLEM".
function World:logged(text)
  for _, line in ipairs(self.log) do if line:find(text, 1, true) then return line end end
  return nil
end

function World:restore() _G.api, _G.print, _G.ug_require = nil, REAL.print, REAL.require end

-- A test in a world of its own. It fails when a script logged an error, unless the test sets `g.problemsExpected`, and
-- when anything asked the fake for something it has no recorded behaviour for. `fn` gets the world.
function M.case(name, fn)
  T.test(name, function()
    local g = M.new()
    local passed, err = pcall(fn, g)
    local problem = not g.problemsExpected and g:logged("PROBLEM")
    g:restore()
    if g.unknown then error(g.unknown .. (passed and "" or "\n     " .. tostring(err)), 0) end
    if not passed then error(tostring(err) .. (problem and "\n     logged: " .. problem or ""), 0) end
    if problem then error("the script logged " .. problem .. "\n     " .. tostring(g:logged("Error message:") or ""), 0) end
  end)
end

return M
