-- PURE: the delivery-probe test build's sums and log lines. Each shop reading holds the value of every candidate reading
-- (keyed by name, nil when it could not be read); this module tallies which candidates are non-zero, inside and outside
-- the station catchments, and by distance to the nearest station. No engine globals and no module loads.
local M : DeliveryProbe = {}

M.PREFIX = "TDLV"
M.BUILD = "delivery-probe"

-- Candidate readings per shop, in log order. `events` is counted from OnCalcTicketPrice; the others are engine reads.
M.CANDIDATES = {
  "events", "stored", "consumeFreq", "consumeRating", "consumedPerYear", "deliveredPerYear", "typeDeliveredPerYear",
  "qualityCount", "ruleApplies", "thrownAway",
}

-- Every candidate in CANDIDATES order (read or not), each followed by its "@list" variant when any shop has it.
function M.keys(shops : {DeliveryProbeShop}) : {string}
  local seen : {string : boolean} = {}
  for _, s in ipairs(shops) do
    for k, _ in pairs(s.values) do seen[k] = true end
  end
  local out : {string} = {}
  for _, name in ipairs(M.CANDIDATES) do
    out[#out + 1] = name
    if seen[name .. "@list"] then out[#out + 1] = name .. "@list" end
  end
  return out
end

-- Per key: shops with a non-zero value and shops read, and the sum, inside and outside every catchment.
function M.tally(shops : {DeliveryProbeShop}) : {string : DeliveryProbeTally}
  local out : {string : DeliveryProbeTally} = {}
  for _, key in ipairs(M.keys(shops)) do
    local t : DeliveryProbeTally = { inNonZero = 0, inRead = 0, inSum = 0, outNonZero = 0, outRead = 0, outSum = 0 }
    for _, s in ipairs(shops) do
      local v = s.values[key]
      if v ~= nil then
        if s.inCatchment then
          t.inRead = t.inRead + 1
          t.inSum = t.inSum + v
          if v ~= 0 then t.inNonZero = t.inNonZero + 1 end
        else
          t.outRead = t.outRead + 1
          t.outSum = t.outSum + v
          if v ~= 0 then t.outNonZero = t.outNonZero + 1 end
        end
      end
    end
    out[key] = t
  end
  return out
end

local function num(v : number) : string
  if v == math.floor(v) then return string.format("%d", v) end
  return string.format("%.3g", v)
end

function M.tallyLines(town : integer, shops : {DeliveryProbeShop}) : {string}
  local tallies = M.tally(shops)
  local lines : {string} = {}
  for _, key in ipairs(M.keys(shops)) do
    local t = tallies[key]
    lines[#lines + 1] = string.format("%s CANDIDATE town=%d key=%s nonzero: in catchment %d/%d (sum %s), outside %d/%d (sum %s)",
      M.PREFIX, town, key, t.inNonZero, t.inRead, num(t.inSum), t.outNonZero, t.outRead, num(t.outSum))
  end
  return lines
end

-- One line: which keys were non-zero for any shop, which were read but always zero, and which no shop could read.
function M.resultLine(town : integer, shops : {DeliveryProbeShop}) : string
  local tallies = M.tally(shops)
  local nonzero, zero, unread = {}, {}, {}
  for _, key in ipairs(M.keys(shops)) do
    local t = tallies[key]
    local n = t.inNonZero + t.outNonZero
    if n > 0 then
      nonzero[#nonzero + 1] = string.format("%s(%d shops)", key, n)
    elseif t.inRead + t.outRead > 0 then
      zero[#zero + 1] = key
    else
      unread[#unread + 1] = key
    end
  end
  local function list(t : {string}) : string return #t > 0 and table.concat(t, " ") or "none" end
  return string.format("%s RESULT town=%d non-zero: %s; always zero: %s; never readable: %s", M.PREFIX, town, list(nonzero), list(zero), list(unread))
end

-- For one key, shops by distance to the nearest station that catches shops of the town, in bands of `bandMetres`
-- (the last band takes everything farther): "<from>-<to>m in a/b out c/d sum s" with a = in-catchment shops non-zero.
function M.distanceLine(town : integer, key : string, shops : {DeliveryProbeShop}, bandMetres : integer, bands : integer) : string
  local inN, inT, outN, outT : {integer}, {integer}, {integer}, {integer} = {}, {}, {}, {}
  local sum : {number} = {}
  for i = 1, bands do inN[i], inT[i], outN[i], outT[i], sum[i] = 0, 0, 0, 0, 0 end
  for _, s in ipairs(shops) do
    local v = s.values[key]
    if v ~= nil and s.stationDist >= 0 then
      local b = math.min(bands, math.floor(s.stationDist / bandMetres) + 1)
      sum[b] = sum[b] + v
      if s.inCatchment then
        inT[b] = inT[b] + 1
        if v ~= 0 then inN[b] = inN[b] + 1 end
      else
        outT[b] = outT[b] + 1
        if v ~= 0 then outN[b] = outN[b] + 1 end
      end
    end
  end
  local parts : {string} = {}
  for i = 1, bands do
    if inT[i] + outT[i] > 0 then
      local to = i == bands and "+" or tostring(i * bandMetres)
      parts[#parts + 1] = string.format("%d-%sm in %d/%d out %d/%d sum %s", (i - 1) * bandMetres, to, inN[i], inT[i], outN[i], outT[i], num(sum[i]))
    end
  end
  return string.format("%s DISTANCE town=%d key=%s %s", M.PREFIX, town, key, #parts > 0 and table.concat(parts, "; ") or "no shops")
end

function M.shopLine(town : integer, s : DeliveryProbeShop, keys : {string}) : string
  local parts : {string} = {}
  for _, key in ipairs(keys) do
    local v = s.values[key]
    parts[#parts + 1] = key .. "=" .. (v == nil and "-" or num(v))
  end
  return string.format("%s SHOP town=%d id=%d list=%s at=(%d,%d) level=%d capacity=%d inCatchment=%s stationDist=%d %s",
    M.PREFIX, town, s.id, s.listInfo, s.x, s.y, s.level, s.capacity, s.inCatchment and "yes" or "no", s.stationDist, table.concat(parts, " "))
end

-- The shops to log one by one: the `nNear` in-catchment shops nearest a station, the `nFar` farthest in-catchment ones,
-- the `nOut` outside shops nearest a station, then every shop with `events` above 0, at most `max` in all.
function M.pickSample(shops : {DeliveryProbeShop}, nNear : integer, nFar : integer, nOut : integer, max : integer) : {integer}
  local inside, outside = {}, {}
  for _, s in ipairs(shops) do
    if s.inCatchment then inside[#inside + 1] = s elseif s.stationDist >= 0 then outside[#outside + 1] = s end
  end
  local function byDist(a : DeliveryProbeShop, b : DeliveryProbeShop) : boolean
    if a.stationDist ~= b.stationDist then return a.stationDist < b.stationDist end
    return a.id < b.id
  end
  table.sort(inside, byDist)
  table.sort(outside, byDist)
  local out : {integer} = {}
  local taken : {integer : boolean} = {}
  local function take(s : DeliveryProbeShop)
    if #out < max and not taken[s.id] then taken[s.id] = true; out[#out + 1] = s.id end
  end
  for i = 1, math.min(nNear, #inside) do take(inside[i]) end
  for i = #inside, math.max(1, #inside - nFar + 1), -1 do take(inside[i]) end
  for i = 1, math.min(nOut, #outside) do take(outside[i]) end
  for _, s in ipairs(shops) do
    if (s.values.events or 0) > 0 then take(s) end
  end
  return out
end

return M
