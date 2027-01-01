-- Specs that run the real depots script in the fake game: what it counts, what it sets and what it publishes.
local fake = require("fake_game")
local eq, ok = T.eq, T.ok
local SCRIPT = "urban_development/depots.script.tl"
local GOODS, OTHER, TRIGGER = 7, 8, 9
local DEPOT, MARKET = 70, 80
local WORKS, FAR_WORKS, HOME = 301, 302, 303

local function addDepot(g)
  g:addIndustry(DEPOT, { x = 0, y = 0, stocks = { { cargoType = TRIGGER, type = 0 }, { cargoType = GOODS, type = 1 } },
    rules = { { output = { [GOODS] = 1 }, capacity = 800 } } })
end

-- A game with a depot, a market, two industry buildings and a home. `run` gets the world and the script, in a new game.
local function case(name, run)
  fake.case("depots wiring: " .. name, function(g)
    g.cargoIds["trexarming_urban_development::/urban_development/district_goods.cargo"] = GOODS
    g.cargoIds["trexarming_urban_development::/urban_development/district_deliveries.cargo"] = TRIGGER
    addDepot(g)
    g:addIndustry(MARKET, { x = 50, y = 0, stocks = { { cargoType = GOODS, type = 0 } } })
    g:addBuilding(WORKS, { town = 1, x = 300, y = 0, type = 2 })
    g:addBuilding(FAR_WORKS, { town = 1, x = -301, y = 0, type = 2 })
    g:addBuilding(HOME, { town = 1, x = 10, y = 0, type = 0 })
    run(g, g:start(SCRIPT))
  end)
end

local function district(s, entity)
  for _, d in ipairs(s.state.value.districts) do if d.entity == entity then return d end end
  return nil
end

local function deliver(s, to, cargoType, n) for _ = 1, n do s:deliver(to, cargoType) end end

case("depot and market are published where they stand and given to the player once", function(g, s)
  s:step(1000); s:step(1000)
  eq(district(s, DEPOT).kind, "depot")
  eq(district(s, MARKET).kind, "market")
  eq(district(s, MARKET).x, 50)
  local owner = g:sentOf("owner")
  eq(#owner, 2)
  eq(owner[1].player, 5)
end)

case("any cargo to an industry building within 300 m counts, and district goods to a market", function(_, s)
  s:step(1000)
  deliver(s, WORKS, OTHER, 4)
  deliver(s, FAR_WORKS, OTHER, 1)
  deliver(s, HOME, OTHER, 1)
  deliver(s, MARKET, GOODS, 2)
  deliver(s, MARKET, OTHER, 1)
  deliver(s, -1, OTHER, 1)
  s:step(1000)
  eq(district(s, DEPOT).delivered, 4)
  eq(district(s, MARKET).delivered, 2)
end)

case("the depot makes nothing without deliveries, and its trigger and productivity follow them", function(g, s)
  s:step(1000)
  eq(#g:sentOf("stockAmount"), 0)
  ok(g:sentOf("modifiers")[1].value < 1)
  deliver(s, WORKS, OTHER, 40)
  s:step(1000)
  local trigger, modifiers = g:sentOf("stockAmount"), g:sentOf("modifiers")
  eq(#trigger, 1)
  eq(trigger[1].e, DEPOT)
  eq(trigger[1].index, 0)
  eq(trigger[1].n, 1)
  ok(modifiers[#modifiers].value > modifiers[1].value)
end)

-- The three standard cases (AGENTS.md, Tests).
case("a new game without a depot or market runs without errors, and one placed later is found", function(g, s)
  g:removeIndustry(DEPOT); g:removeIndustry(MARKET)
  s:step(1000)
  eq(district(s, DEPOT), nil)
  addDepot(g)
  s:step(1000)
  eq(district(s, DEPOT).kind, "depot")
  eq(#g:sentOf("owner"), 1)
end)

case("a delivery before the first update is ignored, and the update after it starts the state", function(g, s)
  deliver(s, HOME, OTHER, 1)
  deliver(s, WORKS, OTHER, 1)
  s:step(1000)
  eq(district(s, DEPOT).delivered, 0)
  eq(#g:sentOf("owner"), 2)
end)

case("a depot, a market and a building removed between steps are dropped", function(g, s)
  s:step(1000)
  deliver(s, WORKS, OTHER, 1)
  g:removeIndustry(DEPOT); g:removeIndustry(MARKET); g:removeBuilding(HOME)
  deliver(s, WORKS, OTHER, 1)   -- the removed depot is still in the saved list
  s:step(1000)
  eq(#s.state.value.districts, 0)
  eq(next(s.state.value.tallies), nil)
end)
