-- PURE: the upgrade-log test build (never merged). Which phase the test is in, what changed in a town's buildings between
-- two weekly readings, and the log lines. No engine globals, no module loads. Building types are the engine's 0/1/2
-- (homes, shops, industry); levels 1..4.
local M : TownUpgradeLog = {}

M.PREFIX = "TUPG"
M.BUILD = "upgrade-log"

-- The test always runs automatically: phase A for a year, phase B for a year, then DONE.

-- "A": towns develop on their own. "B": development off and the mod sends no growth requests. "DONE": after both years;
-- each town is back as it was and nothing more is logged.
function M.phase(elapsedMs : number, yearMs : number) : string
  if elapsedMs < yearMs then return "A" end
  if elapsedMs < 2 * yearMs then return "B" end
  return "DONE"
end

-- Runs `read` for each id on its own, so one that throws costs only itself. Returns the results by id and how many ids
-- were skipped (the call threw, or gave nil).
function M.readEach(ids : {integer}, read : function(id : integer) : any) : {integer : any}, integer
  local out : {integer : any} = {}
  local skipped = 0
  for _, id in ipairs(ids) do
    local ok, value = pcall(read, id)
    if ok and value ~= nil then out[id] = value else skipped = skipped + 1 end
  end
  return out, skipped
end

-- The development switches a phase wants, by town (true = switch on): phase A, at its start, turns it on wherever it is
-- off; phase B turns it off wherever it is on; DONE, at its start, puts each town back as it was before the test (towns
-- without a recorded original are left alone).
function M.developmentChanges(phase : string, changed : boolean, current : {integer : boolean}, original : {integer : boolean}) : {integer : boolean}
  local out : {integer : boolean} = {}
  for town, active in pairs(current) do
    if phase == "A" and changed and not active then
      out[town] = true
    elseif phase == "B" and active then
      out[town] = false
    elseif phase == "DONE" and changed and original[town] ~= nil and original[town] ~= active then
      out[town] = original[town]
    end
  end
  return out
end

local function same(a : UpgradeBuilding, b : UpgradeBuilding) : boolean
  return a.type == b.type and a.level == b.level and a.capacity == b.capacity
end

-- What changed from `before` to `after` (both by building id), by id: a building that is new, one that is gone, and one
-- whose level, capacity or type changed (`kind` joins what changed, e.g. "level+capacity").
function M.diff(before : {integer : UpgradeBuilding}, after : {integer : UpgradeBuilding}) : {UpgradeChange}
  local out : {UpgradeChange} = {}
  for id, now in pairs(after) do
    local was = before[id]
    if was == nil then
      out[#out + 1] = { id = id, kind = "new", now = now }
    elseif not same(was, now) then
      local what : {string} = {}
      if was.level ~= now.level then what[#what + 1] = "level" end
      if was.capacity ~= now.capacity then what[#what + 1] = "capacity" end
      if was.type ~= now.type then what[#what + 1] = "type" end
      out[#out + 1] = { id = id, kind = table.concat(what, "+"), was = was, now = now }
    end
  end
  for id, was in pairs(before) do
    if after[id] == nil then out[#out + 1] = { id = id, kind = "removed", was = was } end
  end
  table.sort(out, function(a : UpgradeChange, b : UpgradeChange) : boolean return a.id < b.id end)
  return out
end

function M.buildingLine(town : integer, id : integer, b : UpgradeBuilding) : string
  return string.format("%s BUILDING town=%d id=%d type=%d level=%d capacity=%d dist=%dm at=(%d,%d)",
    M.PREFIX, town, id, b.type, b.level, b.capacity, b.dist, b.x, b.y)
end

function M.changeLine(town : integer, c : UpgradeChange) : string
  local b = c.now or c.was
  local detail = ""
  if c.kind == "new" then
    detail = string.format("type=%d level=%d capacity=%d", b.type, b.level, b.capacity)
  elseif c.kind == "removed" then
    detail = string.format("type=%d level=%d capacity=%d (last seen)", b.type, b.level, b.capacity)
  else
    detail = string.format("type=%s level=%s capacity=%s",
      c.was.type == c.now.type and tostring(c.now.type) or (c.was.type .. ">" .. c.now.type),
      c.was.level == c.now.level and tostring(c.now.level) or (c.was.level .. ">" .. c.now.level),
      c.was.capacity == c.now.capacity and tostring(c.now.capacity) or (c.was.capacity .. ">" .. c.now.capacity))
  end
  return string.format("%s CHANGE town=%d id=%d %s %s dist=%dm at=(%d,%d)", M.PREFIX, town, c.id, c.kind, detail, b.dist, b.x, b.y)
end

-- Buildings per distance band from the town centre (width `width` metres, the last band open-ended), as
-- "0-100m n=12 L1=3 L2=6 L3=3 L4=0 avg=2.00; ..." (empty bands left out), for the level-by-distance question.
function M.bands(list : {UpgradeBuilding}, width : integer, count : integer) : string
  local n : {integer} = {}
  local sum : {integer} = {}
  local levels : {{integer}} = {}
  for i = 1, count do n[i] = 0; sum[i] = 0; levels[i] = { 0, 0, 0, 0 } end
  for _, b in ipairs(list) do
    local i = math.min(count, math.floor(b.dist / width) + 1)
    n[i] = n[i] + 1
    sum[i] = sum[i] + b.level
    if b.level >= 1 and b.level <= 4 then levels[i][b.level] = levels[i][b.level] + 1 end
  end
  local parts : {string} = {}
  for i = 1, count do
    if n[i] > 0 then
      local label = i == count and string.format("%d+m", (i - 1) * width) or string.format("%d-%dm", (i - 1) * width, i * width)
      parts[#parts + 1] = string.format("%s n=%d L1=%d L2=%d L3=%d L4=%d avg=%.2f", label, n[i], levels[i][1], levels[i][2], levels[i][3], levels[i][4], sum[i] / n[i])
    end
  end
  return table.concat(parts, "; ")
end

return M
