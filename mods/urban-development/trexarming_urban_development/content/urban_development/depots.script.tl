-- ENGINE: the depots and markets. Counts the cargo delivered to the town industry buildings within DISTRICT_RADIUS of a
-- depot and the district goods delivered to a market, sets each depot's output from that (the rule is in depot_rule.tl),
-- makes the player own both buildings, and publishes them in `districts` for the town growth control (district_seeds.tl).
-- Runs whether or not town growth control is on.
local config = ug_require "trexarming_urban_development::/urban_development/growth_config.tl" as TownControlConfig
local rule = ug_require "trexarming_urban_development::/urban_development/depot_rule.tl" as DepotRule

local GOODS_NAME <const> = "trexarming_urban_development::/urban_development/district_goods.cargo"
local TRIGGER_NAME <const> = "trexarming_urban_development::/urban_development/district_deliveries.cargo"
local INDUSTRY_BUILDING <const> = 2   -- PERSON_CAPACITY.type of a town industry building (0 homes, 1 shops)

-- The state is shared by all copies of the script module (docs/api/game-script-lifecycle.md), so it also says which copy
-- is due: whoever finds the time reached sets the next time first, and the others skip.
local record DepotsState
  nextStepMs : number
  lastEvent : string
  districts : {TownDistrict}
  tallies : {string : DepotRule.Tally}   -- per depot or market entity
  owned : {string : boolean}             -- buildings already given to the player
end

local subscribed = false

local function newState() : DepotsState
  return { nextStepMs = 0, lastEvent = "", districts = {}, tallies = {}, owned = {} }
end

-- The game gives a script that has saved nothing yet an empty table, not nil (docs/api/game-script-lifecycle.md).
local function isEmpty(s : DepotsState) : boolean
  return s.nextStepMs == nil
end

local function gameTimeMs() : number
  return (api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME) as Engine.Component.GameTime).gameTime
end

local function position(construction : Engine.Entity) : number, number
  local c = api.engine.getComponent(construction, api.type.ComponentType.CONSTRUCTION) as Engine.Component.Construction
  return c.transf[13], c.transf[14]
end

-- Index (from 0, as the stock commands and getStockCount take it) of the stock holding this cargo type.
local function stockIndex(stockList : Engine.Component.StockList, cargoId : integer) : integer
  for i, stock in ipairs(stockList.stocks) do
    if stock.cargoType == cargoId then return i - 1 end
  end
  return nil
end

-- Each of our industries with its kind: the depot has an output stock of district goods, the market an input stock.
local function forEachSite(goods : integer, f : function(Engine.Entity, string, Engine.Component.StockList))
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local stockList = api.engine.getComponent(e, api.type.ComponentType.STOCK_LIST) as Engine.Component.StockList
    local index = stockList and stockIndex(stockList, goods)
    if index == nil then return end
    local output = stockList.stocks[index + 1].type == api.type["enum"].StockListType.OutputStock
    f(e, output and "depot" or "market", stockList)
  end, api.type.ComponentType.INDUSTRY)
end

-- Industry Control removes industries whose INDUSTRY entity has no owner, so the player owns ours. Runs on every update,
-- so that a new building is claimed at once.
local function claimOwnership(s : DepotsState, goods : integer)
  forEachSite(goods, function(e : Engine.Entity)
    local key = tostring(e)
    if s.owned[key] then return end
    s.owned[key] = true
    api.cmd.sendCommand(api.cmd.makeEntitySetPlayerCmd(e, api.engine.util.getPlayer()))
  end)
end

-- Sets the depot's productivity and trigger stock for what was delivered in the window.
local function setOutput(e : Engine.Entity, stockList : Engine.Component.StockList, goods : integer, delivered : integer)
  local r = stockList.rules[1]
  local value = rule.productivity(delivered, r.output[goods] or 1, r.capacity)
  if math.abs(value - stockList.modifiers.productivity) > 0.001 then
    local modifiers = api.type.StockList.Modifiers.new()
    modifiers.productivity = value
    api.cmd.sendCommand(api.cmd.makeStockListSetModifiersCmd(e, modifiers))
  end
  local trigger = stockIndex(stockList, api.res.cargoTypeRep.find(TRIGGER_NAME))
  local want = rule.triggerWanted(delivered)
  if api.engine.system.simEntityAtStockSystem.getStockCount(e, trigger) ~= want then
    -- No callback: the game refuses callbacks in this script context.
    api.cmd.sendCommand(api.cmd.debug.makeStockSetCargoAmountCmd(e, trigger, want, TRIGGER_NAME))
  end
