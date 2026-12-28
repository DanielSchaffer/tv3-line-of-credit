-- ENGINE, throwaway test. Logs what the game does with the depot, the market and the test cargo (every line starts with DEPOTTEST).
-- Questions 1-5 of the brief; question 6 is done by hand. No balancing, no UI.
local MOD_ID <const> = "danielschaffer_depot_test"
local CARGO_NAME <const> = MOD_ID .. "::/depot_test/supply.cargo"
local PREFIX <const> = "DEPOTTEST"
local STEP_DAYS <const> = 5          -- how often the depot and market are read, and town needs checked
local SWITCH_DAYS <const> = 90       -- how often the depot's productivity is switched
local LOW <const> = 0.2
local HIGH <const> = 1.0
local RADIUS <const> = 300           -- metres: "within a fixed radius of the depot" in the ticket lines
local FREE_TICKET_LINES <const> = 300  -- town-building ticket lines of other cargo before only every 100th is logged (never within RADIUS of a depot)
local DEPOT_DAYS <const> = 1         -- how often the known depot positions are refreshed, so a new depot counts at once

-- The state is shared by all copies of the script module (docs/api/game-script-lifecycle.md), so it also says which copy
-- is due: whoever finds the time reached sets the next time first, and the others skip.
local record DepotTestState
  nextStepMs : number
  nextSwitchMs : number
  switchCount : integer
  needs : {string : string}
  lastEvent : string
  ticketLines : integer
  depotPositions : {{number}}
  nextDepotMs : number
  owned : {string : string}
end

local function say(text : string)
  print(PREFIX .. " " .. text)
end

local registeredLogged = false

