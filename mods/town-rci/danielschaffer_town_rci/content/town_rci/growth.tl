-- PURE: decisions and log text for the town growth experiment (town-growth-test). No engine globals, no module loads.
local M : TownGrowthTest = {}

-- Every log line of the experiment starts with this, so one search finds them all.
M.PREFIX = "TGTEST"

-- True when a cycle is due. A first cycle (lastMs nil) is always due.
function M.isDue(nowMs : number, lastMs : number, intervalMs : number) : boolean
  if lastMs == nil then return true end
  return nowMs - lastMs >= intervalMs
end

-- "size": raise the town's size only; "develop": make the DevelopAt calls. Cycles count from 1.
function M.cycleKind(cycle : integer, driveSize : boolean, everyN : integer) : string
  if driveSize and everyN > 0 and cycle % everyN == 0 then return "size" end
  return "develop"
end

-- `batch` indices (1-based) into a list of `count` items, continuing after `cursor`, wrapping round.
-- Returns the indices and the new cursor (the last index used, 0 for an empty list).
function M.pickBatch(count : integer, cursor : integer, batch : integer) : {integer}, integer
  local out : {integer} = {}
  if count <= 0 then return out, 0 end
  local n = math.min(batch, count)
  local at = cursor % count
  for i = 1, n do
    at = at % count + 1
    out[i] = at
  end
  return out, at
end

-- Each factor grows by `step`, capped at start * (1 + maxGain). Returns the new factors and whether any changed.
function M.nextSizeFactors(current : {number}, start : {number}, step : number, maxGain : number) : {number}, boolean
  local out : {number} = {}
  local changed: boolean = false
  for i = 1, #current do
    local cap = start[i] * (1 + maxGain)
    local grown = math.min(current[i] * (1 + step), cap)
    if grown < current[i] then grown = current[i] end
    out[i] = grown
    if grown ~= current[i] then changed = true end
  end
  return out, changed
end

local function triple(v : {integer}) : string
  return string.format("%d/%d/%d", v[1] or 0, v[2] or 0, v[3] or 0)
end

-- One log line per cycle.
function M.sampleLine(s : TownGrowthTest.Sample) : string
  return string.format(
    "%s %s cycle=%d kind=%s dev=%s segments=%d radius-segments=%d buildings=%d target(RCI)=%s built(RCI)=%s size=%.3f/%.3f/%.3f calls(develop=%d size=%d)",
    M.PREFIX, s.date, s.cycle, s.kind, tostring(s.developmentActive), s.segments, s.radiusSegments, s.buildings,
    triple(s.target), triple(s.built), s.size[1] or 0, s.size[2] or 0, s.size[3] or 0, s.developCalls, s.sizeCalls)
end

-- The answer in one phrase, from the first and the latest sample.
function M.verdict(first : TownGrowthTest.Sample, last : TownGrowthTest.Sample) : string
  local segments = math.max(last.segments - first.segments, last.radiusSegments - first.radiusSegments)
  local buildings = last.buildings - first.buildings
  if last.developCalls == 0 then return "NO DATA YET: no DevelopAt calls made" end
  if buildings > 0 and segments <= 0 then return "YES: buildings grew with no new street segments" end
  if buildings > 0 then return "MIXED: buildings grew but street segments grew too" end
  if segments > 0 then return "NO: street segments grew without new buildings" end
  return "NO GROWTH: no new buildings and no new streets"
end

-- Before and after in one line, logged every cycle; the last one is the result.
function M.summaryLine(first : TownGrowthTest.Sample, last : TownGrowthTest.Sample) : string
  local function d(a : integer, b : integer) : string return string.format("%d -> %d (%+d)", a, b, b - a) end
  return string.format(
    "%s SUMMARY %s to %s: segments %s, radius-segments %s, buildings %s, target(RCI) %s -> %s, built(RCI) %s -> %s, calls(develop=%d size=%d) => %s",
    M.PREFIX, first.date, last.date, d(first.segments, last.segments), d(first.radiusSegments, last.radiusSegments), d(first.buildings, last.buildings),
    triple(first.target), triple(last.target), triple(first.built), triple(last.built),
    last.developCalls, last.sizeCalls, M.verdict(first, last))
end

return M
