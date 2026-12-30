-- ENGINE, throwaway test. Logs what the game does with the depot, the market and the test cargo (every line starts with DEPOTTEST),
-- and sets each depot's productivity from the planks, bricks, cement and tools delivered to the town industry around it
-- (the rule and its tuning values are in depot_rule.tl). No UI.
-- Lines: OUTPUT (per depot, every LOG_STEPS steps: window counts, what they should make, productivity set, stock), INPUT (a depot
-- starts or stops getting an input), FEED (the trigger stock is set, and whether the game took it), SITE (markets), TICKET (deliveries), NEEDS, OWNER, REGISTERED, PROBLEM.
local MOD_ID <const> = "danielschaffer_depot_test"
local CARGO_NAME <const> = MOD_ID .. "::/depot_test/supply.cargo"
local TRIGGER_NAME <const> = MOD_ID .. "::/depot_test/trigger.cargo"
local PREFIX <const> = "DEPOTTEST"
local rule = ug_require "danielschaffer_depot_test::/depot_test/depot_rule.tl" as DepotRule
local RADIUS <const> = 300           -- metres: a depot's catchment, measured between construction positions
local INDUSTRY_TYPE <const> = 2      -- PERSON_CAPACITY.type of a town industry building (0 homes, 1 shops)
local FREE_TICKET_LINES <const> = 300  -- town-building ticket lines of other cargo before only every 100th is logged (never within RADIUS of a depot)
local DEPOT_DAYS <const> = 1         -- how often the known depot positions are refreshed, so a new depot counts at once
local LOG_STEPS <const> = 5          -- the OUTPUT, SITE and NEEDS lines are written every LOG_STEPS steps

-- The state is shared by all copies of the script module (docs/api/game-script-lifecycle.md), so it also says which copy
-- is due: whoever finds the time reached sets the next time first, and the others skip.
local record DepotTestState
  record Feed
    had : integer
    want : integer
  end
  nextStepMs : number
  steps : integer                       -- steps run, for LOG_STEPS
  needs : {string : string}
  lastEvent : string
  ticketLines : integer
  depotPositions : {DepotRule.Site}
  depots : {string : DepotRule.Depot}   -- delivery counts per depot entity
  marketPositions : {DepotRule.Site}
  markets : {string : DepotRule.Depot}  -- product delivered per market entity, counted like a depot's inputs
  districts : {DepotRule.District}      -- read by Urban Development (district_seeds.tl): every depot and market, once a step
  nextDepotMs : number
  owned : {string : string}
  feeds : {string : DepotTestState.Feed}  -- trigger changes sent, to read their result on the next step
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

-- Index (from 0, as the stock commands and getStockCount take it) of the stock holding this cargo type.
local function stockIndex(stockList : Engine.Component.StockList, cargoId : integer) : integer
  for i, stock in ipairs(stockList.stocks) do
    if stock.cargoType == cargoId then return i - 1 end
  end
  return nil
end

-- Sets the depot's trigger stock to `want` (0 or 1) with the debug command the debug panel uses. No callback: the game refuses
-- callbacks in this script context ("Callbacks are currently disallowed", docs/api/game-script-lifecycle.md), so the result
-- is read from the stock on the next step (FEED ... result). That the command works in a normal game is still only known from files.
local function sendFeed(s : DepotTestState, e : Engine.Entity, index : integer, had : integer, want : integer)
  say(string.format("FEED depot e=%d trigger stock %d: %d -> %d, sending", e, index, had, want))
  api.cmd.sendCommand(api.cmd.debug.makeStockSetCargoAmountCmd(e, index, want, TRIGGER_NAME))
  s.feeds[tostring(e)] = { had = had, want = want }
end

-- Where the markets are and what they hold (the depots are in the OUTPUT lines).
local function readSites(cargoId : integer, now : number)
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local stockList = api.engine.getComponent(e, api.type.ComponentType.STOCK_LIST) as Engine.Component.StockList
    local industry = api.engine.getComponent(e, api.type.ComponentType.INDUSTRY) as Engine.Component.Industry
    local kind = stockList and kindOf(stockList, cargoId)
    if kind ~= "market" then return end
    local pos = position(industry.construction)
    say(string.format("SITE %s e=%d at=(%.0f,%.0f) day=%d stocks[%s]", kind, e, pos[1], pos[2], math.floor(now / dayMs()), stockLine(e, stockList)))
  end, api.type.ComponentType.INDUSTRY)
end

