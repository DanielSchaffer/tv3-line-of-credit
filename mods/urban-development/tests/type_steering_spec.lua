-- Specs for type_steering.tl: which type a call is aimed at and which sites can give it.
local test, eq, ok = T.test, T.eq, T.ok
local steering = ug_require "/urban_development/type_steering.tl"

-- A random source that walks through the given values, then repeats the last.
local function seq(values)
  local i = 0
  return function() i = math.min(i + 1, #values); return values[i] end
end

-- steering.choose with fixed weights per site: returns the chosen sites and whether each was aimed at a type.
local function choose(weights, siteTypes, shortfall, count, rand)
  local picks = steering.choose(siteTypes, shortfall, count, rand, function() return function(i) return weights[i] end end)
  local out, steered = {}, {}
  for k, p in ipairs(picks) do out[k] = p.site; steered[k] = p.steered end
  return out, steered
end

local function near(a, b, msg)
  if math.abs(a - b) > 1e-9 then error((msg or "") .. " expected " .. tostring(b) .. " got " .. tostring(a), 2) end
end

test("steering: a shortfall is relative to the target; at or above target, or without one, it is 0", function()
  local s = steering.shortfalls({ 100, 50, 0 }, { 80, 60, 5 })
  near(s[1], 0.2); eq(s[2], 0); eq(s[3], 0)
  local full = steering.shortfalls({ 100, 100, 100 }, { 0, 50, 100 })
  near(full[1], 1); near(full[2], 0.5); eq(full[3], 0)
end)

test("steering: the nearest building decides a site's type; 0 when the town has no building", function()
  local buildings = { { x = 0, y = 0, type = 1 }, { x = 100, y = 0, type = 2 }, { x = 100, y = 90, type = 3 } }
  local types = steering.nearestTypes({ { x = 10, y = 5 }, { x = 70, y = 10 }, { x = 90, y = 80 } }, buildings)
  eq(types[1], 1); eq(types[2], 2); eq(types[3], 3)
  eq(steering.nearestTypes({ { x = 0, y = 0 } }, {})[1], 0)
end)

test("steering: only sites of the drawn short type are chosen", function()
  local weights = { 1, 1, 1, 1 }
  local siteTypes = { 1, 2, 2, 3 }
  -- only shops are short: both draws land on sites 2 and 3, whatever the random numbers
  for _, r in ipairs({ 0, 0.5, 0.99 }) do
    local out, steered = choose(weights, siteTypes, { 0, 0.4, 0 }, 2, seq({ r }))
    local sorted = { out[1], out[2] }; table.sort(sorted)
    eq(sorted[1], 2); eq(sorted[2], 3)
    ok(steered[1] and steered[2])
  end
end)

test("steering: the type is drawn by shortfall", function()
  local siteTypes = { 1, 2 }
  -- shortfalls 0.2 and 0.6: a draw below 0.25 of the total gives homes, above it shops
  local out = choose({ 1, 1 }, siteTypes, { 0.2, 0.6, 0 }, 1, seq({ 0.1, 0 }))
  eq(out[1], 1)
  out = choose({ 1, 1 }, siteTypes, { 0.2, 0.6, 0 }, 1, seq({ 0.3, 0 }))
  eq(out[1], 2)
end)

test("steering: within the type the site is drawn by its weight", function()
  local out = choose({ 1, 9, 1 }, { 2, 2, 2 }, { 0, 1, 0 }, 1, seq({ 0, 0.5 }))
  eq(out[1], 2)
  out = choose({ 1, 9, 1 }, { 2, 2, 2 }, { 0, 1, 0 }, 1, seq({ 0, 0.05 }))
  eq(out[1], 1)
end)

test("steering: a short type without a site is skipped for another short type", function()
  local out, steered = choose({ 1, 1 }, { 3, 3 }, { 0.9, 0.5, 0.1 }, 1, seq({ 0 }))
  eq(out[1], 1); ok(steered[1])
end)

test("steering: with no site of any short type the call is drawn from all sites, as without steering", function()
  local out, steered = choose({ 1, 1, 1 }, { 1, 1, 0 }, { 0, 0, 0.5 }, 3, seq({ 0 }))
  eq(#out, 3)
  ok(not steered[1] and not steered[2] and not steered[3])
  -- nothing short at all
  out, steered = choose({ 1, 1 }, { 1, 2 }, { 0, 0, 0 }, 2, seq({ 0 }))
  eq(#out, 2); ok(not steered[1])
end)

test("steering: each request steers separately, and sites are never chosen twice", function()
  -- one site of the short type, then it is used up and the next request falls back
  local out, steered = choose({ 1, 1, 1 }, { 2, 1, 1 }, { 0, 1, 0 }, 3, seq({ 0 }))
  eq(#out, 3)
  eq(out[1], 1); ok(steered[1]); ok(not steered[2] and not steered[3])
  local seen = {}
  for _, i in ipairs(out) do ok(not seen[i]); seen[i] = true end
end)

test("steering: fewer sites than requests gives fewer", function()
  eq(#choose({ 1 }, { 1 }, { 1, 0, 0 }, 4, seq({ 0 })), 1)
end)

test("steering: the weights are asked for per call, with the type drawn and the sites that can give it", function()
  local asked = {}
  local picks = steering.choose({ 1, 2, 2, 3 }, { 0, 0.5, 0 }, 2, seq({ 0 }), function(kind, pool)
    asked[#asked + 1] = { kind = kind, pool = #pool }
    return function() return 1 end
  end)
  eq(#picks, 2)
  eq(asked[1].kind, 2); eq(asked[1].pool, 2)
  eq(asked[2].kind, 2); eq(asked[2].pool, 1, "the site already chosen is gone")
  eq(picks[1].type, 2); ok(picks[1].steered)
  local unaimed = steering.choose({ 1 }, { 0, 0, 0 }, 1, seq({ 0 }), function(kind) eq(kind, 0); return function() return 1 end end)
  eq(unaimed[1].type, 0); ok(not unaimed[1].steered)
end)
