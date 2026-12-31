-- PURE: which type of building a call is aimed at, and which sites can give it. No engine globals and no module loads.
-- makeTownDevelopAtCmd gives a new building the type of the building nearest to the requested point, whatever the town is short
-- of, so a type is steered by where the call is sent. Types are indexed 1..3 = homes, shops, industry (the engine's
-- PERSON_CAPACITY.type is 0..2; the caller adds 1).
local M : TownTypeSteering = {}

-- How far each type is below its target, relative to that target (0 for a type at or above it, or without a target).
function M.shortfalls(target : {number}, built : {number}) : {number}
  local out : {number} = {}
  for i = 1, 3 do
    local t = target[i] or 0
    out[i] = t > 0 and math.max(0, (t - (built[i] or 0)) / t) or 0
  end
  return out
end

-- The type (1..3) of the building nearest to each point; 0 when there is no building. Brute force: points x buildings distances.
function M.nearestTypes(points : {Vec2f}, buildings : {TownBuildingSite}) : {integer}
  local out : {integer} = {}
  for i, p in ipairs(points) do
    local best, bestType = math.huge, 0
    local x, y = p.x, p.y   -- read once: a Vec2f field is read from the engine's object each time
    for _, b in ipairs(buildings) do
      local dx, dy = b.x - x, b.y - y
      local d = dx * dx + dy * dy
      if d < best then best, bestType = d, b.type end
    end
    out[i] = bestType
  end
  return out
end

-- Index of one item drawn by weight (`rand()` gives 0 up to but not including 1); nil when `items` is empty.
local function drawOne(items : {integer}, weight : function(integer) : number, rand : function() : number) : integer
  local total : number = 0
  for _, i in ipairs(items) do total = total + weight(i) end
  local at = rand() * total
  for _, i in ipairs(items) do
    at = at - weight(i)
    if at < 0 then return i end
  end
  return items[#items]
end

-- `count` different sites. Each: a type is drawn by shortfall among the short types that still have a site (`siteTypes[i]`
-- is the type of the building nearest to site i), then a site of that type by weight. `weigh(type, pool)` gives the weight
-- function of the sites in `pool` for that type (the caller draws a sub-type there); the type is 0 when no short type has a
-- site left and the site is drawn from all that are left, as without steering. Returns the picks in order. `enough`, if given, is
-- called with each pick and stops the drawing when it returns true.
function M.choose(siteTypes : {integer}, shortfall : {number}, count : integer, rand : function() : number, weigh : (function(integer, {integer}) : (function(integer) : number)), enough? : function(TownPick) : boolean) : {TownPick}
  local left : {integer} = {}
  for i = 1, #siteTypes do left[i] = i end
  local out : {TownPick} = {}
  while #out < count and #left > 0 do
    local ofType : {{integer}} = { {}, {}, {} }
    for _, i in ipairs(left) do
      local t = siteTypes[i]
      if ofType[t] then table.insert(ofType[t], i) end
    end
    local types : {integer} = {}
    for t = 1, 3 do
      if shortfall[t] > 0 and #ofType[t] > 0 then types[#types + 1] = t end
    end
    local pool, kind = left, 0
    if #types > 0 then
      kind = drawOne(types, function(k : integer) : number return shortfall[k] end, rand)
      pool = ofType[kind]
    end
    local site = drawOne(pool, weigh(kind, pool), rand)
    out[#out + 1] = { site = site, type = kind, steered = kind > 0 }
    if enough ~= nil and enough(out[#out]) then break end
    for k, i in ipairs(left) do
      if i == site then table.remove(left, k); break end
    end
  end
  return out
end

return M
