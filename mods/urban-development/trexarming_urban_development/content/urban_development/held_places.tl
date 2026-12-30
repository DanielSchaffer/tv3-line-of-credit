-- PURE: the places of a town that the density rule holds back (density.tl), as kept in the growth script state for the list
-- in held_places_window.script.tl. A town's places are one string, "x,y,type,need+need;...", because the whole state is
-- copied on every read and write and a town can have over a hundred places. No engine globals and no module loads.
local M : TownHeldPlaces = {}

-- Places that lack nothing are left out.
function M.encode(places : {TownHeldPlaces.Place}) : string
  local parts : {string} = {}
  for _, p in ipairs(places) do
    if #p.missing > 0 then parts[#parts + 1] = string.format("%.0f,%.0f,%d,%s", p.x, p.y, p.type, table.concat(p.missing, "+")) end
  end
  return table.concat(parts, ";")
end

function M.decode(text : string) : {TownHeldPlaces.Place}
  local out : {TownHeldPlaces.Place} = {}
  for x, y, kind, needs in (text or ""):gmatch("([^,;]+),([^,;]+),(%d+),([^,;]+)") do
    local missing : {string} = {}
    for need in needs:gmatch("[^+]+") do missing[#missing + 1] = need end
    out[#out + 1] = { x = tonumber(x), y = tonumber(y), type = math.floor(tonumber(kind)), missing = missing }
  end
  return out
end

-- `text` after `places` were looked at again: each replaces what was known at its spot, and is dropped when it lacks nothing.
function M.update(text : string, places : {TownHeldPlaces.Place}) : string
  local function spot(p : TownHeldPlaces.Place) : string return string.format("%.0f,%.0f", p.x, p.y) end
  local latest : {string : TownHeldPlaces.Place} = {}
  for _, p in ipairs(places) do latest[spot(p)] = p end
  local out : {TownHeldPlaces.Place} = {}
  for _, p in ipairs(M.decode(text)) do
    if latest[spot(p)] == nil then out[#out + 1] = p end
  end
  for _, p in pairs(latest) do out[#out + 1] = p end
  return M.encode(out)
end

-- The places that lack `need` (every place for ""), those that lack the fewest things first: with "stop", the places a stop
-- alone would free come first.
function M.lacking(places : {TownHeldPlaces.Place}, need : string) : {TownHeldPlaces.Place}
  local out : {TownHeldPlaces.Place} = {}
  for _, p in ipairs(places) do
    local found = need == ""
    for _, m in ipairs(p.missing) do found = found or m == need end
    if found then out[#out + 1] = p end
  end
  table.sort(out, function(a : TownHeldPlaces.Place, b : TownHeldPlaces.Place) : boolean
    if #a.missing ~= #b.missing then return #a.missing < #b.missing end
    if a.x ~= b.x then return a.x < b.x end
    return a.y < b.y
  end)
  return out
end

return M
