-- PURE: the density test (throwaway build, never merged): can the mod hold back upgrades in one half of a town and allow
-- them in the other? Picks the request spots, compares building readings, and writes the summary. No engine globals and
-- no module loads. Types are 1..3 = homes, shops, industry.
local M : TownDensityTest = {}

M.PREFIX = "TDENS"

local TYPES <const> : {string} = { "homes", "shops", "industry" }
local COUNT_RADIUS <const> = 100   -- metres around a spot in which buildings are counted
local OPEN_RADIUS <const> = 40     -- earlier upgrades landed 11 to 39 m from the request
local FULL_AT_LEAST <const> = 20   -- buildings within COUNT_RADIUS: the middle of a district
local EDGE_AT_MOST <const> = 6     -- ... and the edge of one
local SPACING <const> = 80         -- least distance between two spots

local function distance(ax : number, ay : number, bx : number, by : number) : number
  return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end

function M.typeName(t : integer) : string
  return TYPES[t] or "?"
end

-- The x that has as many buildings to its west as to its east.
function M.middle(buildings : {integer : DensityBuilding}) : number
  local xs : {number} = {}
  for _, b in pairs(buildings) do xs[#xs + 1] = b.x end
  table.sort(xs)
  return xs[math.floor(#xs / 2) + 1]
end

function M.halfOf(x : number, lineX : number) : string
  return x < lineX and "west" or "east"
end

-- Request spots, each at a building: up to `perGroup` in each half for every type and for full and edge places, and the
-- same number in both halves. A spot always has a building below level 3 within OPEN_RADIUS (itself or a neighbour), as
-- level 3 often cannot go up. Ordered so that the halves take turns.
function M.pickSpots(buildings : {integer : DensityBuilding}, lineX : number, perGroup : integer) : {DensitySpot}
  local ids : {integer} = {}
  for id, _ in pairs(buildings) do ids[#ids + 1] = id end
  table.sort(ids)
  local groups : {string : {DensitySpot}} = {}
  for _, id in ipairs(ids) do
    local b = buildings[id]
    local near, open = 0, 0
    for _, o in pairs(buildings) do
      local d = distance(b.x, b.y, o.x, o.y)
      if d <= COUNT_RADIUS then near = near + 1 end
      if d <= OPEN_RADIUS and o.level < 3 then open = open + 1 end
    end
    local place = near >= FULL_AT_LEAST and "full" or near <= EDGE_AT_MOST and "edge" or nil
    if place ~= nil and open > 0 then
      local half = M.halfOf(b.x, lineX)
      local key = place .. b.type .. half
      groups[key] = groups[key] or {}
      table.insert(groups[key], { x = b.x, y = b.y, type = b.type, place = place, half = half, near = near, open = open })
    end
  end

  local taken : {DensitySpot} = {}
  local function choose(key : string, most : integer, edge : boolean) : {DensitySpot}
    local list = groups[key] or {}
    table.sort(list, function(a : DensitySpot, b : DensitySpot) : boolean
      if a.near ~= b.near then return (a.near < b.near) == edge end
      if a.x ~= b.x then return a.x < b.x end
      return a.y < b.y
    end)
    local out : {DensitySpot} = {}
    for _, spot in ipairs(list) do
      if #out >= most then break end
      local free = true
      for _, t in ipairs(taken) do
        if distance(spot.x, spot.y, t.x, t.y) < SPACING then free = false; break end
      end
      if free then out[#out + 1] = spot; taken[#taken + 1] = spot end
    end
    return out
  end

  local pairsOfSpots : {{DensitySpot}} = {}
  for _, place in ipairs({ "full", "edge" }) do
    for t = 1, 3 do
      local west = choose(place .. t .. "west", perGroup, place == "edge")
      local east = choose(place .. t .. "east", perGroup, place == "edge")
      for i = 1, math.min(#west, #east) do pairsOfSpots[#pairsOfSpots + 1] = { west[i], east[i] } end
    end
  end
  local out : {DensitySpot} = {}
  for _, pair in ipairs(pairsOfSpots) do
    out[#out + 1] = pair[1]
    out[#out + 1] = pair[2]
  end
  return out
end

-- What changed between two readings, by id. `kind` is new, removed, level-up, level-down, capacity-up or capacity-down
-- (a level change is not also listed as a capacity change).
function M.diff(before : {integer : DensityBuilding}, after : {integer : DensityBuilding}, spot : DensitySpot, lineX : number) : {DensityChange}
  local out : {DensityChange} = {}
  local function add(id : integer, kind : string, was : DensityBuilding, now : DensityBuilding)
    local b = now or was
    local half = M.halfOf(b.x, lineX)
    out[#out + 1] = {
      id = id, kind = kind, type = b.type, half = half, crossed = half ~= spot.half, dist = distance(b.x, b.y, spot.x, spot.y),
      levelWas = was and was.level or 0, level = now and now.level or 0,
      capacityWas = was and was.capacity or 0, capacity = now and now.capacity or 0,
    }
  end
  for id, now in pairs(after) do
    local was = before[id]
    if was == nil then add(id, "new", nil, now)
    elseif now.level ~= was.level then add(id, now.level > was.level and "level-up" or "level-down", was, now)
    elseif now.capacity ~= was.capacity then add(id, now.capacity > was.capacity and "capacity-up" or "capacity-down", was, now) end
  end
  for id, was in pairs(before) do
    if after[id] == nil then add(id, "removed", was, nil) end
  end
  table.sort(out, function(a : DensityChange, b : DensityChange) : boolean return a.id < b.id end)
  return out
end

function M.changeText(c : DensityChange) : string
  return string.format("%s id=%d type=%s level=%d>%d capacity=%d>%d half=%s crossed=%s dist=%.0fm",
    c.kind, c.id, M.typeName(c.type), c.levelWas, c.level, c.capacityWas, c.capacity, c.half, c.crossed and "yes" or "no", c.dist)
end

local function spread(d : {number}) : string
  if #d == 0 then return "none" end
  table.sort(d)
  return string.format("n=%d min=%.0fm median=%.0fm p90=%.0fm max=%.0fm", #d, d[1], d[math.ceil(#d / 2)], d[math.ceil(#d * 0.9)], d[#d])
end

-- The answers: per setting of upgradeBuildings and kind of place, what the requests did; then the distances.
function M.summary(results : {DensityResult}) : {string}
  local out : {string} = {}
  for _, upgrades in ipairs({ false, true }) do
    local up : {number} = {}
    local new : {number} = {}
    local crossed = 0
    for _, place in ipairs({ "full", "edge" }) do
      for t = 1, 3 do
        local n, nothing = 0, 0
        local count : {string : integer} = {}
        local dense = 0
        for _, r in ipairs(results) do
          if r.upgrades == upgrades and r.place == place and r.type == t then
            n = n + 1
            if #r.changes == 0 then nothing = nothing + 1 end
            for _, c in ipairs(r.changes) do
              count[c.kind] = (count[c.kind] or 0) + 1
              if c.kind == "new" then
                new[#new + 1] = c.dist
                if c.level > 1 then dense = dense + 1 end
              elseif c.kind == "level-up" or c.kind == "capacity-up" then
                up[#up + 1] = c.dist
                if c.crossed then crossed = crossed + 1 end
              end
            end
          end
        end
        if n > 0 then
          out[#out + 1] = string.format("SUMMARY Q1 upgrades=%s place=%s type=%s requests=%d nothing=%d new=%d newAboveLevel1=%d level-up=%d capacity-up=%d down=%d removed=%d",
            tostring(upgrades), place, M.typeName(t), n, nothing, count["new"] or 0, dense, count["level-up"] or 0,
            count["capacity-up"] or 0, (count["level-down"] or 0) + (count["capacity-down"] or 0), count["removed"] or 0)
        end
      end
    end
    out[#out + 1] = string.format("SUMMARY %s upgrades=%s raised a level or capacity: %s; in the other half: %d | new buildings: %s",
      upgrades and "Q2" or "Q1", tostring(upgrades), spread(up), crossed, spread(new))
  end
  return out
end

-- Buildings, capacity and levels of one half.
function M.halfText(buildings : {integer : DensityBuilding}, lineX : number, half : string) : string
  local n, capacity = 0, 0
  local levels : {integer} = { 0, 0, 0, 0 }
  for _, b in pairs(buildings) do
    if M.halfOf(b.x, lineX) == half then
      n = n + 1
      capacity = capacity + b.capacity
      levels[b.level] = levels[b.level] + 1
    end
  end
  return string.format("half=%s buildings=%d capacity=%d L1=%d L2=%d L3=%d L4=%d", half, n, capacity, levels[1], levels[2], levels[3], levels[4])
end

return M
