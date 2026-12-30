-- ENGINE, THROWAWAY TEST (prefix TSHIFT): can a level 2 or 3 building become a level 1 building of another type, and can a mod
-- lower a town's reputation? To remove it: delete this file and every line marked TYPE-SHIFT TEST.
-- Started from the game's console; a request is carried out at the next update while the game runs:
--   api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd("", "TypeShiftTest", "TypeShiftTest_Run", { what = "swap", level = 2 }))
-- what = "swap": level 1..4, to = "shops"|"industry" (default: industry, shops for level 3), town = name, capacity = the new one.
-- what = "reputation": amount 0..1 (default 0.3), town = name.
local seeds = ug_require "trexarming_urban_development::/urban_development/district_seeds.tl" as TownDistrictSeeds
local town_util = ug_require "::/game_mechanics/towns/town_util.tl" as TownUtil
local M : TownTypeShiftTest = {}

local EVENT <const> = "TypeShiftTest_Run"
local RATINGS <const> = { "urban_care", "traffic_congestion", "people_happiness", "cargo_delivery", "noise", "pollution" }
local TYPE_NAMES <const> = { "homes", "shops", "industry" }
local IDLE_DAYS <const> = 0.25        -- between two looks at the saved state when nothing is waiting
local SWAP_TIMEOUT_DAYS <const> = 2
local LATER_DAYS <const> = 30
local RECOVERY_LOG_DAYS <const> = 15
local RECOVERY_MAX_DAYS <const> = 300

-- Per copy of the script; everything else is in the saved state.
local nextMs : number = 0
local loadedShown = false

local function say(text : string, ...: any)
  print("TSHIFT " .. string.format(text, ...))
end

local function townOf(e : integer) : Engine.Component.Town
  return api.engine.getComponent(e, api.type.ComponentType.TOWN) as Engine.Component.Town
end

local function townName(e : integer) : string
  return api.engine.util.getEntityName(e)
end

local function sums(rows : {{integer}}) : string
  local out : {string} = {}
  for i = 1, 3 do
    local sum = 0
    for _, v in ipairs(rows[i]) do sum = sum + v end
    out[i] = tostring(sum)
  end
  return table.concat(out, "/")
end

-- ---- the swap --------------------------------------------------------------------------------------------------

local function townText(s : TownControlState, town : integer) : string
  local util = api.engine.util.town
  local entry = s.towns[town as Engine.Entity]
  local wanted = entry and entry.landUse
  return string.format("town %s built(RCI)=%s engine-target(RCI)=%s mod-target(RCI)=%s", townName(town),
    sums(util.computeActualTownBuildingCapacityPerType(town) as {{integer}}),
    sums(util.computeWeightedTargetTownBuildingCapacityPerType(town) as {{integer}}),
    wanted and string.format("%.0f/%.0f/%.0f", wanted[1], wanted[2], wanted[3]) or "none")
end

