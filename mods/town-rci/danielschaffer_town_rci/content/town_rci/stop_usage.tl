-- PURE: how much of the time each stop is full, kept as a running share that halves its weight of old readings every
-- `halfLifeMs`. No engine globals and no module loads. A record is `TownStopRecord` (saved in the growth script state).
local M : TownStopUsage = {}

-- Folds one reading (`full`) taken at `nowMs` into the record. The first reading after a stop starts counting becomes
-- the share; later ones weigh by the time since the last (`1 - 0.5 ^ (dt / halfLife)`), so uneven sampling does not matter.
function M.observe(rec : TownStopRecord, nowMs : number, full : boolean, halfLifeMs : number)
  local reading = full and 1 or 0
  if rec.sampledMs == nil then
    rec.share = reading
  else
    local dt = math.max(0, nowMs - rec.sampledMs)
    rec.share = rec.share + (reading - rec.share) * (1 - 0.5 ^ (dt / halfLifeMs))
  end
  rec.sampledMs = nowMs
end

-- The ids of `list`, the oldest `stamp` first (never stamped first), at most `max`.
local function oldest(stops : {integer : TownStopRecord}, list : {integer}, stamp : function(TownStopRecord) : number | nil, max : integer) : {integer}
  table.sort(list, function(a : integer, b : integer) : boolean
    local la, lb = stamp(stops[a]) or -math.huge, stamp(stops[b]) or -math.huge
    if la ~= lb then return la < lb end
    return a < b
  end)
  local out : {integer} = {}
  for i = 1, math.min(max, #list) do out[i] = list[i] end
  return out
end

-- Ids of up to `max` records, the longest unread first (never read first), for the stops that are counted.
function M.pickRead(stops : {integer : TownStopRecord}, max : integer) : {integer}
  local list : {integer} = {}
  for id, rec in pairs(stops) do
    if rec.working then list[#list + 1] = id end
  end
  return oldest(stops, list, function(r : TownStopRecord) : number | nil return r.sampledMs end, max)
end

-- Ids of up to `max` records whose lines were last looked at `refreshMs` or more ago (never looked at first, then the oldest).
function M.pickClassify(stops : {integer : TownStopRecord}, nowMs : number, refreshMs : number, max : integer) : {integer}
  local list : {integer} = {}
  for id, rec in pairs(stops) do
    if rec.classifiedMs == nil or nowMs - rec.classifiedMs >= refreshMs then list[#list + 1] = id end
  end
  return oldest(stops, list, function(r : TownStopRecord) : number | nil return r.classifiedMs end, max)
end

-- TEST CODE (growth-measure): the ids of up to `max` stops that have been read, the highest share of time full first.
function M.fullest(stops : {integer : TownStopRecord}, max : integer) : {integer}
  local list : {integer} = {}
  for id, rec in pairs(stops) do
    if rec.working and rec.sampledMs ~= nil then list[#list + 1] = id end
  end
  table.sort(list, function(a : integer, b : integer) : boolean
    if stops[a].share ~= stops[b].share then return stops[a].share > stops[b].share end
    return a < b
  end)
  local out : {integer} = {}
  for i = 1, math.min(max, #list) do out[i] = list[i] end
  return out
end

-- Records `working` and `room` for a stop. A stop that stops working loses its history, so it starts again if it works again.
function M.classified(rec : TownStopRecord, nowMs : number, working : boolean, room : number)
  rec.classifiedMs = nowMs
  if not working then rec.sampledMs = nil; rec.share = 0 end
  rec.working = working
  rec.room = room
end

return M
