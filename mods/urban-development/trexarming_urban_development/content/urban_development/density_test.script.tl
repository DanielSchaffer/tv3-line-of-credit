-- ENGINE: the density test (throwaway build, never merged). Log prefix: TDENS.
-- In the largest town the growth control has switched off, sends one makeTownDevelopAtCmd at a time and logs what each did.
-- Round 1: upgradeBuildings false in the west half, true in the east half. Round 2: the same spots with the halves swapped,
-- so every spot is tried both ways. The growth control leaves the town alone meanwhile (it reads `hold` from this state).
-- State is shared by the copies of this script: the copy that finds a step due saves the next time first.
local dt = ug_require "trexarming_urban_development::/urban_development/density_test.tl" as TownDensityTest
local demand = ug_require "trexarming_urban_development::/urban_development/demand.tl" as TownRciDemand
local gstate = ug_require "trexarming_urban_development::/urban_development/growth_state.tl" as TownControlStateLogic
local entity_util = ug_require "::/scripts/entity_util.tl" as EntityUtil

local STEP_DAYS <const> = 0.25
local SETTLE_DAYS <const> = 6     -- before the first reading: the growth control's last requests finish
local AFTER_CHANGE_DAYS <const> = 1   -- keep watching this long after the first change
local GIVE_UP_DAYS <const> = 4    -- effects took up to about 3 days in earlier tests
local PER_GROUP <const> = 5       -- spots per half, type and kind of place
local EXTRA <const> = 600         -- capacity each type is short of its target at the start; the target then stays fixed

local function say(text : string)
  print(dt.PREFIX .. " " .. text)
end

