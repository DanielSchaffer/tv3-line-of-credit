-- PURE: the saved state of the town growth control. No engine globals and no module loads.
--
-- The state is the only record of which towns the mod switched off. A town with development off that is not in it
-- cannot be told apart from one someone else switched off, so the state must never be dropped: older versions are
-- migrated (entries kept, missing fields filled), never reset.
local M : TownControlStateLogic = {}

local ENTRY_DEFAULTS : {string : number} = {
  takenAtMs = 0, lastMs = 0, xpPending = 0, xpCarry = 0, xpMisses = 0, seedCursor = 0, pickCursor = 0,
  pendingCalls = 0, buildingsAtCall = 0, calls = 0, added = 0, empty = 0, streak = 0, noRoad = 0, lastLogMs = 0,
}

function M.fresh(version : integer) : TownControlState
  return { version = version, towns = {}, topUpBroken = false }
end

-- The state at `current`. A missing state is fresh; any other state, whatever its version, keeps its towns, so a
-- version bump (or a downgrade) never orphans towns that are switched off. Does not modify its input.
function M.migrate(s : TownControlState, current : integer) : TownControlState
  if type(s) ~= "table" or type(s.towns) ~= "table" then return M.fresh(current) end
  local out = M.fresh(current)
  out.topUpBroken = s.topUpBroken == true
  for e, entry in pairs(s.towns) do
    local copy : {string : any} = {}
    for k, v in pairs(entry as {string : any}) do copy[k] = v end
    for k, v in pairs(ENTRY_DEFAULTS) do
      if copy[k] == nil then copy[k] = v end
    end
    if copy.confirmedOff == nil then copy.confirmedOff = true end   -- only a town the mod switched off is ever in the list
    out.towns[e] = copy as TownControlEntry
  end
  return out
end

-- Called once per session (when the script first steps after a load): a pass-on problem seen in an earlier
-- session is not carried over, and the expectation of the last pass-on is forgotten. Changes `s`.
function M.startSession(s : TownControlState)
  s.topUpBroken = false
  for _, entry in pairs(s.towns) do
    entry.xpMisses = 0
    entry.xpExpected = nil
  end
end

-- The experience to send when a town is given back: what it holds, but only when passing on works and the base
-- script has a record for the town (its handler indexes that record without a check). 0 means send nothing.
function M.giveBackExperience(pending : integer, passOnBroken : boolean, baseRecordExists : boolean) : integer
  if passOnBroken or not baseRecordExists or pending == nil or pending <= 0 then return 0 end
  return pending
end

-- initialLandUseCapacities that make the engine's own target (initial x sizeFactors) equal `wanted`: each land use's
-- wanted capacity over its size factor, rounded (what the base town editor does for a new size, gui.zip town editor
-- `makeCmdSize`). Used for a town that is given back (wanted = built: Plainfield 214 x 5.28 = 1130 against 1132 built)
-- and, for a controlled town, with the mod's target after every command that resets the initial. A size factor of 0
-- or less gives 0 for that land use.
function M.initialFor(wanted : {number}, sizeFactors : {number}) : {integer}
  local out : {integer} = {}
  for i = 1, 3 do
    local f = sizeFactors[i]
    out[i] = (f ~= nil and f > 0) and math.max(0, math.floor(wanted[i] / f + 0.5)) or 0
  end
  return out
end

-- initialFor for the built capacity, on give-back.
function M.giveBackInitial(built : {number}, sizeFactors : {number}) : {integer}
  return M.initialFor(built, sizeFactors)
end

-- The best guess at the initial capacities from before the take-over, for an entry saved without them: the live
-- values (reset by the engine to what is built) over the size factors. Files-only estimate, see the docs.
function M.estimateInitial(live : {number}, sizeFactors : {number}) : {number}
  local out : {number} = {}
  for i = 1, 3 do
    local f = sizeFactors[i]
    out[i] = (f ~= nil and f > 0) and live[i] / f or live[i]
  end
  return out
end

return M
