-- Specs that run the real growth script with a depot in reach, in the fake game, which carries out the swap.
-- The rules: one seed per depot, only when the town is short of industry, and the mod's own targets put back after it.
local fake = require("fake_game")
local eq, ok = T.eq, T.ok
local KEY = (ug_require "/urban_development/growth_option.tl").KEY
local SCRIPT = "urban_development/town_growth.script.tl"
local TOWN, DEPOT = 1, 70
local HOUSE, FACTORY = "x::/buildings/home_1.con", "x::/buildings/ind_1.con"

local function desc(file, landUse)
  return { fileName = file, townBuildingParams = { level = 1, landUseType = landUse, parcelSize = { x = 1, y = 2 } },
    availability = { yearFrom = 0, yearTo = 0 } }
end

-- Fills the world `g` and starts the script. Buildings 301 and 302 are homes in the catchment; 303 is industry far outside
-- it. Each has a road segment beside it.
local function setup(g, opts)
  g.constructions = { desc(HOUSE, 0), desc(FACTORY, 2) }
  g.modParams.trexarming_urban_development = { [KEY] = 1, town_density_needs = opts.densityOption }
  g.refuseProposals = opts.refuse
  g:addTown(TOWN, { name = "Bootle", active = false, cargoNeeds = { { { 1, 0 } }, { { 2, 0 } }, { { 3, 0 }, { 4, 0 } } } })
  local buildings = {
    [301] = { x = 100, type = 0, level = 1, file = HOUSE },
    [302] = { x = 50, type = 0, level = 2, file = HOUSE },
    [303] = { x = opts.industryInside and -200 or -900, type = 2, level = 1, file = FACTORY },
  }
  for e, b in pairs(opts.change or {}) do for k, v in pairs(b) do buildings[e][k] = v end end
  for i = 1, opts.extraHomes or 0 do   -- far away, only to make the town bigger
    buildings[500 + i] = { x = 9000, type = 0, level = 1, file = HOUSE }
  end
  for e, b in pairs(buildings) do
    b.town, b.y = TOWN, 0
    g:addBuilding(e, b)
    if e <= 303 then g:addEdge(e + 100, b.x, 10) end
  end
  g:addSavedScript("trexarming_urban_development::/urban_development/depots.gs", function() return { districts = opts.districts } end)
  local s = g:start(SCRIPT, { version = 1, usageMs = 1e9, stops = opts.stops or {}, towns = { [TOWN] = {
    landUse = opts.landUse, initial = opts.landUse, takenAtMs = 0, confirmedOff = true, xpPending = 0, xpCarry = 0, xpMisses = 0,
    seedCursor = 0, pendingCalls = 0, buildingsAtCall = 0, calls = 0, added = 0, empty = 0, streak = 0, noRoad = 0,
    lastMs = 0, lastLogMs = 1e9, steered = 0, unsteered = 0,
  } } })
  local w = { sent = g.sent, log = g.log }
  function w.step(ms) s:step(ms or 10000) end
  function w.state() return s.state.value end
  function w.count(kind) return #g:sentOf(kind) end
  function w.logged(text) return g:logged(text) end
  return w
end

local function near(delivered) return { { entity = DEPOT, kind = "depot", x = 0, y = 0, delivered = delivered or 0 } } end
local SHORT_OF_INDUSTRY, FULL = { 5, 5, 10 }, { 5, 5, 5 }