local function readTown(town : Engine.Entity) : {integer : DensityBuilding}
  local out : {integer : DensityBuilding} = {}
  for _, b in ipairs(api.engine.system.townBuildingSystem.getTown2BuildingMap()[town] or {}) do
    local at = entity_util.getPosition(b)
    local building = api.engine.getComponent(b, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
    local capacity = api.engine.getComponent(building.personCapacity, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
    if at ~= nil and capacity ~= nil then
      out[b as integer] = { x = at.x, y = at.y, type = (capacity.type as integer) + 1, level = building.level as integer, capacity = capacity.capacity as integer }
    end
  end
  return out
end

local function triple(v : {number}) : string
  return string.format("%.0f/%.0f/%.0f", v[1], v[2], v[3])
end

local function builtOf(town : Engine.Entity) : {number}
  return demand.totals(api.engine.util.town.computeActualTownBuildingCapacityPerType(town)) as {number}
end

local function engineTargetOf(town : Engine.Entity) : {number}
  return demand.totals(api.engine.util.town.computeWeightedTargetTownBuildingCapacityPerType(town)) as {number}
end

local function sendTarget(town : Engine.Entity, wanted : {number})
  local component = api.engine.getComponent(town, api.type.ComponentType.TOWN) as Engine.Component.Town
  api.cmd.sendCommand(api.cmd.makeTownSetInitialLandUseCapacitiesCmd(town, gstate.initialFor(wanted, component.sizeFactors as {number})))
end

-- The largest town whose development is off (the growth control switches every town off).
local function largestTown() : Engine.Entity, integer
  local best : Engine.Entity = nil
  local most = 0
  local map = api.engine.system.townBuildingSystem.getTown2BuildingMap()
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local town = api.engine.getComponent(e, api.type.ComponentType.TOWN) as Engine.Component.Town
    local n = #(map[e] or {})
    if not town.developmentActive and n > most then best, most = e, n end
  end, api.type.ComponentType.TOWN)
  return best, most
end

local function logHalves(s : DensityTestState, when : string)
  for _, half in ipairs({ "west", "east" }) do
    say(string.format("HALF %s %s", when, dt.halfText(s.before, s.lineX, half)))
  end
end

-- Logs the target beside what is built. The gap is the growth that is still wanted (question 4).
local function logTarget(s : DensityTestState, when : string)
  local town = s.hold.town as Engine.Entity
  say(string.format("TARGET %s wanted(RCI)=%s engine-target(RCI)=%s built(RCI)=%s", when, triple(s.wanted), triple(engineTargetOf(town)), triple(builtOf(town))))
end

local function sendRequest(s : DensityTestState, now : number)
  local spot = s.spots[s.index]
  local town = s.hold.town as Engine.Entity
  s.upgrades = (spot.half == "east") == (s.round == 1)
  s.sentMs = now
  s.changedMs = nil
  sendTarget(town, s.wanted)
  api.cmd.sendCommand(api.cmd.makeTownDevelopAtCmd(api.type.Vec2f.new(spot.x, spot.y), false, s.upgrades))
  sendTarget(town, s.wanted)   -- each request resets the initial capacities to what is built
end

local function start(s : DensityTestState, now : number)
  local town = s.hold.town as Engine.Entity
  s.before = readTown(town)
  s.lineX = dt.middle(s.before)
  s.spots = dt.pickSpots(s.before, s.lineX, PER_GROUP)
  local built = builtOf(town)
  s.wanted = { built[1] + EXTRA, built[2] + EXTRA, built[3] + EXTRA }
  say(string.format("START town=%s id=%d: %d spots, two rounds; the halves meet at x=%.0f; west has upgrades off in round 1", api.engine.util.getEntityName(town), town as integer, #s.spots, s.lineX))
  for i, p in ipairs(s.spots) do
    say(string.format("SPOT %d half=%s place=%s type=%s at=(%.0f,%.0f) within100m=%d belowLevel3within40m=%d", i, p.half, p.place, dt.typeName(p.type), p.x, p.y, p.near, p.open))
  end
  logHalves(s, "start")
  if #s.spots == 0 then
    say("DONE no comparable spots in both halves; use a save with a bigger town")
    s.phase = "done"
    s.hold.active = false
    return
  end
  s.phase = "run"
  s.round = 1
  s.index = 1
  sendRequest(s, now)
end

local function finishRequest(s : DensityTestState, now : number, current : {integer : DensityBuilding}, changes : {DensityChange})
  local spot = s.spots[s.index]
  local day = api.util.getDefaultDayDuration()
  local town = s.hold.town as Engine.Entity
  say(string.format("REQUEST round=%d spot=%d/%d upgrades=%s half=%s place=%s type=%s changes=%d days=%.2f wanted(RCI)=%s engine-target(RCI)=%s built(RCI)=%s",
    s.round, s.index, #s.spots, tostring(s.upgrades), spot.half, spot.place, dt.typeName(spot.type), #changes, (now - s.sentMs) / day,
    triple(s.wanted), triple(engineTargetOf(town)), triple(builtOf(town))))
  for _, c in ipairs(changes) do
    say(string.format("CHANGE round=%d spot=%d upgrades=%s %s", s.round, s.index, tostring(s.upgrades), dt.changeText(c)))
  end
  s.results[#s.results + 1] = { upgrades = s.upgrades, place = spot.place, type = spot.type, changes = changes }
  s.before = current
  s.index = s.index + 1
  if s.index > #s.spots then
    logHalves(s, "after round " .. s.round)
    logTarget(s, "after round " .. s.round)
    for _, line in ipairs(dt.summary(s.results)) do say(string.format("%s (rounds so far: %d)", line, s.round)) end
    s.round = s.round + 1
    s.index = 1
  end
  if s.round > 2 then
    s.phase = "done"
    s.hold.active = false
    say("DONE copy the log now, before the game is started again")
    return
  end
  sendRequest(s, now)
end

local function step(s : DensityTestState, now : number)
  local day = api.util.getDefaultDayDuration()
  if s.phase == "wait" then
    local town, count = largestTown()
    if town == nil then return end
    s.hold = { town = town as integer, active = true }
    s.phase = "settle"
    s.sentMs = now
    say(string.format("CHOSEN town=%s id=%d buildings=%d; starts in %d days", api.engine.util.getEntityName(town), town as integer, count, SETTLE_DAYS))
  elseif s.phase == "settle" then
    if now - s.sentMs >= SETTLE_DAYS * day then start(s, now) end
  elseif s.phase == "run" then
    local current = readTown(s.hold.town as Engine.Entity)
    local changes = dt.diff(s.before, current, s.spots[s.index], s.lineX)
    if #changes > 0 and s.changedMs == nil then s.changedMs = now end
    if (s.changedMs ~= nil and now - s.changedMs >= AFTER_CHANGE_DAYS * day) or now - s.sentMs >= GIVE_UP_DAYS * day then
      finishRequest(s, now, current, changes)
    end
  end
end

local ret : GameScript<DensityTestState> = {
  update = function(_userParams : table, state : GameScriptState<DensityTestState>, delta : number) : any
    if delta == 0.0 then return end
    local now = (api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME) as Engine.Component.GameTime).gameTime
    local s = state:get()
    if s == nil or s.phase == nil then
      s = { phase = "wait", nextMs = now, results = {} }
      say("LOADED waiting for a town whose development is off: turn on \"Control town growth\"")
    end
    if s.phase == "done" or now < s.nextMs then return end
    s.nextMs = now + STEP_DAYS * api.util.getDefaultDayDuration()
    state:set(s)
    step(s, now)
    state:set(s)
  end,
}

return ret
