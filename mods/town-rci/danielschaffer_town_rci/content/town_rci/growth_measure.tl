-- PURE: the numbers behind the TGMEAS log lines (how vanilla towns grow). No engine globals and no module loads.
-- Buildings are compared by entity id between two samples; a building that was replaced gets a new id, so a
-- removed id and an added id that share a parcel (or, failing that, sit within `tolerance` metres) are one plot.
local M : TownMeasureLogic = {}

M.PREFIX = "TGMEAS"

function M.distance(b : TownMeasureBuilding, cx : number, cy : number) : number
  local dx, dy = b.x - cx, b.y - cy
  return math.sqrt(dx * dx + dy * dy)
end

-- n, min, median (mean of the middle two for an even n) and max. n = 0 gives zeros.
function M.stats(values : {number}) : TownMeasureStats
  local n = #values
  if n == 0 then return { n = 0, min = 0, median = 0, max = 0 } end
  local sorted : {number} = {}
  for i = 1, n do sorted[i] = values[i] end
  table.sort(sorted)
  local half = math.floor(n / 2)
  local median = n % 2 == 1 and sorted[half + 1] or (sorted[half] + sorted[half + 1]) / 2
  return { n = n, min = sorted[1], median = median, max = sorted[n] }
end

function M.countWithin(values : {number}, radius : number) : integer
  local count = 0
  for _, v in ipairs(values) do
    if v <= radius then count = count + 1 end
  end
  return count
end

