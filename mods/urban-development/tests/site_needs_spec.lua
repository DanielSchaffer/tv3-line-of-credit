-- Specs for site_needs.tl: the sub-type list, shares by town size, the factors per want and the odds that follow.
local test, eq, ok = T.test, T.eq, T.ok
local needs = ug_require "/urban_development/site_needs.tl"
local config = ug_require "/urban_development/growth_config.tl"

local function near(a, b, tol, msg)
  if math.abs(a - b) > (tol or 1e-9) then error((msg or "") .. " expected " .. tostring(b) .. " got " .. tostring(a), 2) end
end

local function sub(name)
  for _, t in ipairs(config.SUB_TYPES) do if t.name == name then return t end end
  error("no sub-type " .. name)
end

local PARAMS = { roadBonus = config.ROAD_BONUS, shopsFull = config.NEAR_SHOPS_FULL, homesFull = config.NEAR_HOMES_FULL, noiseSensitivity = 1, noiseCap = config.NOISE_CAP }
local function params(extra)
  local p = {}
  for k, v in pairs(PARAMS) do p[k] = v end
  for k, v in pairs(extra or {}) do p[k] = v end
  return p
end
-- A site at the centre with nothing read, so every factor is neutral unless the test sets a value.
local function site(extra)
  local v = { closeness = 1, stop = 0, road = 0, fastRoad = 0 }
  for k, x in pairs(extra or {}) do v[k] = x end
  return v
end

test("needs: each type has its sub-types, shares add up to 1 in every town size, and the list is the only place they are defined", function()
  local kinds = { 0, 0, 0 }
  for _, t in ipairs(config.SUB_TYPES) do kinds[t.type] = kinds[t.type] + 1 end
  eq(kinds[1], 2); eq(kinds[2], 2); eq(kinds[3], 1)
  for kind = 1, 3 do
    for _, buildings in ipairs({ 0, 300, 5000 }) do
      local total = 0
      for _, t in ipairs(config.SUB_TYPES) do
        if t.type == kind then total = total + needs.share(t, buildings, config.TOWN_SMALL_BUILDINGS, config.TOWN_LARGE_BUILDINGS) end
      end
      near(total, 1, 1e-9, "type " .. kind .. " at " .. buildings .. " buildings")
    end
  end
end)

test("needs: city homes and centre shops are a third of their type in the smallest towns and two thirds in the largest", function()
  local small, large = config.TOWN_SMALL_BUILDINGS, config.TOWN_LARGE_BUILDINGS
  for _, name in ipairs({ "city homes", "centre shops" }) do
    near(needs.share(sub(name), 0, small, large), 1 / 3)
    near(needs.share(sub(name), small, small, large), 1 / 3)
    near(needs.share(sub(name), large, small, large), 2 / 3)
    near(needs.share(sub(name), 100000, small, large), 2 / 3)
    near(needs.share(sub(name), (small + large) / 2, small, large), 0.5)
  end
end)

test("needs: a sub-type is drawn by its share, only among the sub-types of that type", function()
  local small, large = config.TOWN_SMALL_BUILDINGS, config.TOWN_LARGE_BUILDINGS
  -- smallest town: city homes 1/3, quiet homes 2/3
  eq(needs.drawSubType(config.SUB_TYPES, 1, 0, small, large, function() return 0.1 end).name, "city homes")
  eq(needs.drawSubType(config.SUB_TYPES, 1, 0, small, large, function() return 0.5 end).name, "quiet homes")
  -- largest: the other way round
  eq(needs.drawSubType(config.SUB_TYPES, 1, 5000, small, large, function() return 0.5 end).name, "city homes")
  eq(needs.drawSubType(config.SUB_TYPES, 1, 5000, small, large, function() return 0.9 end).name, "quiet homes")
  eq(needs.drawSubType(config.SUB_TYPES, 2, 0, small, large, function() return 0.1 end).name, "centre shops")
  eq(needs.drawSubType(config.SUB_TYPES, 3, 0, small, large, function() return 0.99 end).name, "industry")
  math.randomseed(4)
  local city = 0
  for _ = 1, 6000 do
    if needs.drawSubType(config.SUB_TYPES, 1, 5000, small, large, math.random).name == "city homes" then city = city + 1 end
  end
  ok(city > 3800 and city < 4200, "two thirds of 6000 in the largest towns: " .. city)
end)

