-- PURE: town experience the mod adds while a town's development is off. No engine globals and no module loads.
--
-- Why: the base script drops all experience for a town with development off (town_growth.script.tl:28, inside
-- addExperience), so the growth target would freeze. The mod works out the experience the base script would have
-- added and passes it on through the Towns event "_debugAddExperience" (town_growth.script.tl, handleEvent).
--
-- COPIED from town_growth.script.tl in the installed copy of the base files (zip game_mechanics.zip):
--   raw experience = amount * round(2 ^ tier)                      line 61
--   scaled by the town's xp factor, whole part added, rest random   lines 63-76 (the mod carries the rest instead)
--   tier of a passenger arrival: same town 0, neighbour 1, other 2  lines 663-689, none for a non-town origin
--   percentage grant: ceil((next - current level exp) * amount)     line 608
-- The town card shows "Earned Last Year" from the town's log book, not from its experience, so the same amounts are
-- logged under the base script's names: experience_raw_<tier>_<source> and experience_gain_<tier>_<source>.
-- tests/vanilla_match_spec.lua checks these lines against the installed copy.
local M : TownXp = {}

function M.rawXp(amount : number, tier : integer) : integer
  return math.floor(amount * math.floor(2 ^ tier + 0.5) + 0.5)
end

-- Adds `raw * factor` to the carried fraction. Returns the whole experience to pass on and the new carry.
-- The base script rounds the fraction up at random; carrying it gives the same average.
function M.accrue(carry : number, raw : number, factor : number) : integer, number
  local total = carry + raw * factor
  local whole = math.floor(total + 1e-9)
  return whole, total - whole
end

-- Tier of experience from a passenger arriving at a town building. `fromKnown`: the origin building still exists.
-- `fromIsTown`: it is a town building (not an industry). Returns -1 for no experience.
function M.passengerTier(fromKnown : boolean, fromIsTown : boolean, sameTown : boolean, neighbour : boolean) : integer
  if not fromKnown then return 0 end
  if not fromIsTown then return -1 end
  if sameTown then return 0 end
  if neighbour then return 1 end
  return 2
end

function M.percentageXp(currentLevelExp : number, nextLevelExp : number, amount : number) : integer
  return math.ceil((nextLevelExp - currentLevelExp) * amount)
end

-- Did the experience we passed on arrive? `expected` = the value after our last grant, `actual` = the value now.
-- Returns the new count of misses in a row and whether the pass-on counts as broken.
function M.checkTopUp(expected : number, actual : number, misses : integer, limit : integer) : integer, boolean
  if actual >= expected then return 0, false end
  misses = misses + 1
  return misses, misses >= limit
end

-- Adds one piece of experience to `log`, the amounts still to be written to the town's log book, keyed by log name.
function M.logAdd(log : {string : integer}, tier : integer, source : string, raw : integer, gain : integer)
  local suffix = string.format("%d_%s", tier, source)
  if raw > 0 then log["experience_raw_" .. suffix] = (log["experience_raw_" .. suffix] or 0) + raw end
  if gain > 0 then log["experience_gain_" .. suffix] = (log["experience_gain_" .. suffix] or 0) + gain end
end

-- `log` as the entries of makeJournalLogEntryCmd, each incremental, sorted by name.
function M.logEntries(log : {string : integer}) : {{string, integer, boolean}}
  local names : {string} = {}
  for name, _ in pairs(log) do names[#names + 1] = name end
  table.sort(names)
  local out : {{string, integer, boolean}} = {}
  for i, name in ipairs(names) do out[i] = { name, log[name], true } end
  return out
end

return M
