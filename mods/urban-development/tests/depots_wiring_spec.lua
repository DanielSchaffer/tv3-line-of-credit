-- Specs that run the real depots script against a fake game API: what it counts, what it sets and what it publishes.
local test, eq, ok = T.test, T.eq, T.ok
local SCRIPT = "urban_development/depots.script.tl"
local GOODS, OTHER, TRIGGER = 7, 8, 9
local DEPOT, MARKET = 70, 80                                -- industry entities; their constructions are +1000
local WORKS, FAR_WORKS, HOME = 301, 302, 303                -- town buildings; their constructions are +2000

local function setup()
  local w = { now = 0, sent = {} }
  local sites = { [DEPOT] = { x = 0, y = 0 }, [MARKET] = { x = 50, y = 0 } }
  local buildings = { [WORKS] = { x = 300, y = 0, type = 2 }, [FAR_WORKS] = { x = -301, y = 0, type = 2 }, [HOME] = { x = 10, y = 0, type = 0 } }
  local stockLists = {
    [DEPOT] = { stocks = { { cargoType = TRIGGER, type = 0 }, { cargoType = GOODS, type = 1 } },
      rules = { { output = { [GOODS] = 1 }, capacity = 800 } }, modifiers = { productivity = 1 } },
    [MARKET] = { stocks = { { cargoType = GOODS, type = 0 } } },
  }
  local cargo = {}   -- per sim entity
  local C = setmetatable({}, { __index = function(_, k) return k end })
  local get = {
    GAME_TIME = function() return { gameTime = w.now } end,
    STOCK_LIST = function(e) return stockLists[e] end,
    INDUSTRY = function(e) return sites[e] and { construction = e + 1000 } end,
    TOWN_BUILDING = function(e) return buildings[e] and { personCapacity = e + 4000, construction = e + 2000 } end,
    PERSON_CAPACITY = function(e) return { type = buildings[e - 4000].type } end,
    CONSTRUCTION = function(e)
      local p = sites[e - 1000] or buildings[e - 2000]
      return { transf = { [13] = p.x, [14] = p.y } }
    end,
    SIM_CARGO = function(e) return { cargoType = cargo[e] } end,
  }
  _G.api = {
    type = { ComponentType = C, enum = { StockListType = { OutputStock = 1 } }, StockList = { Modifiers = { new = function() return {} end } } },
    util = { getDefaultDayDuration = function() return 1000 end },
    res = { cargoTypeRep = { find = function(name) return name:find("district_goods") and GOODS or TRIGGER end } },
    engine = {
      util = { getWorld = function() return 0 end, getPlayer = function() return 5 end },
      getComponent = function(e, kind) return get[kind](e) end,
      forEachEntityWithComponent = function(fn) for _, e in ipairs({ DEPOT, MARKET }) do if sites[e] then fn(e) end end end,
      system = { simEntityAtStockSystem = { getStockCount = function() return w.trigger or 0 end } },
    },
    cmd = {
      makeEntitySetPlayerCmd = function(e, player) return { kind = "own", e = e, player = player } end,
      makeStockListSetModifiersCmd = function(e, m) return { kind = "modifiers", e = e, value = m.productivity } end,
      debug = { makeStockSetCargoAmountCmd = function(e, index, n) return { kind = "trigger", e = e, index = index, n = n } end },
      sendCommand = function(cmd)
        w.sent[#w.sent + 1] = cmd
        if cmd.kind == "trigger" then w.trigger = cmd.n end
      end,
    },
  }
  LOADER.loaded[SCRIPT] = nil
  local script = ug_require("trexarming_urban_development::/" .. SCRIPT)
  local saved = {}   -- what the game gives a script that has saved nothing yet
  local problems = {}
  local realPrint = print
  _G.print = function(text) if tostring(text):find("PROBLEM") then problems[#problems + 1] = text else realPrint(text) end end
  local state = { get = function() return saved end, set = function(_, s) saved = s end, subscribeToEvent = function() end }
  function w.step() w.now = w.now + 1000; script.update({}, state, 1) end
  local nextSim = 500
  function w.deliver(to, cargoType, n)
    for _ = 1, n or 1 do
      nextSim = nextSim + 1
      cargo[nextSim] = cargoType
      script.handleEvent({}, state, "", "TransportVehicleSystem", "OnCalcTicketPrice", { { simEntity = nextSim, stockListEntity = to } })
    end
  end
  function w.district(entity)
    for _, d in ipairs(saved.districts) do if d.entity == entity then return d end end
    return nil
  end
  function w.sentOf(kind)
    local out = {}
    for _, c in ipairs(w.sent) do if c.kind == kind then out[#out + 1] = c end end
    return out
  end
  function w.bulldoze(e) sites[e] = nil end
  function w.place(e, x, y) sites[e] = { x = x, y = y } end
  function w.restore()
    _G.api, _G.print = nil, realPrint
    eq(problems[1], nil)   -- the script catches its errors and logs them
  end
  return w
end

test("depots wiring: depot and market are published where they stand and given to the player once", function()
  local w = setup()
  w.step(); w.step()
  eq(w.district(DEPOT).kind, "depot")
  eq(w.district(MARKET).kind, "market")
  eq(w.district(MARKET).x, 50)
  local own = w.sentOf("own")
  eq(#own, 2)
  eq(own[1].player, 5)
  w.restore()
end)

test("depots wiring: any cargo to an industry building within 300 m counts, and district goods to a market", function()
  local w = setup()
  w.step()
  w.deliver(WORKS, OTHER, 4)
  w.deliver(FAR_WORKS, OTHER)
  w.deliver(HOME, OTHER)
  w.deliver(MARKET, GOODS, 2)
  w.deliver(MARKET, OTHER)
  w.deliver(-1, OTHER)
  w.step()
  eq(w.district(DEPOT).delivered, 4)
  eq(w.district(MARKET).delivered, 2)
  w.bulldoze(MARKET)
  w.step()
  eq(w.district(MARKET), nil)
  w.restore()
end)

test("depots wiring: the depot makes nothing without deliveries, and its trigger and productivity follow them", function()
  local w = setup()
  w.step()
  eq(#w.sentOf("trigger"), 0)
  ok(w.sentOf("modifiers")[1].value < 1)
  w.deliver(WORKS, OTHER, 40)
  w.step()
  local trigger, modifiers = w.sentOf("trigger"), w.sentOf("modifiers")
  eq(#trigger, 1)
  eq(trigger[1].e, DEPOT)
  eq(trigger[1].index, 0)
  eq(trigger[1].n, 1)
  ok(modifiers[#modifiers].value > modifiers[1].value)
  w.restore()
end)

test("depots wiring: a delivery before the first update is ignored, and the update after it starts the state", function()
  local w = setup()
  w.deliver(HOME, OTHER)
  w.deliver(WORKS, OTHER)
  w.step()
  eq(w.district(DEPOT).delivered, 0)
  eq(#w.sentOf("own"), 2)
  w.restore()
end)

test("depots wiring: a new game without a depot or market runs without errors, and one placed later is found", function()
  local w = setup()
  w.bulldoze(DEPOT); w.bulldoze(MARKET)
  w.step()
  eq(w.district(DEPOT), nil)
  w.place(DEPOT, 0, 0)
  w.step()
  eq(w.district(DEPOT).kind, "depot")
  eq(#w.sentOf("own"), 1)
  w.restore()
end)