test("needs: with no wants read, the odds are the pull to the centre times roads, and no factor is ever 0", function()
  for _, t in ipairs(config.SUB_TYPES) do
    local f = needs.factors(t, site({ closeness = 0.25 }), params())
    near(f.pull, 0.25 ^ t.pull, 1e-9, t.name)
    eq(f.stop, 1); eq(f.shops, 1); eq(f.homes, 1); eq(f.quiet, 1); eq(f.supply, 1); eq(f.road, 1)
    ok(needs.odds(t, site({ closeness = 1e-6, stop = -1 }), params()) > 0, t.name .. " rules nothing out")
  end
end)

test("needs: pull to the centre is as before for city homes and centre shops, half for quiet homes, none for neighbourhood shops, a quarter for industry", function()
  local c = 0.4
  near(needs.odds(sub("city homes"), site({ closeness = c }), params()), c)
  near(needs.odds(sub("centre shops"), site({ closeness = c }), params()), c)
  near(needs.odds(sub("quiet homes"), site({ closeness = c }), params()), c ^ 0.5)
  near(needs.odds(sub("neighbourhood shops"), site({ closeness = c }), params()), 1)
  near(needs.odds(sub("industry"), site({ closeness = c }), params()), c ^ 0.25)
end)

test("needs: a stop with room gives up to x3 to city homes and centre shops, x1.5 to quiet homes and neighbourhood shops, x1.25 to industry", function()
  near(needs.factors(sub("city homes"), site({ stop = 1 }), params()).stop, 3)
  near(needs.factors(sub("centre shops"), site({ stop = 1 }), params()).stop, 3)
  near(needs.factors(sub("quiet homes"), site({ stop = 1 }), params()).stop, 1.5)
  near(needs.factors(sub("neighbourhood shops"), site({ stop = 1 }), params()).stop, 1.5)
  near(needs.factors(sub("industry"), site({ stop = 1 }), params()).stop, 1.25)
  near(needs.factors(sub("city homes"), site({ stop = 0.5 }), params()).stop, 2)
end)

test("needs: an overcrowded stop divides the odds of homes and shops by up to 1.5 and does nothing to industry", function()
  for _, name in ipairs({ "city homes", "quiet homes", "centre shops", "neighbourhood shops" }) do
    near(needs.factors(sub(name), site({ stop = -1 }), params()).stop, 1 / 1.5, 1e-9, name)
    near(needs.factors(sub(name), site({ stop = -0.5 }), params()).stop, 1 - 0.5 / 3, 1e-9, name)
  end
  eq(needs.factors(sub("industry"), site({ stop = -1 }), params()).stop, 1)
end)

test("needs: roads raise every sub-type's odds by up to 1 + roadBonus, and Traffic Sensitivity Off removes it", function()
  for _, t in ipairs(config.SUB_TYPES) do
    near(needs.factors(t, site({ road = 1, fastRoad = 1 }), params()).road, 2, 1e-9, t.name)
    near(needs.factors(t, site({ road = 0.5, fastRoad = 0.5 }), params()).road, 1.5, 1e-9, t.name)
    eq(needs.factors(t, site({ road = 1, fastRoad = 1 }), params({ roadBonus = 0 })).road, 1, t.name)
  end
end)

test("needs: industry's road factor counts speed (fastRoad), every other sub-type's counts free flow (road)", function()
  for _, t in ipairs(config.SUB_TYPES) do
    near(needs.factors(t, site({ road = 1, fastRoad = 0.5 }), params()).road, t.name == "industry" and 1.5 or 2, 1e-9, t.name)
  end
end)

test("needs: city homes want shops within reach, up to x2, full at NEAR_SHOPS_FULL", function()
  local home = sub("city homes")
  eq(needs.factors(home, site({ shops = 0 }), params()).shops, 1)
  near(needs.factors(home, site({ shops = config.NEAR_SHOPS_FULL / 2 }), params()).shops, 1.5)
  near(needs.factors(home, site({ shops = config.NEAR_SHOPS_FULL }), params()).shops, 2)
  near(needs.factors(home, site({ shops = 1000 }), params()).shops, 2, 1e-9, "capped")
  eq(needs.factors(sub("quiet homes"), site({ shops = 50 }), params()).shops, 1, "quiet homes ignore shops")
end)