-- The depot positions deliveries are matched against, and the markets. Cheap, so it runs every game day.
local function refreshDepots(s : DepotTestState, cargoId : integer, now : number)
  local positions : {string : {DepotRule.Site}} = { depot = {}, market = {} }
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local stockList = api.engine.getComponent(e, api.type.ComponentType.STOCK_LIST) as Engine.Component.StockList
    local industry = api.engine.getComponent(e, api.type.ComponentType.INDUSTRY) as Engine.Component.Industry
    local kind = stockList and kindOf(stockList, cargoId)
    if kind then
      local p = position(industry.construction)
      table.insert(positions[kind], { entity = e, x = p[1], y = p[2] })
    end
  end, api.type.ComponentType.INDUSTRY)
  s.depotPositions = positions.depot
  s.marketPositions = positions.market
  s.nextDepotMs = now + DEPOT_DAYS * dayMs()
end

local function shortName(cargo : string) : string
  return cargo:match("([^/]+)%.cargo$") or cargo
end

-- Every step, per depot: close the step's counts, log inputs that started or stopped, and set the productivity that
-- makes what the window's deliveries should give with the depot's own rule (batch size and capacity), and set the trigger
-- stock its rule consumes (1 while the window shows a delivery, else 0). Depots in the state that no longer exist are
-- left there.
local function stepDepots(s : DepotTestState, cargoId : integer, triggerId : integer, now : number, logIt : boolean)
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local stockList = api.engine.getComponent(e, api.type.ComponentType.STOCK_LIST) as Engine.Component.StockList
    if not (stockList and kindOf(stockList, cargoId) == "depot") then return end
    local key = tostring(e)
    local d = s.depots[key] or rule.newDepot()
    s.depots[key] = d
    local sum, changes = rule.closeStep(d)
    for _, c in ipairs(changes) do
      say(string.format("INPUT depot e=%d %s %s", e, c.starts and "starts" or "stops", shortName(c.cargo)))
    end
    local made, groups = rule.output(sum)
    local r = stockList.rules[1]
    local batch, capacity = r.output[cargoId] or 1, r.capacity
    local value = rule.productivity(sum, batch, capacity)
    local before = stockList.modifiers.productivity
    local outIndex = stockIndex(stockList, cargoId)
    local trigIndex = stockIndex(stockList, triggerId)
    if not trigIndex then return end   -- a depot built before the trigger stock: rebuild it
    local trigger = api.engine.system.simEntityAtStockSystem.getStockCount(e, trigIndex)
    local wantTrigger = rule.triggerWanted(sum)
    local sent = s.feeds[key]
    if sent then
      say(string.format("FEED depot e=%d result: was %d, wanted %d, now %d%s", e, sent.had, sent.want, trigger,
        trigger == sent.want and " (took)" or " (the rule may have used it, or the command did nothing)"))
      s.feeds[key] = nil
    end
    if trigger ~= wantTrigger then sendFeed(s, e, trigIndex, trigger, wantTrigger) end
    if math.abs(value - before) > 0.001 then
      local modifiers = api.type.StockList.Modifiers.new()
      modifiers.productivity = value
      api.cmd.sendCommand(api.cmd.makeStockListSetModifiersCmd(e, modifiers))
    end
    if not logIt then return end
    local counts : {string} = {}
    for _, cargo in ipairs(rule.INPUTS) do counts[#counts + 1] = string.format("%s=%d", shortName(cargo), sum[cargo] or 0) end
    local produced : {string} = {}
    for _, rd in ipairs(stockList.ruleDatas) do
      local last = rd.applyHistory[#rd.applyHistory]
      produced[#produced + 1] = string.format("applies=%d lastInterval=%s", #rd.applyHistory, last and tostring(last.interval) or "-")
    end
    say(string.format("OUTPUT depot e=%d day=%d last%dd[%s] inputs=%d shouldMake=%.1f/%dd (%.3f/day) productivity %.3f -> %.3f batch=%d capacity=%d expectedInterval=%.0f trigger=%d stock=%d producedPerYear=%d %s",
      e, math.floor(now / dayMs()), rule.WINDOW_DAYS, table.concat(counts, " "), groups, made, rule.WINDOW_DAYS, made / rule.WINDOW_DAYS,
      before, value, batch, capacity, rule.waitDays(value, capacity) * dayMs(), trigger,
      api.engine.system.simEntityAtStockSystem.getStockCount(e, outIndex), api.engine.util.stock.getCargoProducedPerYear(e, cargoId),
      table.concat(produced, ";")))
  end, api.type.ComponentType.INDUSTRY)
end

-- Every step: close the markets' counts and publish the depots and markets with what was delivered. Runs after stepDepots, which
-- closes the depots' counts.
local function publish(s : DepotTestState)
  local list : {DepotRule.District} = {}
  local function add(kind : string, sites : {DepotRule.Site}, counts : {string : DepotRule.Depot})
    for _, site in ipairs(sites) do
      local counted = counts[tostring(site.entity)]
      list[#list + 1] = { entity = site.entity, kind = kind, x = site.x, y = site.y, delivered = counted and rule.delivered(counted) or 0 }
    end
  end
  for _, market in pairs(s.markets) do rule.closeStep(market) end
  add("depot", s.depotPositions, s.depots)
  add("market", s.marketPositions, s.markets)
  s.districts = list
end

-- The level the base town script keeps for a town (same lookup as urban-development's town_growth.script.tl).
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
    s = { nextStepMs = 0, steps = 0, needs = {}, lastEvent = "", ticketLines = 0, depotPositions = {}, nextDepotMs = 0, owned = {}, depots = {}, feeds = {} }
    say("START mod " .. MOD_ID)
  end
  s.feeds = s.feeds or {}
  s.markets = s.markets or {}
  if s.marketPositions == nil then s.marketPositions = {}; s.nextDepotMs = 0 end   -- a save from before markets were counted
  if s.depots == nil then   -- state from the build before the rule: positions in the old shape, no counts
    s.depots = {}
    s.depotPositions = {}
    s.nextDepotMs = 0
    say("START rule on a saved state")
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
  s.nextStepMs = now + rule.STEP_DAYS * dayMs()
  local logIt = (s.steps or 0) % LOG_STEPS == 0
  s.steps = (s.steps or 0) + 1
  state:set(s)   -- claim the step before reading anything, so a second copy skips it
  logRegistration()

  if cargoId < 0 then say("PROBLEM cargo type not found: " .. CARGO_NAME) return end
  if logIt then
    readNeeds(s)
    readSites(cargoId, now)
  end
  stepDepots(s, cargoId, api.res.cargoTypeRep.find(TRIGGER_NAME), now, logIt)
  publish(s)
  state:set(s)
end

local function subscribe(state : GameScriptState<DepotTestState>)
  if subscribed then return end
  subscribed = true
  state:subscribeToEvent("OnCalcTicketPrice")
end

-- One line per delivered item. Town building: building, type, cargo, the depot within RADIUS it counts for (nearest).
-- Every input delivered to a town industry building in a catchment is counted, whether or not its line is logged.
-- Industry (the market): its price, which is what the player is paid.
local function logTicket(s : DepotTestState, p : CalcTicketPriceCargoEvent, cargoId : integer)
  if p.stockListEntity < 0 then return end
  local simCargo = api.engine.getComponent(p.simEntity, api.type.ComponentType.SIM_CARGO) as Engine.Component.SimCargo
  local isTest = simCargo.cargoType == cargoId
  local building = api.engine.getComponent(p.stockListEntity, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
  if building then
    s.ticketLines = s.ticketLines + 1
    local pos = position(building.construction)
    local depot, dist = rule.nearest(s.depotPositions, pos[1], pos[2], RADIUS)
    local capacity = api.engine.getComponent(building.personCapacity, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
    local cargo = cargoName(simCargo.cargoType)
    local counted = false
    if depot and capacity and capacity.type as integer == INDUSTRY_TYPE then
      local key = tostring(depot)
      local d = s.depots[key] or rule.newDepot()
      s.depots[key] = d
      counted = rule.count(d, cargo)
    end
    if not isTest and not depot and s.ticketLines > FREE_TICKET_LINES and s.ticketLines % 100 ~= 0 then return end
    say(string.format("TICKET townBuilding stock=%d building=%d town=%s type=%s cargo=%s price=%s depot=%s distanceToDepot=%s counted=%s",
      p.stockListEntity, building.construction, nameOf(building.town), capacity and tostring(capacity.type) or "?", cargo,
      tostring(p.basePrice), depot and tostring(depot) or "-", dist and string.format("%.0f", dist) or "-", tostring(counted)))
    return
  end
  local industry = api.engine.getComponent(p.stockListEntity, api.type.ComponentType.INDUSTRY) as Engine.Component.Industry
  if industry and isTest then
    local key = tostring(p.stockListEntity)
    s.markets[key] = s.markets[key] or rule.newDepot()
    rule.add(s.markets[key], cargoName(simCargo.cargoType))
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
      if s == nil or s.depots == nil or s.markets == nil then return "" end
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
