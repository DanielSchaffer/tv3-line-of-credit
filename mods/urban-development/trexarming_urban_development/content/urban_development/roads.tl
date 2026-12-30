-- PURE: which street segments to ask the town developer about. No engine globals and no module loads.
local M : TownRoads = {}

-- Breadth-first walk from `seeds` along connected segments, up to `maxHops` steps and `maxCount` segments found.
-- `neighbours(id)` lists the segments that share a node with `id`; `usable(id)` says whether a segment may be a
-- target (a locked road or a tunnel is walked through but never a target). Seeds come first, in the given order, then each ring.
function M.collect(seeds : {integer}, neighbours : function(integer) : {integer}, usable : function(integer) : boolean, maxHops : integer, maxCount : integer) : {integer}
  local out : {integer} = {}
  local seen : {integer : boolean} = {}
  local ring : {integer} = {}
  for _, id in ipairs(seeds) do
    if not seen[id] then seen[id] = true; ring[#ring + 1] = id end
  end
  local hop = 0
  while #ring > 0 do
    local nextRing : {integer} = {}
    for _, id in ipairs(ring) do
      if usable(id) then
        if #out >= maxCount then return out end
        out[#out + 1] = id
      end
      if hop < maxHops then
        for _, other in ipairs(neighbours(id)) do
          if not seen[other] then seen[other] = true; nextRing[#nextRing + 1] = other end
        end
      end
    end
    ring = nextRing
    hop = hop + 1
  end
  return out
end

return M