-- The building and how many people have it as their home, work or shop.
local function buildingText(shift : TownTypeShiftTest.Shift) : string
  return string.format("%s people=%d", seeds.internals.describe(shift.con),
    #api.engine.system.simPersonSystem.getSimPersonsForDestination(shift.building))
end

local function report(s : TownControlState, shift : TownTypeShiftTest.Shift, stage : string)
  say("%s swap %d: %s", stage, shift.id, buildingText(shift))
  say("%s swap %d: %s balance=%s", stage, shift.id, townText(s, shift.town), tostring(seeds.internals.balance()))
end

local function townMatches(town : integer, wanted : string) : boolean
  return wanted == nil or townName(town) == wanted
end

-- The home (any other type when there is none) with the largest capacity at that level which can become `landUse`.
local function pickBuilding(t : TownTypeShiftTest.State, level : integer, landUse : integer, wantedTown : string) : TownTypeShiftTest.Shift
  local used : {integer : boolean} = {}
  for _, shift in ipairs(t.shifts) do used[shift.building] = true end
  local files = seeds.internals.levelOneFiles(landUse)
  local levels : {integer} = { 0, 0, 0, 0 }
  local best : TownTypeShiftTest.Shift = nil
  local bestRank = -1
  for town, buildings in pairs(api.engine.system.townBuildingSystem.getTown2BuildingMap()) do
    if townMatches(town as integer, wantedTown) then
      for _, b in ipairs(buildings) do
        local tb = api.engine.getComponent(b, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
        levels[tb.level] = (levels[tb.level] or 0) + 1
        if tb.level == level and not tb.blockedDevelopment and not used[b as integer] then
          local pc = api.engine.getComponent(tb.personCapacity, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
          local own = (pc.type as integer) + 1
          local rank = pc.capacity + (own == 1 and 100000 or 0)
          if own ~= landUse and rank > bestRank then
            local c = api.engine.getComponent(tb.construction, api.type.ComponentType.CONSTRUCTION) as Engine.Component.Construction
            local file = seeds.internals.matchingFile(c.fileName, files)
            if file then
              bestRank = rank
              best = { id = #t.shifts + 1, phase = "sent", con = tb.construction as integer, building = b as integer, town = town as integer,
                x = c.transf[13], y = c.transf[14], file = file, landUse = landUse, sentMs = 0 }
            end
          end
        end
      end
    end
  end
  say("LEVELS in %s: L1=%d L2=%d L3=%d L4=%d", wantedTown or "all towns", levels[1], levels[2], levels[3], levels[4])
  return best
end

-- Writes another capacity into a proposal, to see whether that works: refreshConstruction keeps the old building's.
local function setCapacity(proposal : Proposal, capacity : integer) : boolean
  local ok, err = pcall(function() : string
    local list = proposal.toAdd
    local construction = list[1].construction
    local params = construction.params as {string : any}
    params.capacity = capacity
    construction.params = params as table
    list[1].construction = construction
    proposal.toAdd = list
    return ""
  end)
  local readOk, now = pcall(function() : any return (proposal.toAdd[1].construction.params as {string : any}).capacity end)
  say("CAPACITY set to %d in the proposal: %s, it now reads %s", capacity, ok and "no error" or tostring(err), readOk and tostring(now) or "an error")
  return ok
end

local function startSwap(s : TownControlState, t : TownTypeShiftTest.State, p : TownTypeShiftTest.Request, now : number)
  local landUse = p.to == "shops" and 2 or p.to == "industry" and 3 or p.level == 3 and 2 or 3
  local shift = pickBuilding(t, p.level, landUse, p.town)
  if shift == nil then
    say("NOTHING TO SWAP: no level %d building of another type than %s", p.level, TYPE_NAMES[landUse])
    return
  end
  shift.sentMs = now
  shift.balance = seeds.internals.balance()
  say("SWAP %d: a level %d building in %s becomes %s", shift.id, p.level, townName(shift.town), shift.file)
  say("LOOK swap %d: api.gui.camera.setManualCamera(api.type.Vec2f.new(%.0f, %.0f), 300)", shift.id, shift.x, shift.y)
  report(s, shift, "BEFORE")
  local proposal = seeds.internals.swapProposal(shift.con, shift.file)
  if p.capacity and not setCapacity(proposal, p.capacity) then return end
  t.shifts[#t.shifts + 1] = shift
  api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(proposal, nil, true, false))
end

local function followSwap(s : TownControlState, shift : TownTypeShiftTest.Shift, now : number, afterSwap : function(integer, integer))
  local days = (now - shift.sentMs) / api.util.getDefaultDayDuration()
  if shift.phase == "sent" then
    if not api.engine.entityExists(shift.con) then
      say("SWAP %d: construction %d is gone; standing there now: %s", shift.id, shift.con, tostring(seeds.internals.constructionAt(shift.x, shift.y)))
      shift.phase = "failed"
      return
    end
    local c = api.engine.getComponent(shift.con, api.type.ComponentType.CONSTRUCTION) as Engine.Component.Construction
    if not seeds.internals.sameFile(c.fileName, shift.file) then
      if days < SWAP_TIMEOUT_DAYS then return end
      local state = api.engine.util.proposal.makeProposalData(seeds.internals.swapProposal(shift.con, shift.file)).errorState
      say("SWAP %d FAILED, unchanged after %d days: messages=[%s] warnings=[%s]", shift.id, SWAP_TIMEOUT_DAYS,
        table.concat(state.messages, "; "), table.concat(state.warnings, "; "))
      shift.phase = "failed"
      return
    end
    shift.building = c.townBuildings[1] as integer
    report(s, shift, "AFTER")
    local money = seeds.internals.balance()
    say("MONEY swap %d: %s -> %s (change %s)", shift.id, tostring(shift.balance), tostring(money),
      money and shift.balance and tostring(money - shift.balance) or "unknown: money is infinite")
    seeds.internals.resendNeeds(shift.town)
    afterSwap(shift.town, shift.building)
    shift.phase = "needs"
  elseif shift.phase == "needs" and days >= 1 then
    report(s, shift, "NEEDS")
    shift.phase = "later"
  elseif shift.phase == "later" and days >= LATER_DAYS then
    report(s, shift, "DAY30")
    shift.phase = "done"
  end
end

-- ---- the reputation penalty ------------------------------------------------------------------------------------

local function ratingOf(state : TownTypeShiftTest.TownRatings, key : string) : number
  local cached = state.cachedRatings[key]
  return cached and cached.value or 1
end

local function ratingsText(town : integer) : string
  local state = town_util.externalGetTownState(town as Engine.Entity) as TownTypeShiftTest.TownRatings
  local parts : {string} = {}
  for _, key in ipairs(RATINGS) do parts[#parts + 1] = string.format("%s=%.3f", key, ratingOf(state, key)) end
  local reasons : {string} = {}
  for reason, penalty in pairs(state.eventFactors.reasonToPenalty) do reasons[#reasons + 1] = string.format("%s=%.3f", reason, penalty) end
  table.sort(reasons)
  return string.format("%s authority=%.3f reputation-score=%.4f penalties=[%s]", table.concat(parts, " "), state.authorityScore,
    state.eventFactors.score, table.concat(reasons, ","))
end

local function scoreOf(town : integer) : number
  return (town_util.externalGetTownState(town as Engine.Entity) as TownTypeShiftTest.TownRatings).eventFactors.score
end

-- The town whose other five ratings are best: there a lower reputation becomes the authority score soonest.
local function pickTown(wantedTown : string) : integer
  local best : integer = nil
  local bestLowest = -1.0
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local state = town_util.externalGetTownState(e) as TownTypeShiftTest.TownRatings
    if state ~= nil and townMatches(e as integer, wantedTown) then
      local lowest = 1.0
      for _, key in ipairs(RATINGS) do
        if key ~= "urban_care" then lowest = math.min(lowest, ratingOf(state, key)) end
      end
      if lowest > bestLowest then best, bestLowest = e as integer, lowest end
    end
  end, api.type.ComponentType.TOWN)
  return best
end

local function startPenalty(t : TownTypeShiftTest.State, p : TownTypeShiftTest.Request, now : number)
  local town = pickTown(p.town)
  if town == nil then
    say("NO TOWN named %s", tostring(p.town))
    return
  end
  local amount = p.amount or 0.3
  say("PENALTY of %.2f for %s, development %s", amount, townName(town),
    townOf(town).developmentActive and "ON" or "OFF: the game should ignore it")
  say("RATINGS before %s: %s", townName(town), ratingsText(town))
  t.penalties[#t.penalties + 1] = { phase = "sent", town = town, sentMs = now, before = scoreOf(town), nextLogMs = 0 }
  api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd("", "Towns", "decreaseReputation",
    { townEntity = town, amount = -amount, reason = "DemolishedTownBuilding" }))
end

local function followPenalty(penalty : TownTypeShiftTest.Penalty, now : number)
  local day = api.util.getDefaultDayDuration()
  local days = (now - penalty.sentMs) / day
  local score = scoreOf(penalty.town)
  if penalty.phase == "sent" then
    if score < penalty.before - 0.0001 then
      say("RATINGS after %s: %s", townName(penalty.town), ratingsText(penalty.town))
      penalty.phase = "recovering"
      penalty.nextLogMs = now + RECOVERY_LOG_DAYS * day
    elseif days >= 1 then
      say("PENALTY IGNORED by %s: %s", townName(penalty.town), ratingsText(penalty.town))
      penalty.phase = "done"
    end
  elseif penalty.phase == "recovering" then
    local over = score >= penalty.before - 0.0001 or days >= RECOVERY_MAX_DAYS
    if not over and now < penalty.nextLogMs then return end
    say("RATINGS %s %s, day %.0f: %s", over and "END" or "recovering", townName(penalty.town), days, ratingsText(penalty.town))
    penalty.nextLogMs = now + RECOVERY_LOG_DAYS * day
    if over then penalty.phase = "done" end
  end
end

-- ---- hooks -----------------------------------------------------------------------------------------------------

local function step(s : TownControlState, now : number, afterSwap : function(integer, integer))
  local t = s.typeShift
  if not loadedShown then
    for _, shift in ipairs(t.shifts) do
      if api.engine.entityExists(shift.con) then report(s, shift, "LOADED") else say("LOADED swap %d: the building is gone", shift.id) end
    end
  end
  for _, shift in ipairs(t.shifts) do followSwap(s, shift, now, afterSwap) end
  for _, penalty in ipairs(t.penalties) do followPenalty(penalty, now) end
  local requests = t.requests
  t.requests = {}
  for _, p in ipairs(requests) do
    if p.what == "swap" then startSwap(s, t, p, now)
    elseif p.what == "reputation" then startPenalty(t, p, now)
    else say("UNKNOWN what=%s", tostring(p.what)) end
  end
  for _, shift in ipairs(t.shifts) do if shift.phase == "sent" then nextMs = now end end
  for _, penalty in ipairs(t.penalties) do if penalty.phase == "sent" then nextMs = now end end
end

function M.subscribe(state : GameScriptState<TownControlState>)
  state:subscribeToEvent(EVENT)
end

-- Every update. `afterSwap(town, building)` lets the growth control put its targets back and forget the building's type.
function M.update(state : GameScriptState<TownControlState>, now : number, afterSwap : function(integer, integer))
  if now < nextMs then return end
  nextMs = now + IDLE_DAYS * api.util.getDefaultDayDuration()
  local s = state:get()
  if s ~= nil and s.typeShift ~= nil then
    local ok, err = pcall(function() : string
      step(s, now, afterSwap)
      return ""
    end)
    if not ok then say("ERROR %s", tostring(err)) end
    state:set(s)
  end
  loadedShown = true
end

-- True when the event was the test's.
function M.handleEvent(state : GameScriptState<TownControlState>, name : string, param : any) : boolean
  if name ~= EVENT then return false end
  local s = state:get()
  s.typeShift = s.typeShift or { requests = {}, shifts = {}, penalties = {} }
  table.insert(s.typeShift.requests, param as TownTypeShiftTest.Request)
  state:set(s)
  say("REQUEST received: %s. It runs as soon as the game is not paused.", tostring((param as TownTypeShiftTest.Request).what))
  return true
end

return M
