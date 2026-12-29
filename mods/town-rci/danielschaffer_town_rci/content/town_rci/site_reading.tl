-- PURE: the arithmetic and line formats of the site-reading test build. No engine globals.
-- Positions are map x/y in metres. Building types are 0/1/2 = homes/shops/industry, as PERSON_CAPACITY.type gives them.

local M : SiteReading = {
  PREFIX = "TSITE",
  TYPES = { "homes", "shops", "industry" },
}

-- Nearest-rank percentiles of a list of values.
function M.stats(values : {number}) : SiteReadingStats
  local sorted : {number} = {}
  local sum = 0.0
  for i, v in ipairs(values) do sorted[i] = v; sum = sum + v end
  table.sort(sorted)
  local n = #sorted
  if n == 0 then return { n = 0, min = 0, p10 = 0, p50 = 0, p90 = 0, max = 0, mean = 0 } end
  local function at(p : number) : number return sorted[math.max(1, math.ceil(p * n))] end
  return { n = n, min = sorted[1], p10 = at(0.1), p50 = at(0.5), p90 = at(0.9), max = sorted[n], mean = sum / n }
end

function M.formatStats(s : SiteReadingStats) : string
  return string.format("n=%d min=%.1f p10=%.1f p50=%.1f p90=%.1f max=%.1f mean=%.1f", s.n, s.min, s.p10, s.p50, s.p90, s.max, s.mean)
end

-- The level the noise or pollution tooltip shows for a value in dB (bounds and step count: emission_config.tl).
function M.overlayLevel(db : number, lower : number, upper : number, steps : integer) : integer
  local scaled = (db - lower) * steps / (upper - lower) - 0.5
  return math.floor(math.max(0, math.min(steps, scaled)) + 0.5)
end

local function near2(ax : number, ay : number, bx : number, by : number, radius : number) : boolean
  return (ax - bx) * (ax - bx) + (ay - by) * (ay - by) <= radius * radius
end

-- Possible building sites: the two points `offset` metres to either side of the middle of each street segment, without
-- the ones that have a building within `clear` metres. At most `max`, evenly taken from the whole list.
function M.sites(segments : {SiteReadingSegment}, buildings : {SiteReadingBuilding}, offset : number, clear : number, max : integer) : {SiteReadingSite}
  local all : {SiteReadingSite} = {}
  for _, s in ipairs(segments) do
    local dx, dy = s.x1 - s.x0, s.y1 - s.y0
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0 then
      for _, side in ipairs({ 1, -1 }) do
        local x = (s.x0 + s.x1) / 2 - side * offset * dy / len
        local y = (s.y0 + s.y1) / 2 + side * offset * dx / len
        local free = true
        for _, b in ipairs(buildings) do
          if near2(x, y, b.x, b.y, clear) then free = false; break end
        end
        if free then all[#all + 1] = { x = x, y = y, edge = s.edge } end
      end
    end
  end
  if #all <= max then return all end
  local out : {SiteReadingSite} = {}
  for i = 1, max do out[i] = all[math.floor((i - 1) * #all / max) + 1] end
  return out
end

-- Count and capacity per type of the buildings within `radius` metres (straight line).
function M.near(buildings : {SiteReadingBuilding}, x : number, y : number, radius : number) : {integer}, {number}
  local count : {integer} = { 0, 0, 0 }
  local capacity : {number} = { 0, 0, 0 }
  for _, b in ipairs(buildings) do
    if near2(x, y, b.x, b.y, radius) then
      count[b.type + 1] = count[b.type + 1] + 1
      capacity[b.type + 1] = capacity[b.type + 1] + b.capacity
    end
  end
  return count, capacity
end

-- The sites to log in detail, by index into a list ordered from quietest to loudest: the `n` quietest, the `n`
-- loudest and `n` spread between them.
function M.pick(total : integer, n : integer) : {integer}
  local seen : {integer : boolean} = {}
  local out : {integer} = {}
  local function add(i : integer)
    if i >= 1 and i <= total and not seen[i] then seen[i] = true; out[#out + 1] = i end
  end
  for i = 1, n do add(i) end
  for i = 1, n do add(math.floor(i * total / (n + 1) + 0.5)) end
  for i = total - n + 1, total do add(i) end
  return out
end

return M