-- Is each construction known to the game, and in which menus is it listed? Tells "not loaded" from "loaded but not shown".
local function logRegistration()
  if registeredLogged then return end
  registeredLogged = true
  for _, name in ipairs({ "depot", "market" }) do
    local fileName = MOD_ID .. "::/depot_test/" .. name .. ".con"
    local id = api.res.constructionRep.find(fileName)
    if id < 0 then
      say(string.format("REGISTERED %s NO (%s not found)", name, fileName))
    else
      local desc = api.res.constructionRep.get(id)
      local menus : {string} = {}
      for _, c in ipairs(desc.menuCategory.categories) do
        menus[#menus + 1] = string.format("%s/%s@%d", c.category, table.concat(c.filterCategories or {}, "+"), c.order)
      end
      say(string.format("REGISTERED %s yes menus=[%s] years=%s-%s isIndustry=%s placementTag=%s templates=%d",
        name, table.concat(menus, ","), tostring(desc.availability.yearFrom), tostring(desc.availability.yearTo),
        tostring(desc.isIndustry), tostring(desc.placementTag), #desc.constructionTemplates))
    end
  end
end

local subscribed = false

local function gameTimeMs() : number
  return (api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME) as Engine.Component.GameTime).gameTime
end

local function dayMs() : number
  return api.util.getDefaultDayDuration()
end

local function nameOf(e : Engine.Entity) : string
  local n = api.engine.getComponent(e, api.type.ComponentType.NAME) as Engine.Component.Name
  return n and n.name or "?"
end

local function cargoName(id : integer) : string
  return api.res.cargoTypeRep.getName(id) or tostring(id)
end

local function position(construction : Engine.Entity) : {number}
  local c = api.engine.getComponent(construction, api.type.ComponentType.CONSTRUCTION) as Engine.Component.Construction
  return { c.transf[13], c.transf[14] }
end

-- Our industries are told apart by their stocks: the depot has an output stock of the test cargo, the market an input stock.
local function kindOf(stockList : Engine.Component.StockList, cargoId : integer) : string
  for _, stock in ipairs(stockList.stocks) do
    if stock.cargoType == cargoId then
      return stock.type == api.type["enum"].StockListType.OutputStock and "depot" or "market"
    end
  end
  return nil
end

local function stockLine(e : Engine.Entity, stockList : Engine.Component.StockList) : string
  local parts : {string} = {}
  for i, stock in ipairs(stockList.stocks) do
    parts[#parts + 1] = string.format("%s=%d/%d", cargoName(stock.cargoType), api.engine.system.simEntityAtStockSystem.getStockCount(e, i - 1), stock.capacity)
  end
  return table.concat(parts, " ")
end

-- Q1, Q3: where our buildings are, and what the depot holds and makes.
local function readSites(s : DepotTestState, cargoId : integer, now : number)
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local stockList = api.engine.getComponent(e, api.type.ComponentType.STOCK_LIST) as Engine.Component.StockList
    local industry = api.engine.getComponent(e, api.type.ComponentType.INDUSTRY) as Engine.Component.Industry
    local kind = stockList and kindOf(stockList, cargoId)
    if not kind then return end
    local pos = position(industry.construction)
    local extra = ""
    if kind == "depot" then
      local produced = {}
      for _, rd in ipairs(stockList.ruleDatas) do
        local last = rd.applyHistory[#rd.applyHistory]
        produced[#produced + 1] = string.format("applies=%d lastInterval=%s", #rd.applyHistory, last and tostring(last.interval) or "-")
      end
      extra = string.format(" productivity=%s producedPerYear=%d %s", tostring(stockList.modifiers.productivity),
        api.engine.util.stock.getCargoProducedPerYear(e, cargoId), table.concat(produced, ";"))
    end
    say(string.format("SITE %s e=%d at=(%.0f,%.0f) day=%d stocks[%s]%s", kind, e, pos[1], pos[2], math.floor(now / dayMs()), stockLine(e, stockList), extra))
  end, api.type.ComponentType.INDUSTRY)
end

-- Q4: the depot positions the ticket lines measure against. Cheap, so it runs every game day.
local function refreshDepots(s : DepotTestState, cargoId : integer, now : number)
  local positions : {{number}} = {}
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local stockList = api.engine.getComponent(e, api.type.ComponentType.STOCK_LIST) as Engine.Component.StockList
    local industry = api.engine.getComponent(e, api.type.ComponentType.INDUSTRY) as Engine.Component.Industry
    if stockList and kindOf(stockList, cargoId) == "depot" then positions[#positions + 1] = position(industry.construction) end
  end, api.type.ComponentType.INDUSTRY)
  s.depotPositions = positions
  s.nextDepotMs = now + DEPOT_DAYS * dayMs()
end

-- Q3: switch the depot between two clearly different productivities.
local function switchProductivity(s : DepotTestState, cargoId : integer)
  s.switchCount = s.switchCount + 1
  local value = s.switchCount % 2 == 1 and LOW or HIGH
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local stockList = api.engine.getComponent(e, api.type.ComponentType.STOCK_LIST) as Engine.Component.StockList
    if stockList and kindOf(stockList, cargoId) == "depot" then
      local modifiers = api.type.StockList.Modifiers.new()
      modifiers.productivity = value
      api.cmd.sendCommand(api.cmd.makeStockListSetModifiersCmd(e, modifiers))
      say(string.format("SWITCH depot e=%d productivity %s -> %s", e, tostring(stockList.modifiers.productivity), tostring(value)))
    end
  end, api.type.ComponentType.INDUSTRY)
end

-- The level the base town script keeps for a town (same lookup as town-rci's town_growth.script.tl).
local VANILLA_GAME_SCRIPT <const> = "::/game_mechanics/towns/town_cargo.gs"

local function townLevel(e : Engine.Entity) : string
  local scriptEntity = api.engine.system.gameScriptSystem.getEntityForGameScript(VANILLA_GAME_SCRIPT)
  local comp = api.engine.getComponent(scriptEntity, api.type.ComponentType.GAME_SCRIPT) as Engine.Component.GameScript<TownsGrowthState>
  local data : TownsGrowthState.TownData
  if comp.state_native then
    local found = comp.state_native:findPath({"townState", e}) as NativeLuaTable
    data = found and found:asTable() as TownsGrowthState.TownData or nil
  else
    data = comp.state and comp.state.townState and comp.state.townState[e] or nil
  end
  return data and tostring(data.level) or "?"
end

-- Q5: each town's needs per land use, logged at the start and again when they change.
local LAND_USES <const> = { "homes", "shops", "industry" }

local function readNeeds(s : DepotTestState)
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local town = api.engine.getComponent(e, api.type.ComponentType.TOWN) as Engine.Component.Town
    local parts : {string} = {}
    for use, list in ipairs(town.cargoNeeds) do
      local items : {string} = {}
      for _, need in ipairs(list) do items[#items + 1] = string.format("%s:%s", cargoName(need[1]), tostring(need[2])) end
      parts[#parts + 1] = string.format("%s=[%s]", LAND_USES[use] or tostring(use), table.concat(items, ","))
    end
    local text = "level=" .. townLevel(e) .. " " .. table.concat(parts, " ")
    local key = tostring(e)
    if s.needs[key] ~= text then
      say(string.format("NEEDS %s %s %s", nameOf(e), s.needs[key] == nil and "start" or "changed", text))
      s.needs[key] = text
    end
  end, api.type.ComponentType.TOWN)
end

-- Makes the player the owner of each of our depots and markets once, so Industry Control (which removes industries whose
-- INDUSTRY entity has no PLAYER_OWNED) leaves them alone. Runs on every update, before the step timer, so a new building
-- is claimed on the first update after it appears. Edge case, not handled: a saved owned[] entry whose entity id is reused.
local function ownerOf(e : Engine.Entity) : string
  local owned = api.engine.getComponent(e, api.type.ComponentType.PLAYER_OWNED) as Engine.Component.PlayerOwned
  return owned and tostring(owned.player) or "none"
end

local function claimOwnership(s : DepotTestState, cargoId : integer)
  s.owned = s.owned or {}
  local player = api.engine.util.getPlayer()
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local key = tostring(e)
    local phase = s.owned[key]
    if phase == "done" then return end
    if phase == "sent" then   -- the command is queued, so the owner is read on the update after it was sent
      say(string.format("OWNER after e=%d industryEntity=%s (player=%d)", e, ownerOf(e), player))
      s.owned[key] = "done"
      return
    end
    local stockList = api.engine.getComponent(e, api.type.ComponentType.STOCK_LIST) as Engine.Component.StockList
    local kind = stockList and kindOf(stockList, cargoId)
    if not kind then return end
    local industry = api.engine.getComponent(e, api.type.ComponentType.INDUSTRY) as Engine.Component.Industry
    say(string.format("OWNER before %s e=%d industryEntity=%s construction=%s", kind, e, ownerOf(e), ownerOf(industry.construction)))
    api.cmd.sendCommand(api.cmd.makeEntitySetPlayerCmd(e, player))
    s.owned[key] = "sent"
  end, api.type.ComponentType.INDUSTRY)
end

local function runStep(state : GameScriptState<DepotTestState>)
  local s = state:get()
  local now = gameTimeMs()
  if s == nil or s.needs == nil then
    s = { nextStepMs = 0, nextSwitchMs = now + SWITCH_DAYS * dayMs(), switchCount = 0, needs = {}, lastEvent = "", ticketLines = 0, depotPositions = {}, nextDepotMs = 0, owned = {} }
    say("START mod " .. MOD_ID)
  end
  local cargoId = api.res.cargoTypeRep.find(CARGO_NAME)
  if cargoId >= 0 then
    claimOwnership(s, cargoId)
    state:set(s)
  end
  if cargoId >= 0 and now >= s.nextDepotMs then
    refreshDepots(s, cargoId, now)
    state:set(s)
  end
  if now < s.nextStepMs then return end
  s.nextStepMs = now + STEP_DAYS * dayMs()
  local doSwitch = now >= s.nextSwitchMs
  if doSwitch then s.nextSwitchMs = now + SWITCH_DAYS * dayMs() end
  state:set(s)   -- claim the step before reading anything, so a second copy skips it
  logRegistration()

  if cargoId < 0 then say("PROBLEM cargo type not found: " .. CARGO_NAME) return end
  readNeeds(s)
  readSites(s, cargoId, now)
  if doSwitch then switchProductivity(s, cargoId) end
  state:set(s)
end

local function subscribe(state : GameScriptState<DepotTestState>)
  if subscribed then return end
  subscribed = true
  state:subscribeToEvent("OnCalcTicketPrice")
end

local function nearestDepot(s : DepotTestState, p : {number}) : number
  local best : number = nil
  for _, d in ipairs(s.depotPositions) do
    local dist = math.sqrt((d[1] - p[1]) ^ 2 + (d[2] - p[2]) ^ 2)
    if best == nil or dist < best then best = dist end
  end
  return best
end

-- Q2, Q4: one line per delivered item. Town building: building, type, cargo, distance to the nearest depot. Industry
-- (the market): its price, which is what the player is paid.
local function logTicket(s : DepotTestState, p : CalcTicketPriceCargoEvent, cargoId : integer)
  if p.stockListEntity < 0 then return end
  local simCargo = api.engine.getComponent(p.simEntity, api.type.ComponentType.SIM_CARGO) as Engine.Component.SimCargo
  local isTest = simCargo.cargoType == cargoId
  local building = api.engine.getComponent(p.stockListEntity, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
  if building then
    s.ticketLines = s.ticketLines + 1
    local pos = position(building.construction)
    local dist = nearestDepot(s, pos)
    local near = dist ~= nil and dist <= RADIUS
    if not isTest and not near and s.ticketLines > FREE_TICKET_LINES and s.ticketLines % 100 ~= 0 then return end
    local capacity = api.engine.getComponent(building.personCapacity, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
    say(string.format("TICKET townBuilding stock=%d building=%d town=%s type=%s cargo=%s price=%s distanceToDepot=%s within%d=%s",
      p.stockListEntity, building.construction, nameOf(building.town), capacity and tostring(capacity.type) or "?", cargoName(simCargo.cargoType),
      tostring(p.basePrice), dist and string.format("%.0f", dist) or "-", RADIUS, tostring(near)))
    return
  end
  local industry = api.engine.getComponent(p.stockListEntity, api.type.ComponentType.INDUSTRY) as Engine.Component.Industry
  if industry and isTest then
    local balance = api.engine.util.finance.getPlayersBalance(api.engine.util.getPlayer())
    say(string.format("TICKET industry stock=%d cargo=%s price=%s distance=%s balance=%s",
      p.stockListEntity, cargoName(simCargo.cargoType), tostring(p.basePrice), tostring(p.distance), tostring(balance)))
  end
end

local ret : GameScript<DepotTestState> = {
  update = function(_userParams : table, state : GameScriptState<DepotTestState>, dt : number) : any
    subscribe(state)
    if dt == 0.0 then return end
    local ok, err = pcall(function() : string
      runStep(state)
      return ""
    end)
    if not ok then say("PROBLEM " .. tostring(err)) end
  end,

  handleEvent = function(_userParams : table, state : GameScriptState<DepotTestState>, _src : string, id : string, name : string, param : any) : any
    if not (id == "TransportVehicleSystem" and name == "OnCalcTicketPrice") then return nil end
    local ok, err = pcall(function() : string
      local s = state:get()
      if s == nil or s.needs == nil then return "" end
      local cargoId = api.res.cargoTypeRep.find(CARGO_NAME)
      -- The same event can reach more than one copy; the first to see it logs it.
      local key = tostring(gameTimeMs()) .. ":" .. tostring((param as {CalcTicketPriceCargoEvent})[1].simEntity)
      if s.lastEvent == key then return "" end
      s.lastEvent = key
      for _, p in ipairs(param as {CalcTicketPriceCargoEvent}) do logTicket(s, p, cargoId) end
      state:set(s)
      return ""
    end)
    if not ok then say("PROBLEM " .. tostring(err)) end
    return nil
  end,
}

return ret