end

-- Closes the step of every depot and market, and publishes them. Counts of bulldozed ones are dropped.
local function step(s : DepotsState, goods : integer)
  local districts : {TownDistrict} = {}
  local tallies : {string : DepotRule.Tally} = {}
  forEachSite(goods, function(e : Engine.Entity, kind : string, stockList : Engine.Component.StockList)
    local key = tostring(e)
    local tally = s.tallies[key] or rule.newTally()
    tallies[key] = tally
    local delivered = rule.closeStep(tally)
    if kind == "depot" then setOutput(e, stockList, goods, delivered) end
    local industry = api.engine.getComponent(e, api.type.ComponentType.INDUSTRY) as Engine.Component.Industry
    local x, y = position(industry.construction)
    districts[#districts + 1] = { entity = e as integer, kind = kind, x = x, y = y, delivered = delivered }
  end)
  s.districts, s.tallies = districts, tallies
end

local function tallyOf(s : DepotsState, entity : integer) : DepotRule.Tally
  local key = tostring(entity)
  s.tallies[key] = s.tallies[key] or rule.newTally()
  return s.tallies[key]
end

-- One delivered item: to a town industry building it counts for the nearest depot in reach, and district goods taken by
-- a market count for that market.
local function count(s : DepotsState, p : CalcTicketPriceCargoEvent, goods : integer)
  if p.stockListEntity < 0 then return end
  local building = api.engine.getComponent(p.stockListEntity, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
  if building then
    local capacity = api.engine.getComponent(building.personCapacity, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
    if not capacity or capacity.type as integer ~= INDUSTRY_BUILDING then return end
    local x, y = position(building.construction)
    local depot = rule.nearest(s.districts, "depot", x, y, config.DISTRICT_RADIUS)
    if depot then rule.add(tallyOf(s, depot)) end
    return
  end
  if not api.engine.getComponent(p.stockListEntity, api.type.ComponentType.INDUSTRY) then return end
  local simCargo = api.engine.getComponent(p.simEntity, api.type.ComponentType.SIM_CARGO) as Engine.Component.SimCargo
  if simCargo.cargoType == goods then rule.add(tallyOf(s, p.stockListEntity as integer)) end
end

local function runUpdate(state : GameScriptState<DepotsState>)
  local s = state:get()
  if isEmpty(s) then s = newState() end
  local goods = api.res.cargoTypeRep.find(GOODS_NAME)
  claimOwnership(s, goods)
  local now = gameTimeMs()
  if now >= s.nextStepMs then
    s.nextStepMs = now + rule.STEP_DAYS * api.util.getDefaultDayDuration()
    state:set(s)   -- claim the step before reading anything, so a second copy skips it
    step(s, goods)
  end
  state:set(s)
end

local ret : GameScript<DepotsState> = {
  update = function(_userParams : table, state : GameScriptState<DepotsState>, dt : number) : any
    if not subscribed then
      subscribed = true
      state:subscribeToEvent("OnCalcTicketPrice")
    end
    if dt == 0.0 then return end
    local ok, err = pcall(function() : string
      runUpdate(state)
      return ""
    end)
    if not ok then print("TDIST PROBLEM " .. tostring(err)) end
  end,

  handleEvent = function(_userParams : table, state : GameScriptState<DepotsState>, _src : string, id : string, name : string, param : any) : any
    if not (id == "TransportVehicleSystem" and name == "OnCalcTicketPrice") then return nil end
    local ok, err = pcall(function() : string
      local s = state:get()
      if isEmpty(s) then return "" end   -- no update yet, so no depot or market is known
      local events = param as {CalcTicketPriceCargoEvent}
      -- The same event can reach more than one copy; only the first to see it counts it.
      local key = tostring(gameTimeMs()) .. ":" .. tostring(events[1].simEntity)
      if s.lastEvent == key then return "" end
      s.lastEvent = key
      local goods = api.res.cargoTypeRep.find(GOODS_NAME)
      for _, p in ipairs(events) do count(s, p, goods) end
      state:set(s)
      return ""
    end)
    if not ok then print("TDIST PROBLEM " .. tostring(err)) end
    return nil
  end,
}

return ret
