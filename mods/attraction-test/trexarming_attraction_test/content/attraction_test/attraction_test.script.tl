-- ENGINE, throwaway test. Logs who visits the test attractions and what that does to the towns' shops. Changes nothing in
-- the game. Every line starts with ATTRACT. A report starts at loading (the baseline) and then every REPORT_DAYS game days:
--   REPORT      the day, people on the map, number of attractions
--   ATTRACTION  one per attraction: people assigned to it (it is their shop destination) with way of travelling and home
--               town, and the arrivals counted since the last report
--   TOWN        used/capacity per land use, target capacity, cargo supplied/needed per land use
--   TRIPS       shopping trips by the town's residents since the last report, to shops and to attractions, and a sample
--               of residents with where they shop
-- An "attraction" is anything with COMMERCIAL person capacity that is not a town building, so a finished landmark is
-- logged as well. Triples are walk/drive/line.
local MOD_ID <const> = "trexarming_attraction_test"
local PREFIX <const> = "ATTRACT"
local REPORT_DAYS <const> = 10
local CHECK_DAYS <const> = 0.1       -- how often a copy of this script looks whether something is due
local SAMPLE_HOMES <const> = 40      -- about this many homes are sampled per town
local SHOP_DESTINATION <const> = 2   -- SIM_PERSON.destinations and moveModes: 1 home, 2 shop, 3 work
local LAND_USES <const> : {string} = { "homes", "shops", "work" }

local type Modes = {integer}         -- walk, drive, line, unknown

local record Arrivals
  modes : Modes
  homes : {string : integer}         -- by home town name
end

local record Trips
  shops : Modes
  attractions : Modes
end

-- Shared by all copies of the script module (docs/api/game-script-lifecycle.md).
local record AttractionTestState
  nextReportMs : number
  day0 : integer
  queue : {Engine.Entity}                 -- towns still to log in this report, one per update
  strides : {string : integer}            -- per town: homes whose entity id divides by this are sampled
  arrivals : {string : Arrivals}          -- per attraction, since the last report
  trips : {string : Trips}                -- per home town, since that town's last line
  lastEvent : string
end

local function say(text : string)
  print(PREFIX .. " " .. text)
end

local function gameTimeMs() : number
  return (api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME) as Engine.Component.GameTime).gameTime
end

local function nameOf(e : Engine.Entity) : string
  local n = api.engine.getComponent(e, api.type.ComponentType.NAME) as Engine.Component.Name
  return n and n.name or "?"
end