test("needs: neighbourhood shops want many homes and few shops nearby, up to x3, by the share of homes", function()
  local shop = sub("neighbourhood shops")
  local many, few = config.NEAR_HOMES_FULL, 0
  near(needs.factors(shop, site({ homes = many, shops = few }), params()).homes, 3)
  near(needs.factors(shop, site({ homes = many, shops = many }), params()).homes, 2, 1e-9, "as many shops as homes: half")
  near(needs.factors(shop, site({ homes = 0, shops = 80 }), params()).homes, 1, 1e-9, "only shops: neutral")
  -- next to a shop there are always many shops; sites in such a town must still differ
  ok(needs.factors(shop, site({ homes = 80, shops = 80 }), params()).homes > needs.factors(shop, site({ homes = 80, shops = 170 }), params()).homes)
  near(needs.factors(shop, site({ homes = many / 2, shops = few }), params()).homes, 2)
  eq(needs.factors(shop, site({ homes = 0, shops = 0 }), params()).homes, 1, "no homes nearby: neutral, not a penalty")
  eq(needs.factors(sub("centre shops"), site({ homes = 100, shops = 0 }), params()).homes, 1)
end)

test("needs: noise ranks the quiet homes' sites: x3 for the quietest, divided by 3 for the loudest, neutral in the middle", function()
  local quiet = sub("quiet homes")
  near(needs.factors(quiet, site({ noiseRank = 0 }), params()).quiet, 3)
  near(needs.factors(quiet, site({ noiseRank = 1 }), params()).quiet, 1 / 3)
  near(needs.factors(quiet, site({ noiseRank = 0.5 }), params()).quiet, 1)
  eq(needs.factors(sub("city homes"), site({ noiseRank = 0 }), params()).quiet, 1, "city homes ignore noise")
end)

test("needs: the noise sensitivity scales the noise want: Off removes it, lower weakens it, higher strengthens it up to x5 and /5", function()
  local quiet = sub("quiet homes")
  local function at(sens, rank) return needs.factors(quiet, site({ noiseRank = rank }), params({ noiseSensitivity = sens })).quiet end
  eq(at(0, 0), 1); eq(at(0, 1), 1)
  near(at(0.25, 0), 3 ^ 0.25, 1e-9, "Very Low is about x1.3")
  ok(at(0.25, 0) < at(0.5, 0) and at(0.5, 0) < at(1, 0))
  near(at(1, 0), 3)
  ok(at(1.2, 0) > 3 and at(1.2, 0) < 5)
  near(at(3, 0), 5, 1e-9, "capped at x5")
  near(at(3, 1), 1 / 5, 1e-9, "and /5")
end)

test("needs: ranks go from 0 for the lowest value to 1 for the highest, ties share the middle, and a pool of one is neutral", function()
  local r = needs.ranks({ [1] = 30, [2] = 10, [3] = 20, [4] = 99 }, { 1, 2, 3 })
  near(r[2], 0); near(r[3], 0.5); near(r[1], 1)
  eq(r[4], nil, "a site outside the pool is not ranked")
  local tied = needs.ranks({ [1] = 0, [2] = 0, [3] = 5 }, { 1, 2, 3 })
  near(tied[1], 0.25); near(tied[2], 0.25); near(tied[3], 1)
  near(needs.ranks({ [7] = 1 }, { 7 })[7], 0.5)
end)

test("needs: industry wants freight supply, up to x3, and a site without it is neutral, so a town with no freight still builds industry", function()
  local industry = sub("industry")
  near(needs.factors(industry, site({ supply = 1 }), params()).supply, 3)
  eq(needs.factors(industry, site({ supply = 0 }), params()).supply, 1)
  -- a town with no freight at all: every site reads 0, so the odds are the same as with nothing read
  local bare = needs.odds(industry, site({ closeness = 0.5 }), params())
  near(needs.odds(industry, site({ closeness = 0.5, supply = 0 }), params()), bare)
  ok(bare > 0)
  eq(needs.factors(sub("city homes"), site({ supply = 1 }), params()).supply, 1, "only industry wants supply")
end)

test("needs: industry still gets some stop and road help, but a supplied site beats an unsupplied one at the same distance", function()
  local industry = sub("industry")
  local unsupplied = needs.odds(industry, site({ closeness = 0.5, supply = 0, road = 1, fastRoad = 1, stop = 1 }), params())
  local supplied = needs.odds(industry, site({ closeness = 0.5, supply = 1, road = 1, fastRoad = 1, stop = 1 }), params())
  near(supplied / unsupplied, 3)
  near(unsupplied, 0.5 ^ 0.25 * 1.25 * 2, 1e-9)
end)
