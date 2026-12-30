-- TYPE-SHIFT TEST (throwaway): the console requests of type_shift_test.tl, through the real growth script and the fake game of
-- district_wiring_spec.lua. Remove together with type_shift_test.tl.
local test, eq, ok = T.test, T.eq, T.ok
local MODULE, SCRIPT = "urban_development/type_shift_test.tl", "urban_development/town_growth.script.tl"
local FULL = { 5, 5, 5 }
local DAY = 1000

local function setup(opts)
  opts.landUse = FULL
  LOADER.loaded[MODULE] = nil
  local w = DISTRICT_SETUP(opts)
  api.engine.system.simPersonSystem = { getSimPersonsForDestination = function() return { 1, 2, 3 } end }
  api.engine.util.town.computeWeightedTargetTownBuildingCapacityPerType = function() return { { 6 }, { 7 }, { 8 } } end
  api.engine.util.proposal.refreshConstruction = function(con, file)
    return { con = con, file = file, toAdd = { { construction = { params = { capacity = 9 } } } } }
  end
  api.cmd.makeScriptingSendEventCmd = function(_, id, name, param) return { kind = "event", id = id, name = name, param = param } end
  local script = LOADER.loaded[SCRIPT]
  w.fakeState = { get = w.state, set = function() end, subscribeToEvent = function() end }
  function w.ask(param) script.handleEvent({}, w.fakeState, "", "TypeShiftTest", "TypeShiftTest_Run", param) end
  w.step()
  return w
end

local function last(w, kind)
  for i = #w.sent, 1, -1 do if w.sent[i].kind == kind then return w.sent[i], i end end
end

test("type shift test: a level 2 home becomes level 1 industry and is followed for 30 days", function()
  local w = setup({})
  w.ask({ what = "swap", level = 2 })
  eq(w.count("swap"), 0, "nothing happens while the request waits for an update")
  w.step(1000)
  eq(w.count("swap"), 1)
  eq(last(w, "swap").p.con, 2302, "the only level 2 building")
  ok(w.logged("LEVELS in all towns: L1=2 L2=1 L3=0 L4=0"))
  ok(w.logged("BEFORE swap 1: con=2302"))
  ok(w.logged("setManualCamera(api.type.Vec2f.new(50, 0), 300)"))
  w.step(1)
  ok(w.logged("AFTER swap 1: con=2302"):find("type=industry", 1, true))
  ok(w.logged("MONEY swap 1: 1000 -> 900 (change -100)"))
  local _, needsAt = last(w, "needs")
  eq(w.sent[needsAt + 1].kind, "init", "the growth control's targets go back")
  eq(w.logged("NEEDS swap 1"), nil)
  w.step(DAY)
  ok(w.logged("NEEDS swap 1"))
  for _ = 1, 28 do w.step(DAY) end
  eq(w.logged("DAY30"), nil)
  w.step(DAY)
  ok(w.logged("DAY30 swap 1"))
  eq(w.logged("TSHIFT ERROR"), nil)
  eq(w.logged("PROBLEM"), nil)
  eq(w.logged("LOADED"), nil, "only after a load")
  w.restore()
end)

test("type shift test: another capacity goes into the proposal, and a missing level is reported", function()
  local w = setup({})
  w.ask({ what = "swap", level = 3 })
  w.ask({ what = "swap", level = 2, capacity = 4 })
  w.step(1000)
  ok(w.logged("NOTHING TO SWAP: no level 3 building of another type than shops"))
  eq(last(w, "swap").p.toAdd[1].construction.params.capacity, 4)
  ok(w.logged("CAPACITY set to 4 in the proposal: no error, it now reads 4"))
  w.restore()
end)

test("type shift test: a refused swap says why", function()
  local w = setup({ refuse = true })
  w.ask({ what = "swap", level = 2 })
  for _ = 1, 4 do w.step(1000) end
  ok(w.logged("SWAP 1 FAILED"):find("Collision", 1, true))
  w.restore()
end)

local function ratings()
  local cached = {}
  for _, k in ipairs({ "urban_care", "traffic_congestion", "people_happiness", "cargo_delivery", "noise", "pollution" }) do cached[k] = { value = 1 } end
  return { cachedRatings = cached, authorityScore = 1, eventFactors = { score = 1, reasonToPenalty = {} } }
end

test("type shift test: a penalty is sent, then logged while it recovers", function()
  local town = ratings()
  local w = setup({ townState = town })
  w.ask({ what = "reputation" })
  w.step(1000)
  local e = last(w, "event")
  eq(e.id, "Towns"); eq(e.name, "decreaseReputation"); eq(e.param.amount, -0.3); eq(e.param.reason, "DemolishedTownBuilding")
  ok(w.logged("OFF: the game should ignore it"), "the growth control has switched development off")
  town.eventFactors = { score = 0.7, reasonToPenalty = { DemolishedTownBuilding = 0.3 } }
  w.step(1)
  ok(w.logged("RATINGS after Bootle"):find("penalties=[DemolishedTownBuilding=0.300]", 1, true))
  for _ = 1, 16 do w.step(DAY) end
  ok(w.logged("RATINGS recovering Bootle, day 1"))
  town.eventFactors = { score = 1, reasonToPenalty = {} }
  w.step(DAY)
  ok(w.logged("RATINGS END Bootle"))
  eq(w.logged("TSHIFT ERROR"), nil)
  w.restore()
end)

test("type shift test: a penalty the game drops is called ignored", function()
  local w = setup({ townState = ratings() })
  w.ask({ what = "reputation", town = "Bootle" })
  for _ = 1, 3 do w.step(1000) end
  ok(w.logged("PENALTY IGNORED by Bootle"))
  w.restore()
end)

test("type shift test: the saved test survives a state migration, and a load reports it", function()
  local w = setup({})
  w.ask({ what = "swap", level = 2 })
  for _ = 1, 40 do w.step(1000) end
  local gstate = ug_require "/urban_development/growth_state.tl"
  local saved = gstate.migrate(w.state(), 1).typeShift
  eq(saved.shifts[1].phase, "done")
  w.restore()

  w = setup({ typeShift = saved, change = { [302] = { type = 2, level = 1, file = "x::/buildings/ind_1.con" } } })
  ok(w.logged("LOADED swap 1: con=2302"))
  w.restore()
end)
