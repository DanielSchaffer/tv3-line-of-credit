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
  STEP_PX = 3,
  -- Width of a bar cell, in pixels.
  BAR_WIDTH = 20,
  -- How far the middle line sticks out past the bar on each side, in pixels. Built as two stub pieces of exactly this
  -- size beside the bar-wide middle piece, so both sides are the same number whatever the UI scale (no centring).
  LINE_OVERHANG = 3,
  -- Width of the whole middle line, in pixels: BAR_WIDTH + 2 * LINE_OVERHANG.
  LINE_WIDTH = 26,
  -- Thickness of the middle line, in pixels.
  AXIS_PX = 2,
}

-- Signed fraction of full height in [-1, 1]: positive = target above built (wants more), negative = built above target.
function M.fraction(target : integer, built : integer) : number
  local gap = target - built
  if math.abs(gap) < M.MET_BELOW_CAPACITY then return 0 end
  local sign = gap > 0 and 1 or -1
  if built <= 0 then return sign end -- nothing built: any real gap is full
  return sign * math.min(math.abs(gap) / built / M.FULL_AT_FRACTION, 1)
end

-- Signed whole steps in [-STEPS, STEPS], rounded to the nearest step: a gap under half a step (1.25 % of built) shows as
-- met. A gap under MET_BELOW_CAPACITY is met regardless (see fraction).
function M.steps(target : integer, built : integer) : integer
  local f = M.fraction(target, built)
  local n = math.floor(math.abs(f) * M.STEPS + 0.5)
  if n == 0 then return 0 end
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

-- The cells of one column, top to bottom: STEPS cells above the line, the line, STEPS cells below it (2 * STEPS + 1
-- entries). "on" = filled, "off" = empty (same size, transparent), "axis" = the middle line. Every column has the same
-- cells at the same sizes, whatever the value, so the line is at the same height in all of them; only colours change.
function M.cells(steps : integer) : {string}
  local parts = M.split(steps)
  local up, down = parts[1], parts[2]
  local out : {string} = {}
  for i = 1, M.STEPS do out[#out + 1] = (M.STEPS - i + 1) <= up and "on" or "off" end
  out[#out + 1] = "axis"
  for i = 1, M.STEPS do out[#out + 1] = i <= down and "on" or "off" end
  return out
end

-- True when two demand results draw the same: the same bar steps and the same tooltip numbers. Lets the label keep the
-- previous result (and so skip a re-render) when only unseen digits changed. `other` counts, because the tooltip shows it.
function M.sameView(a : TownRciDemand.Result, b : TownRciDemand.Result) : boolean
  if a == nil or b == nil then return a == b end
  local n = #a.target
  if #b.target ~= n then return false end
  for i = 1, n do
    if a.target[i] ~= b.target[i] or (a.built[i] or 0) ~= (b.built[i] or 0) then return false end
    if (a.other ~= nil) ~= (b.other ~= nil) then return false end
    if a.other and a.other[i] ~= b.other[i] then return false end
  end
  return true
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