local function townOf(building : Engine.Entity) : Engine.Entity
  if building == nil or building < 0 or not api.engine.entityExists(building) then return nil end
  local b = api.engine.getComponent(building, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
  return b and b.town
end

local function addMode(modes : Modes, mode : any)
  local all = api.type["enum"].MoveMode
  local i = mode == all.WALK and 1 or mode == all.DRIVE and 2 or mode == all.LINES and 3 or 4
  modes[i] = modes[i] + 1
end

local function modesText(modes : Modes) : string
  local text = string.format("%d/%d/%d", modes[1], modes[2], modes[3])
  return modes[4] > 0 and text .. " unknown=" .. modes[4] or text
end

local function countsText(counts : {string : integer}) : string
  local names : {string} = {}
  for name in pairs(counts) do names[#names + 1] = name end
  table.sort(names, function(a : string, b : string) : boolean return counts[a] > counts[b] end)
  local parts : {string} = {}
  for _, name in ipairs(names) do parts[#parts + 1] = name .. "=" .. counts[name] end
  return "[" .. table.concat(parts, ", ") .. "]"
end

local function addHome(counts : {string : integer}, person : Engine.Component.SimPerson)
  local town = townOf(person.destinations[1])
  local name = town and nameOf(town) or "no home"
  counts[name] = (counts[name] or 0) + 1
end

local function person(e : Engine.Entity) : Engine.Component.SimPerson
  return api.engine.getComponent(e, api.type.ComponentType.SIM_PERSON) as Engine.Component.SimPerson
end

local function towns() : {Engine.Entity}
  local found : {Engine.Entity} = {}
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    found[#found + 1] = e
  end, api.type.ComponentType.TOWN)
  return found
end

-- The game refuses to loop over PERSON_CAPACITY, so go through each town's constructions (every construction has a
-- closest town) and their subconstructions, which are the entities that hold the capacity.
local function findAttractions() : {Engine.Entity}
  local found : {Engine.Entity} = {}
  for _, town in ipairs(towns()) do
    for _, construction in ipairs(api.engine.system.streetConnectorSystem.getTownClosestConstructions(town)) do
      local c = api.engine.getComponent(construction, api.type.ComponentType.CONSTRUCTION) as Engine.Component.Construction
      for _, e in ipairs(c.subconstructions) do
        local capacity = api.engine.getComponent(e, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
        if capacity and capacity.type == api.type["enum"].LandUseType.COMMERCIAL
            and not api.engine.getComponent(e, api.type.ComponentType.TOWN_BUILDING) then
          found[#found + 1] = e
        end
      end
    end
  end
  return found
end

local function logAttraction(s : AttractionTestState, e : Engine.Entity)
  local streets = api.engine.system.streetConnectorSystem
  local construction = streets.getConstructionEntityForSubconstruction(e)
  local c = api.engine.getComponent(construction, api.type.ComponentType.CONSTRUCTION) as Engine.Component.Construction
  local capacity = api.engine.getComponent(e, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity

  local modes : Modes = { 0, 0, 0, 0 }
  local homes : {string : integer} = {}
  local assigned = api.engine.system.simPersonSystem.getSimPersonsForDestination(e)
  for _, p in ipairs(assigned) do
    local sim = person(p)
    addMode(modes, sim.moveModes[SHOP_DESTINATION])
    addHome(homes, sim)
  end
  local came = s.arrivals[tostring(e)] or { modes = { 0, 0, 0, 0 }, homes = {} }
  say(string.format("ATTRACTION e=%d %s in=%s weight=%s banned=%d assigned=%d/%d byMode=%s homes=%s arrivals byMode=%s homes=%s",
    e, tostring(c.fileName), nameOf(streets.getConstructionClosestTown(construction)),
    tostring(capacity.pathfindingPreference.destinationWeight), #capacity.pathfindingPreference.disallowedMoveModes,
    #assigned, capacity.capacity, modesText(modes), countsText(homes), modesText(came.modes), countsText(came.homes)))
end

local function sum(levels : {integer}) : integer
  local total = 0
  for _, n in ipairs(levels) do total = total + n end
  return total
end

local function logTown(town : Engine.Entity)
  local usage = api.engine.util.town.getTownCapacityUsage(town)
  local target = api.engine.util.town.computeUnweightedTargetTownBuildingCapacityPerType(town)
  local all = api.type["enum"].LandUseType
  local landUses = { all.RESIDENTIAL, all.COMMERCIAL, all.INDUSTRIAL }
  local parts : {string} = {}
  for i, use in ipairs(LAND_USES) do
    local cargo : {string} = {}
    for id, supplyAndLimit in pairs(api.engine.system.townBuildingSystem.getCargoSupplyAndLimit(town, landUses[i])) do
      cargo[#cargo + 1] = string.format("%s %.0f/%.0f", api.res.cargoTypeRep.getName(id):match("([^/]+)%.cargo$") or tostring(id),
        supplyAndLimit[1], math.floor(supplyAndLimit[2]))
    end
    table.sort(cargo)
    parts[i] = string.format("%s=%d/%d target=%d cargo[%s]", use, usage[i].used, usage[i].capacity,
      sum(target[i] as {integer}), table.concat(cargo, ", "))
  end
  say(string.format("TOWN %s %s", nameOf(town), table.concat(parts, " ")))
end

-- Where the residents of a fixed sample of homes shop. New homes join the sample as the town grows, so compare shares.
local function logTrips(s : AttractionTestState, town : Engine.Entity)
  local key = tostring(town)
  local buildings = api.engine.system.townBuildingSystem.getTown2BuildingMap()[town] or {}
  s.strides[key] = s.strides[key] or math.max(1, math.floor(#buildings / 2 / SAMPLE_HOMES))   -- about half are homes
  local people, own, other, attraction, none = 0, 0, 0, 0, 0
  for _, building in ipairs(buildings) do
    if building % s.strides[key] == 0 then
      local home = (api.engine.getComponent(building, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding).personCapacity
      local capacity = api.engine.getComponent(home, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
      if capacity and capacity.type == api.type["enum"].LandUseType.RESIDENTIAL then
        for _, p in ipairs(api.engine.system.simPersonSystem.getSimPersonsForDestination(home)) do
          local shop = person(p).destinations[SHOP_DESTINATION]
          people = people + 1
          if shop == nil or shop < 0 then
            none = none + 1
          else
            local shopTown = townOf(shop)
            if shopTown == town then own = own + 1
            elseif shopTown then other = other + 1
            else attraction = attraction + 1 end
          end
        end
      end
    end
  end
  local trips = s.trips[key] or { shops = { 0, 0, 0, 0 }, attractions = { 0, 0, 0, 0 } }
  say(string.format("TRIPS %s toShops=%s toAttractions=%s sample=%d shopIn ownTown=%d otherTown=%d attraction=%d none=%d",
    nameOf(town), modesText(trips.shops), modesText(trips.attractions), people, own, other, attraction, none))
end

local function startReport(s : AttractionTestState, now : number)
  local day = math.floor(now / api.util.getDefaultDayDuration())
  s.day0 = s.day0 or day
  local attractions = findAttractions()
  say(string.format("REPORT day=%d sinceStart=%d people=%d attractions=%d", day, day - s.day0,
    api.engine.system.simPersonSystem.getCount(), #attractions))
  for _, e in ipairs(attractions) do logAttraction(s, e) end
  s.arrivals = {}
  s.queue = towns()
end

local function logRegistration()
  for _, name in ipairs({ "attraction_w1", "attraction_w2", "attraction_w2_lines" }) do
    local id = api.res.constructionRep.find(MOD_ID .. "::/attraction_test/" .. name .. ".con")
    say(string.format("REGISTERED %s %s", name, id >= 0 and "yes" or "NO"))
  end
end

-- Per copy of the module.
local subscribed = false
local nextCheckMs = 0.0

local function step(state : GameScriptState<AttractionTestState>)
  local now = gameTimeMs()
  if now < nextCheckMs then return end
  nextCheckMs = now + CHECK_DAYS * api.util.getDefaultDayDuration()

  local s = state:get()
  if s == nil or s.queue == nil then
    s = { nextReportMs = 0, queue = {}, strides = {}, arrivals = {}, trips = {}, lastEvent = "" }
    say("START " .. MOD_ID)
    logRegistration()
  end
  if #s.queue > 0 then
    local town = table.remove(s.queue)
    state:set(s)   -- claimed before the work, so another copy takes the next town
    logTown(town)
    logTrips(s, town)
    s.trips[tostring(town)] = nil
    state:set(s)
  elseif now >= s.nextReportMs then
    s.nextReportMs = now + REPORT_DAYS * api.util.getDefaultDayDuration()
    state:set(s)
    startReport(s, now)
    state:set(s)
  end
end

-- Counts people arriving at their shop destination; arrivals at home and work are left out.
local function countArrivals(s : AttractionTestState, entities : {Engine.Entity})
  for _, e in ipairs(entities) do
    local sim = person(e)
    local target = sim.targetOrAtEntity
    if target >= 0 and target == sim.destinations[SHOP_DESTINATION] then
      local isShop = townOf(target) ~= nil
      local home = townOf(sim.destinations[1])
      if home then
        local trips = s.trips[tostring(home)] or { shops = { 0, 0, 0, 0 }, attractions = { 0, 0, 0, 0 } }
        s.trips[tostring(home)] = trips
        addMode(isShop and trips.shops or trips.attractions, sim.lastMoveMode)
      end
      if not isShop then
        local came = s.arrivals[tostring(target)] or { modes = { 0, 0, 0, 0 }, homes = {} }
        s.arrivals[tostring(target)] = came
        addMode(came.modes, sim.lastMoveMode)
        addHome(came.homes, sim)
      end
    end
  end
end

local function guarded(fn : function())
  local ok, err = pcall(function() : string
    fn()
    return ""
  end)
  if not ok then say("PROBLEM " .. tostring(err)) end
end

local ret : GameScript<AttractionTestState> = {
  update = function(_userParams : table, state : GameScriptState<AttractionTestState>, dt : number) : any
    if not subscribed then
      subscribed = true
      state:subscribeToEvent("OnToArriveAtDestination")
    end
    if dt == 0.0 then return end
    guarded(function() step(state) end)
  end,

  handleEvent = function(_userParams : table, state : GameScriptState<AttractionTestState>, _src : string, id : string, name : string, param : any) : any
    if not (id == "SimPersonSystem" and name == "OnToArriveAtDestination") then return nil end
    guarded(function()
      local s = state:get()
      if s == nil or s.trips == nil then return end
      local entities = (param as table).entities as {Engine.Entity}
      -- In case the same event reaches more than one copy.
      local key = string.format("%s:%s:%d", tostring(gameTimeMs()), tostring(entities[1]), #entities)
      if s.lastEvent == key then return end
      s.lastEvent = key
      countArrivals(s, entities)
      state:set(s)
    end)
    return nil
  end,
}

return ret
