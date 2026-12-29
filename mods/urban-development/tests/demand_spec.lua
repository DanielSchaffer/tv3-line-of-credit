local D = ug_require "/urban_development/demand.tl"
local C = ug_require "/urban_development/config.tl"
local test, eq = T.test, T.eq

-- {landUse -> {level -> capacity}}
local function perType(r, c, i) return { r, c, i } end

test("demand: totals sum the levels of each land use", function()
  local t = D.totals(perType({ 1, 2, 3, 4 }, { 10, 0, 0, 0 }, { 0, 0, 0, 5 }))
  eq(t[1], 10); eq(t[2], 10); eq(t[3], 5)
end)

test("demand: target minus built per land use", function()
  local d = D.demand(perType({ 10, 10, 0, 0 }, { 5, 0, 0, 0 }, { 0, 0, 0, 0 }),
    perType({ 4, 6, 0, 0 }, { 5, 0, 0, 0 }, { 2, 0, 0, 0 }))
  eq(d[1], 10); eq(d[2], 0); eq(d[3], -2)
end)

test("demand: missing levels and land uses count as zero", function()
  local d = D.demand(perType({ 3 }, nil, nil), perType({}, nil, nil))
  eq(d[1], 3); eq(d[2], 0); eq(d[3], 0)
end)

test("demand: does not mutate its inputs", function()
  local target, built = perType({ 1, 1, 1, 1 }, { 2 }, { 3 }), perType({ 1 }, { 1 }, { 1 })
  D.demand(target, built)
  eq(target[1][4], 1); eq(built[2][1], 1)
end)

test("demand: select also returns the target and built totals behind main", function()
  local r = D.select("weighted", false, perType({ 4, 1 }, { 2 }, {}),
    function() return perType({ 10 }, { 5 }, { 1 }) end, function() return perType({ 0 }, { 0 }, { 0 }) end)
  eq(r.target[1], 10); eq(r.built[1], 5); eq(r.target[2], 5); eq(r.built[2], 2); eq(r.target[3], 1); eq(r.built[3], 0); eq(r.main, nil)
end)

local function selectCalls(mode, compare)
  local calls = { w = 0, u = 0 }
  local built = perType({ 1 }, { 1 }, { 1 })
  local r = D.select(mode, compare, built,
    function() calls.w = calls.w + 1; return perType({ 5 }, { 5 }, { 5 }) end,
    function() calls.u = calls.u + 1; return perType({ 9 }, { 9 }, { 9 }) end)
  return r, calls
end

test("select: without compare only the chosen target is fetched", function()
  local r, c = selectCalls("weighted", false)
  eq(c.w, 1); eq(c.u, 0); eq(r.target[1], 5); eq(r.other, nil)
  r, c = selectCalls("unweighted", false)
  eq(c.w, 0); eq(c.u, 1); eq(r.target[1], 9); eq(r.other, nil)
end)

test("select: with compare both targets are fetched, the chosen target follows the mode", function()
  local r, c = selectCalls("weighted", true)
  eq(c.w, 1); eq(c.u, 1); eq(r.target[1], 5); eq(r.other[1], 8)
  r = selectCalls("unweighted", true)
  eq(r.target[1], 9); eq(r.other[1], 4)
end)

test("config: debug compare is off by default", function() eq(C.DEBUG_COMPARE, false) end)

test("config: target mode is weighted or unweighted", function()
  T.ok(C.TARGET_MODE == "weighted" or C.TARGET_MODE == "unweighted")
  T.ok(C.REFRESH_SECONDS > 0)
end)