fake.case("district wiring: a depot turns one level 1 home into industry, once, and the targets are put back", function(g)
  local w = setup(g, { districts = near(), landUse = SHORT_OF_INDUSTRY })
  w.step()
  eq(w.count("proposal"), 1)
  eq(w.count("develop"), 0, "nothing is built at the visit that seeds")
  local swapAt
  for i, c in ipairs(w.sent) do if c.kind == "proposal" then swapAt = i; eq(c.p.con, 2301, "the level 1 home, not the nearer level 2") end end
  eq(w.sent[swapAt].p.file, FACTORY)
  eq(w.sent[swapAt + 1].kind, "initial", "the targets go back right after the swap")
  eq(w.sent[swapAt + 1].v[3], 10)

  w.step(1)
  eq(w.count("needs"), 1, "read back on the next update, without waiting for the next step")
  for i, c in ipairs(w.sent) do
    if c.kind == "needs" then
      eq(c.update, true); eq(#c.needs[3], 2); eq(c.needs[3][1], 3)
      eq(w.sent[i + 1].kind, "initial", "and again after the cargo needs")
    end
  end
  ok(w.logged("balance 1000 -> 900 (change -100)"), "the cost is logged")

  for _ = 1, 30 do w.step() end
  eq(w.count("proposal"), 1, "one seed per depot")
  eq(w.count("needs"), 1)
  ok(w.logged("NEEDS depot 70"))
  ok(w.logged("LATER depot 70 seed:"))
  eq(w.state().districts.seeds["70"].phase, "placed")
  for _, c in ipairs(w.sent) do if c.kind == "initial" then eq(c.v[3], 10, "the target never moved") end end
end)

-- A standard case (AGENTS.md, Tests); the other two for this script are in growth_wiring_spec.lua.
fake.case("district wiring: a seeded building removed between steps does not stop the growth control", function(g)
  local w = setup(g, { districts = near(), landUse = SHORT_OF_INDUSTRY })
  w.step(); w.step(1)
  eq(w.count("needs"), 1, "the seed is there")
  g:removeBuilding(301); g:remove(401)
  for _ = 1, 30 do w.step() end
  ok(w.count("develop") > 0, "the town goes on building")
end)

fake.case("district wiring: a building removed right after its swap was sent does not stop the growth control", function(g)
  local w = setup(g, { districts = near(), landUse = SHORT_OF_INDUSTRY })
  w.step()
  eq(w.count("proposal"), 1)
  g:removeBuilding(301)
  for _ = 1, 30 do w.step() end
  ok(w.logged("FAILED"))
  ok(w.count("develop") > 0, "the town goes on building")
end)

fake.case("district wiring: no seed while the town wants no industry, and one once it does", function(g)
  local w = setup(g, { districts = near(), landUse = FULL })
  for _ = 1, 5 do w.step() end
  eq(w.count("proposal"), 0)
  ok(w.logged("NOT SEEDED depot 70 in Bootle: waiting"))
  local n = 0
  for _, m in ipairs(w.log) do if m:find("NOT SEEDED", 1, true) then n = n + 1 end end
  eq(n, 1, "logged once, not at every visit")
  w.state().towns[TOWN].landUse = SHORT_OF_INDUSTRY
  w.state().towns[TOWN].initial = SHORT_OF_INDUSTRY
  w.step()
  eq(w.count("proposal"), 1, "seeded once the town wants some")
end)

fake.case("district wiring: no seed when some industry stands in the catchment", function(g)
  local w = setup(g, { districts = near(), landUse = SHORT_OF_INDUSTRY, industryInside = true })
  for _ = 1, 5 do w.step() end
  eq(w.count("proposal"), 0)
  ok(w.logged("already has a building of its type"))
  ok(w.logged("CHOICE Bootle industry at (-200,10): IN the catchment of depot 70 (0 delivered, odds x2.0)"))
end)

fake.case("district wiring: a refused swap is logged with the reason and not tried again", function(g)
  local w = setup(g, { districts = near(), landUse = SHORT_OF_INDUSTRY, refuse = true })
  for _ = 1, 10 do w.step() end
  eq(w.count("proposal"), 1)
  ok(w.logged("FAILED"):find("Collision", 1, true))
  ok(w.count("develop") > 0, "the town goes on building")
end)

fake.case("district wiring: without depots or markets nothing is swapped or logged", function(g)
  local w = setup(g, { districts = nil, landUse = SHORT_OF_INDUSTRY })
  for _ = 1, 10 do w.step() end
  eq(w.count("proposal"), 0)
  eq(w.logged("TDIST"), nil)
  ok(w.count("develop") > 0)
end)

-- The density rule (density.tl) through the real script. The segments beside 301 (x=100) and 302 (x=50) each have one building
-- in reach; 100 far homes put the town over the size where the rule starts.
local SHORT_OF_HOMES, SHORT_OF_SHOPS = { 10, 5, 5 }, { 5, 10, 5 }
local STOP = { [50] = { x = 100, y = 10, working = true, room = 1, share = 0, classifiedMs = 0, sampledMs = 0 } }

-- Runs some visits and returns the fake world and, per segment x, the upgrade argument its requests had ("mixed" if it changed).
local function upgradesAt(g, opts)
  opts.extraHomes = opts.extraHomes or 100
  local w = setup(g, opts)
  for _ = 1, 10 do w.step() end
  local by = {}
  for _, c in ipairs(w.sent) do
    if c.kind == "develop" then
      eq(c.streets, false)
      if by[c.x] == nil or by[c.x] == c.upgrades then by[c.x] = c.upgrades else by[c.x] = "mixed" end
    end
  end
  return w, by
end

fake.case("density wiring: without a stop homes are held back, still get requests, and the town is not seen as stalled", function(g)
  local w, by = upgradesAt(g, { landUse = SHORT_OF_HOMES })
  eq(by[100], false); eq(by[50], false)
  ok(w.logged("TDENSITY REQUEST Bootle homes at (100,10): in reach homes L1=1 L2=0 L3=0 L4=0; HELD BACK, missing stop"))
  ok(w.logged("TDENSITY REQUEST Bootle homes at (50,10): in reach homes L1=0 L2=1 L3=0 L4=0; HELD BACK, missing stop+shops"))
  ok(w.logged("TDENSITY TOWN Bootle: buildings L1=102 L2=1 L3=0 L4=0; 3 of 3 sites held back, missing stop=2 shops=1 market=0 freight=1 depot=0"))
  local entry = w.state().towns[TOWN]
  ok(entry.held > 0); eq(entry.held, entry.calls)
  eq(entry.empty, 0); eq(entry.streak, 0)
end)

fake.case("density wiring: a stop with room frees level 2; level 3 also needs shops", function(g)
  local w, by = upgradesAt(g, { landUse = SHORT_OF_HOMES, stops = STOP })
  eq(by[100], true); eq(by[50], false)
  ok(w.logged("at (100,10): in reach homes L1=1 L2=0 L3=0 L4=0; upgrades ALLOWED"))
  ok(w.logged("HELD BACK, missing shops"))
end)

-- Where each held-back place of the town is and what it lacks, from the saved state (held_places.tl).
local function heldAt(w)
  local by = {}
  for _, p in ipairs((ug_require "/urban_development/held_places.tl").decode(w.state().towns[TOWN].heldPlaces)) do by[p.x] = table.concat(p.missing, "+") end
  return by
end

fake.case("density wiring: held-back places are saved for the window, sampled ones too", function(g)
  -- One visit: a later sample may pick other sites, and replaces the list.
  local w = setup(g, { landUse = SHORT_OF_HOMES, extraHomes = 100, industryInside = true })
  w.step()
  local by = heldAt(w)
  eq(by[100], "stop"); eq(by[50], "stop+shops")
  eq(by[-200], "freight", "never requested, only sampled for the TOWN line")
end)

fake.case("density wiring: a freed place leaves the list of held-back places", function(g)
  local by = heldAt((upgradesAt(g, { landUse = SHORT_OF_HOMES, stops = STOP })))
  eq(by[100], nil); eq(by[50], "shops")
end)

fake.case("density wiring: an exempt town has no held-back places", function(g)
  eq(next(heldAt((upgradesAt(g, { landUse = SHORT_OF_HOMES, extraHomes = 0 })))), nil)
end)

fake.case("density wiring: a small town is exempt", function(g)
  local w, by = upgradesAt(g, { landUse = SHORT_OF_HOMES, extraHomes = 0 })
  eq(by[100], true); eq(by[50], true)
  eq(w.logged("TDENSITY REQUEST"), nil)
  ok(w.logged("TDENSITY TOWN Bootle: exempt, 3 buildings"))
end)

fake.case("density wiring: the setting turns the rule off", function(g)
  local w, by = upgradesAt(g, { landUse = SHORT_OF_HOMES, densityOption = 0 })
  eq(by[100], true); eq(by[50], true)
  eq(w.logged("TDENSITY REQUEST"), nil); eq(w.logged("TDENSITY TOWN"), nil)
  ok(w.logged("the rule is off"))
end)

local SHOP = { [301] = { type = 1, level = 2 } }
local function market(delivered) return { { entity = DEPOT, kind = "market", x = 0, y = 0, delivered = delivered } } end

fake.case("density wiring: shops need a market for level 3", function(g)
  local w, by = upgradesAt(g, { landUse = SHORT_OF_SHOPS, stops = STOP, change = SHOP })
  eq(by[100], false)
  ok(w.logged("HELD BACK, missing market"))
end)

fake.case("density wiring: a market with nothing delivered does not count", function(g)
  local _, by = upgradesAt(g, { landUse = SHORT_OF_SHOPS, stops = STOP, change = SHOP, districts = market(0) })
  eq(by[100], false)
end)

fake.case("density wiring: a supplied market lets shops grow to level 3", function(g)
  local _, by = upgradesAt(g, { landUse = SHORT_OF_SHOPS, stops = STOP, change = SHOP, districts = market(3) })
  eq(by[100], true)
end)
