-- PURE: how dense a place may get. A building may only rise to a level when its place has what that level needs; the needs are
-- in NEEDS. Nothing here lowers or removes a building, and nothing changes how much a town wants to build.
-- Types are 1..3 = homes, shops, industry, as in type_steering.tl. No engine globals and no module loads.
local M : TownDensity = {}

-- Every log line about the density rule starts with this.
M.PREFIX = "TDENSITY"

local TYPE_NAMES <const> : {string} = { "homes", "shops", "industry" }
local TOP_LEVEL <const> = 4

-- What a building of each type needs to reach level 2, 3 and 4; level 1 is free.
M.NEEDS = {
  { {}, { "stop" }, { "stop", "shops" }, { "stop", "shops" } },
  { {}, { "stop" }, { "stop", "market" }, { "stop", "market" } },
  { {}, { "freight" }, { "freight", "depot" }, { "freight", "depot" } },
}
-- The order needs are logged in.
M.NEED_NAMES = { "stop", "shops", "market", "freight", "depot" }

-- What a place lacks for an upgrade of any of the buildings in `reach` to its next level (at the top level: to more capacity),
-- in NEED_NAMES order; empty when upgrades are fine. The engine picks which building it upgrades, so all of them count.
-- `has` is asked once per need, and only for needs that matter here.
function M.missing(reach : {TownDensity.Building}, has : function(string) : boolean) : {string}
  local wanted : {string : boolean} = {}
  for _, b in ipairs(reach) do
    for _, need in ipairs(M.NEEDS[b.type][math.min(b.level + 1, TOP_LEVEL)]) do wanted[need] = true end
  end
  local out : {string} = {}
  for _, need in ipairs(M.NEED_NAMES) do
    if wanted[need] and not has(need) then out[#out + 1] = need end
  end
  return out
end

-- Buildings per level, as "L1=3 L2=1 L3=0 L4=0".
function M.levelText(levels : {integer}) : string
  local count : {integer} = { 0, 0, 0, 0 }
  for _, level in ipairs(levels) do count[level] = count[level] + 1 end
  return string.format("L1=%d L2=%d L3=%d L4=%d", count[1], count[2], count[3], count[4])
end

-- The buildings in reach by type, as "homes L1=3 L2=1 L3=0 L4=0, shops ...".
local function reachText(reach : {TownDensity.Building}) : string
  local parts : {string} = {}
  for t = 1, 3 do
    local levels : {integer} = {}
    for _, b in ipairs(reach) do
      if b.type == t then levels[#levels + 1] = b.level end
    end
    if #levels > 0 then parts[#parts + 1] = TYPE_NAMES[t] .. " " .. M.levelText(levels) end
  end
  return #parts > 0 and table.concat(parts, ", ") or "nothing"
end

-- One line per request. `aimed` is the type the request is aimed at, 0 for none.
function M.requestLine(town : string, aimed : integer, x : number, y : number, reach : {TownDensity.Building}, missing : {string}) : string
  return string.format("%s REQUEST %s %s at (%.0f,%.0f): in reach %s; %s", M.PREFIX, town, TYPE_NAMES[aimed] or "any", x, y, reachText(reach),
    #missing == 0 and "upgrades ALLOWED" or "HELD BACK, missing " .. table.concat(missing, "+"))
end

-- One line per town now and then. `missingPerSite` has one list per site; a site that lacks two things counts for both.
function M.townLine(town : string, levels : {integer}, missingPerSite : {{string}}) : string
  local held = 0
  local count : {string : integer} = {}
  for _, missing in ipairs(missingPerSite) do
    if #missing > 0 then held = held + 1 end
    for _, need in ipairs(missing) do count[need] = (count[need] or 0) + 1 end
  end
  local parts : {string} = {}
  for _, need in ipairs(M.NEED_NAMES) do parts[#parts + 1] = string.format("%s=%d", need, count[need] or 0) end
  return string.format("%s TOWN %s: buildings %s; %d of %d sites held back, missing %s", M.PREFIX, town, M.levelText(levels), held, #missingPerSite,
    table.concat(parts, " "))
end

return M
