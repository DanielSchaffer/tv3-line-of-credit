-- PURE: the saved state of the town growth control. No engine globals and no module loads.
--
-- The state is the only record of which towns the mod switched off. A town with development off that is not in it
-- cannot be told apart from one someone else switched off, so the state must never be dropped: older versions are
-- migrated (entries kept, missing fields filled), never reset.
local M : TownControlStateLogic = {}

local ENTRY_DEFAULTS : {string : number} = {
  takenAtMs = 0, lastMs = 0, xpPending = 0, xpCarry = 0, xpMisses = 0, seedCursor = 0,
  pendingCalls = 0, buildingsAtCall = 0, calls = 0, added = 0, empty = 0, streak = 0, noRoad = 0, lastLogMs = 0,
}

function M.fresh(version : integer) : TownControlState
  return { version = version, towns = {}, stops = {}, usageMs = 0, searchCursor = 0, topUpBroken = false }
end

-- The state at `current`. A missing state is fresh; any other state, whatever its version, keeps its towns, so a
-- version bump (or a downgrade) never orphans towns that are switched off. Does not modify its input.
function M.migrate(s : TownControlState, current : integer) : TownControlState
  if type(s) ~= "table" or type(s.towns) ~= "table" then return M.fresh(current) end
  local out = M.fresh(current)
  out.topUpBroken = s.topUpBroken == true
  out.usageMs = type(s.usageMs) == "number" and s.usageMs or 0
  out.searchCursor = type(s.searchCursor) == "number" and s.searchCursor or 0
  -- Stop records are only a cache of readings: a malformed one is dropped, not repaired.
  if type(s.stops) == "table" then
    for id, rec in pairs(s.stops) do
      if type(rec) == "table" and type(rec.x) == "number" and type(rec.y) == "number" then
        out.stops[id] = {
          x = rec.x, y = rec.y, working = rec.working == true, room = type(rec.room) == "number" and rec.room or 0,
          classifiedMs = type(rec.classifiedMs) == "number" and rec.classifiedMs or nil,
          share = type(rec.share) == "number" and rec.share or 0,
          sampledMs = type(rec.sampledMs) == "number" and rec.sampledMs or nil,
        }
      end
    end
  end
  for e, entry in pairs(s.towns) do
    -- Whatever is saved for a town, it stays in the list: a town in it is switched off, and must be given back. A
    -- malformed entry becomes a minimal one (defaults, no saved initial), and give-back falls back to an estimate.
    local copy : {string : any} = {}
    if type(entry) == "table" then
      for k, v in pairs(entry as {string : any}) do copy[k] = v end
    end
    for k, v in pairs(ENTRY_DEFAULTS) do
      if type(copy[k]) ~= "number" then copy[k] = v end
    end
    if type(copy.initial) ~= "table" then copy.initial = nil end
    if type(copy.landUse) ~= "table" then copy.landUse = nil end
    copy.confirmedOff = copy.confirmedOff ~= false   -- only a town the mod switched off is ever in the list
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

-- initialFor for the built capacity, on give-back. A land use whose size factor is zero or missing cannot be divided
-- into; it gets the saved original (`saved`, from the take-over) instead of 0, so that entry is not lost.
function M.giveBackInitial(built : {number}, sizeFactors : {number}, saved : {number} | nil) : {integer}
  local out = M.initialFor(built, sizeFactors)
  local savedList : {number} = saved or {}
  for i = 1, 3 do
    local f = sizeFactors[i]
    if not (f ~= nil and f > 0) then
      local original = savedList[i]
      out[i] = (original ~= nil and original > 0) and math.floor(original + 0.5) or 0
    end
  end
  return out
end

-- Gives each town back on its own: one that throws is recorded and the rest still get theirs. Returns the entities
-- given back and the failures as `{entity, message}` pairs. `giveOne` is the engine-side give-back of one town.
function M.giveEachBack(list : {Engine.Entity}, giveOne : function(Engine.Entity)) : {Engine.Entity}, {{Engine.Entity, string}}
  local done : {Engine.Entity} = {}
  local failed : {{Engine.Entity, string}} = {}
  for _, e in ipairs(list) do
    local ok, err = pcall(function() : string giveOne(e); return "" end)
    if ok then done[#done + 1] = e else failed[#failed + 1] = { e, tostring(err) } end
  end
  return done, failed
end

-- Runs `fn`; if it throws, saves `s` first (so what `fn` already sent on, such as experience, is not sent again by a
-- later give-back from the saved state) and then rethrows. Experience is therefore counted at most once.
function M.saveOnError(s : TownControlState, save : function(TownControlState), fn : function())
  local ok, err = pcall(function() : string fn(); return "" end)
  if ok then return end
  pcall(function() : string save(s); return "" end)
  error(err, 0)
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