local function sortedById(set : {integer : TownMeasureBuilding}) : {TownMeasureBuilding}
  local list : {TownMeasureBuilding} = {}
  for _, b in pairs(set) do list[#list + 1] = b end
  table.sort(list, function(a : TownMeasureBuilding, b : TownMeasureBuilding) : boolean return a.id < b.id end)
  return list
end

local function addCapacity(into : {number}, b : TownMeasureBuilding, sign : number)
  if b.landUse >= 1 and b.landUse <= 3 then into[b.landUse] = into[b.landUse] + sign * b.capacity end
end

-- What changed between two samples of one town (`cx`, `cy` is its centre). Each removed id is matched to at most one
-- added id: first by a shared parcel, then the nearest unmatched one within `tolerance` metres.
function M.compare(prev : {integer : TownMeasureBuilding}, cur : {integer : TownMeasureBuilding}, cx : number, cy : number, tolerance : number) : TownMeasureChange
  local addedList : {TownMeasureBuilding} = {}
  for _, b in ipairs(sortedById(cur)) do
    if prev[b.id] == nil then addedList[#addedList + 1] = b end
  end
  local removedList : {TownMeasureBuilding} = {}
  for _, b in ipairs(sortedById(prev)) do
    if cur[b.id] == nil then removedList[#removedList + 1] = b end
  end

  local byParcel : {integer : TownMeasureBuilding} = {}
  for _, r in ipairs(removedList) do
    for _, p in ipairs(r.parcels or {}) do
      if byParcel[p] == nil then byParcel[p] = r end
    end
  end

  local change : TownMeasureChange = {
    added = #addedList, removed = #removedList, replaced = 0, fresh = 0,
    freshCapacity = { 0, 0, 0 }, replacedGain = { 0, 0, 0 }, lostCapacity = { 0, 0, 0 },
    unreadable = 0, levels = { 0, 0, 0, 0 }, recovered = 0, recoveredCapacity = { 0, 0, 0 },
  }
  local matched : {integer : boolean} = {}
  local addedDistances : {number} = {}
  local freshDistances : {number} = {}

  for _, a in ipairs(addedList) do
    local old : TownMeasureBuilding = nil
    for _, p in ipairs(a.parcels or {}) do
      local r = byParcel[p]
      if r ~= nil and not matched[r.id] then old = r; break end
    end
    if old == nil then
      local best = tolerance
      for _, r in ipairs(removedList) do
        if not matched[r.id] then
          local d = math.sqrt((r.x - a.x) ^ 2 + (r.y - a.y) ^ 2)
          if d <= best then best = d; old = r end
        end
      end
    end
    if a.landUse < 1 or a.landUse > 3 then change.unreadable = change.unreadable + 1 end
    if a.level >= 1 and a.level <= 4 then change.levels[a.level] = change.levels[a.level] + 1 end
    local dist = M.distance(a, cx, cy)
    addedDistances[#addedDistances + 1] = dist
    if old ~= nil then
      matched[old.id] = true
      change.replaced = change.replaced + 1
      addCapacity(change.replacedGain, a, 1)
      addCapacity(change.replacedGain, old, -1)
    else
      change.fresh = change.fresh + 1
      addCapacity(change.freshCapacity, a, 1)
      freshDistances[#freshDistances + 1] = dist
    end
  end
  for _, r in ipairs(removedList) do
    if not matched[r.id] then addCapacity(change.lostCapacity, r, 1) end
  end
  change.addedDist = M.stats(addedDistances)
  change.freshDist = M.stats(freshDistances)
  return change
end

function M.allDistances(cur : {integer : TownMeasureBuilding}, cx : number, cy : number) : TownMeasureStats
  local values : {number} = {}
  for _, b in pairs(cur) do values[#values + 1] = M.distance(b, cx, cy) end
  return M.stats(values)
end

local function triple(v : {number}) : string
  return string.format("%d/%d/%d", math.floor((v[1] or 0) + 0.5), math.floor((v[2] or 0) + 0.5), math.floor((v[3] or 0) + 0.5))
end

local function signedTriple(v : {number}) : string
  return string.format("%+d/%+d/%+d", math.floor((v[1] or 0) + 0.5), math.floor((v[2] or 0) + 0.5), math.floor((v[3] or 0) + 0.5))
end

local function decimals(v : {number}) : string
  return string.format("%.3f/%.3f/%.3f", v[1] or 0, v[2] or 0, v[3] or 0)
end

local function distText(s : TownMeasureStats) : string
  if s == nil or s.n == 0 then return "-" end
  return string.format("%d/%d/%d", math.floor(s.min + 0.5), math.floor(s.median + 0.5), math.floor(s.max + 0.5))
end

-- One line per town and sample, `key=value` pairs separated by spaces; the town name is quoted. The first sample of
-- a town (no `change`) is the baseline: it carries `base=1` and no change fields. Lengths are metres.
function M.line(s : TownMeasureSample) : string
  local parts : {string} = {
    string.format("%s %s town=%q day=%.1f opt=%s", M.PREFIX, s.date, s.name, s.day, s.option),
    string.format("level=%d xp=%d factor=%.3f dev=%d", s.level, s.xp, s.factor, s.developmentActive and 1 or 0),
    string.format("target(RCI)=%s built(RCI)=%s engine-target(RCI)=%s", triple(s.target), triple(s.built), triple(s.engineTarget)),
    string.format("initial(RCI)=%s sizes(RCI)=%s buildings=%d", triple(s.initial), decimals(s.sizes), s.buildings),
  }
  if s.controlled then
    parts[#parts + 1] = string.format("ctl=1 mod-target(RCI)=%s taken-initial(RCI)=%s", triple(s.modTarget or {}), triple(s.takenInitial or {}))
  else
    parts[#parts + 1] = "ctl=0"
  end
  if s.streets ~= nil and s.radii ~= nil then
    parts[#parts + 1] = string.format("streets(r%d/r%d)=%d/%d", s.radii[1], s.radii[2], s.streets[1], s.streets[2])
  end
  local c = s.change
  if c == nil then
    parts[#parts + 1] = "base=1"
  else
    parts[#parts + 1] = string.format("since=%.1fd added=%d removed=%d replaced=%d fresh=%d", s.sinceDays, c.added, c.removed, c.replaced, c.fresh)
    parts[#parts + 1] = string.format("fresh-cap(RCI)=%s replaced-gain(RCI)=%s lost-cap(RCI)=%s nocap=%d",
      triple(c.freshCapacity), signedTriple(c.replacedGain), triple(c.lostCapacity), c.unreadable)
    parts[#parts + 1] = string.format("recap=%d recap-cap(RCI)=%s", c.recovered or 0, triple(c.recoveredCapacity or {}))
    parts[#parts + 1] = string.format("added-levels=%d/%d/%d/%d", c.levels[1], c.levels[2], c.levels[3], c.levels[4])
    parts[#parts + 1] = string.format("added-dist(min/med/max)=%s fresh-dist=%s", distText(c.addedDist), distText(c.freshDist))
  end
  parts[#parts + 1] = string.format("all-dist(min/med/max)=%s", distText(s.allDist))
  return table.concat(parts, " ")
end

-- One line for a moment in a town's life, `TGMEAS <date> TRACE <label> ...`. `live-target` is initial x sizeFactors.
function M.traceLine(t : TownTraceSample) : string
  local live : {number} = {}
  for i = 1, 3 do live[i] = (t.initial[i] or 0) * (t.sizes[i] or 0) end
  local parts : {string} = {
    string.format("%s %s TRACE %s town=%q day=%.1f opt=%s dev=%d level=%d", M.PREFIX, t.date, t.label, t.name, t.day, t.option, t.developmentActive and 1 or 0, t.level),
    string.format("initial(RCI)=%s sizes(RCI)=%s live-target(RCI)=%s", triple(t.initial), decimals(t.sizes), triple(live)),
    string.format("engine-target(RCI)=%s built(RCI)=%s buildings=%d", triple(t.engineTarget), triple(t.built), t.buildings),
  }
  if t.modTarget ~= nil then
    parts[#parts + 1] = string.format("mod-target(RCI)=%s taken-initial(RCI)=%s", triple(t.modTarget), triple(t.takenInitial or {}))
  end
  return table.concat(parts, " ")
end

function M.problem(text : string) : string
  return string.format("%s PROBLEM %s", M.PREFIX, text)
end

return M
