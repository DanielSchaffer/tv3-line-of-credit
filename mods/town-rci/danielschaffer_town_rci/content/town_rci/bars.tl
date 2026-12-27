-- PURE: bar heights for the demand graph. No engine globals and no module loads.
-- A bar grows up when the target is above built capacity, down when built is above target, and is empty when demand is met.
local M : TownRciBars = {
  -- Relative gap (|target - built| / built) at which a bar is full height, either way.
  FULL_AT_FRACTION = 0.2,
  -- A gap smaller than this (capacity, i.e. people or jobs) counts as met, so a tiny town does not jump on a single
  -- building. Assumed size of one small building; check against real towns in game.
  MET_BELOW_CAPACITY = 5,
  -- Height steps per direction; the css defines one style class per step (town_label.css.lua).
  STEPS = 8,
  -- Pixels per step.
  STEP_PX = 2,
}

-- Signed fraction of full height in [-1, 1]: positive = target above built (wants more), negative = built above target.
function M.fraction(target : integer, built : integer) : number
  local gap = target - built
  if math.abs(gap) < M.MET_BELOW_CAPACITY then return 0 end
  local sign = gap > 0 and 1 or -1
  if built <= 0 then return sign end -- nothing built: any real gap is full
  return sign * math.min(math.abs(gap) / built / M.FULL_AT_FRACTION, 1)
end

-- Signed whole steps in [-STEPS, STEPS]. A gap that is not "met" always shows at least one step.
function M.steps(target : integer, built : integer) : integer
  local f = M.fraction(target, built)
  if f == 0 then return 0 end
  local n = math.max(1, math.floor(math.abs(f) * M.STEPS + 0.5))
  return f > 0 and n or -n
end

-- Steps for each land use (R, C, I order), from per-land-use target and built totals.
function M.allSteps(targets : {integer}, built : {integer}) : {integer}
  local out : {integer} = {}
  for i = 1, #targets do out[i] = M.steps(targets[i], built[i] or 0) end
  return out
end

-- {up, down}: the filled steps above and below the middle line for a signed step count.
function M.split(steps : integer) : {integer}
  if steps > 0 then return { steps, 0 } end
  return { 0, -steps }
end

-- Tooltip text, one line per land use: "R: target 120, built 100, gap +20". With `other` (the gap against the other
-- target, DEBUG_COMPARE) each line ends with " (other +N)".
function M.tooltip(targets : {integer}, built : {integer}, names : {string}, other : {integer}) : string
  local lines : {string} = {}
  for i = 1, #targets do
    local b = built[i] or 0
    local gap = targets[i] - b
    lines[i] = string.format("%s: target %d, built %d, gap %s%d", names[i] or "?", targets[i], b, gap > 0 and "+" or "", gap)
    if other then lines[i] = lines[i] .. string.format(" (other %s%d)", other[i] > 0 and "+" or "", other[i]) end
  end
  return table.concat(lines, "\n")
end

return M
