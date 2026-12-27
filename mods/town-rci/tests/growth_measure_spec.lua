-- Specs for growth_measure.tl: comparing two samples (added, removed, replaced on the same plot), distances and the line.
local test, eq, ok = T.test, T.eq, T.ok
local m = ug_require "/town_rci/growth_measure.tl"

local function b(id, x, y, parcels, landUse, capacity, level)
  return { id = id, x = x, y = y, parcels = parcels or {}, landUse = landUse or 1, capacity = capacity or 10, level = level or 1 }
end

local function set(...)
  local out = {}
  for _, v in ipairs({ ... }) do out[v.id] = v end
  return out
end

test("measure: stats of an odd, even and empty list", function()
  local s = m.stats({ 5, 1, 3 })
  eq(s.n, 3); eq(s.min, 1); eq(s.median, 3); eq(s.max, 5)
  eq(m.stats({ 4, 1, 2, 10 }).median, 3)
  eq(m.stats({}).n, 0)
end)

test("measure: stats leaves its input unsorted", function()
  local v = { 3, 1, 2 }
  m.stats(v)
  eq(v[1], 3)
end)

test("measure: countWithin is inclusive", function()
  eq(m.countWithin({ 1, 5, 5.5, 9 }, 5), 2)
end)

test("measure: nothing changed", function()
  local a = set(b(1, 0, 0), b(2, 10, 0))
  local c = m.compare(a, a, 0, 0, 6)
  eq(c.added, 0); eq(c.removed, 0); eq(c.replaced, 0); eq(c.fresh, 0); eq(c.addedDist.n, 0)
end)

test("measure: a building on a new plot is fresh, with its distance and capacity", function()
  local prev = set(b(1, 0, 0, { 1 }))
  local cur = set(b(1, 0, 0, { 1 }), b(2, 30, 40, { 2 }, 2, 25, 3))
  local c = m.compare(prev, cur, 0, 0, 6)
  eq(c.added, 1); eq(c.fresh, 1); eq(c.replaced, 0); eq(c.removed, 0)
  eq(c.freshCapacity[2], 25); eq(c.freshCapacity[1], 0)
  eq(c.levels[3], 1)
  eq(c.freshDist.min, 50); eq(c.addedDist.max, 50)
end)

test("measure: a new id on the parcel of a removed id is a replacement and counts the capacity gain", function()
  local prev = set(b(1, 0, 0, { 7, 8 }, 1, 10), b(2, 100, 0, { 9 }))
  local cur = set(b(3, 1, 1, { 8, 12 }, 1, 34), b(2, 100, 0, { 9 }))
  local c = m.compare(prev, cur, 0, 0, 6)
  eq(c.added, 1); eq(c.removed, 1); eq(c.replaced, 1); eq(c.fresh, 0)
  eq(c.replacedGain[1], 24)
  eq(c.freshCapacity[1], 0)
  eq(c.lostCapacity[1], 0)
  eq(c.freshDist.n, 0)
end)

test("measure: without a shared parcel, a removed id within the tolerance is the plot, one outside is not", function()
  local prev = set(b(1, 0, 0, { 1 }, 1, 10))
  local near = m.compare(prev, set(b(2, 3, 4, { 5 }, 1, 20)), 0, 0, 6)
  eq(near.replaced, 1); eq(near.replacedGain[1], 10)
  local far = m.compare(prev, set(b(2, 30, 40, { 5 }, 1, 20)), 0, 0, 6)
  eq(far.replaced, 0); eq(far.fresh, 1); eq(far.removed, 1)
  eq(far.lostCapacity[1], 10)
end)

test("measure: one removed id is matched to one added id only", function()
  local prev = set(b(1, 0, 0, { 1 }, 1, 10))
  local cur = set(b(2, 0, 0, { 1 }, 1, 10), b(3, 1, 0, { 1 }, 1, 10))
  local c = m.compare(prev, cur, 0, 0, 6)
  eq(c.replaced, 1); eq(c.fresh, 1); eq(c.added, 2)
end)

test("measure: an unreadable capacity is counted and adds nothing", function()
  local c = m.compare({}, set(b(1, 0, 0, {}, 0, 0, 0)), 0, 0, 6)
  eq(c.unreadable, 1); eq(c.fresh, 1); eq(c.freshCapacity[1] + c.freshCapacity[2] + c.freshCapacity[3], 0)
end)

test("measure: compare does not change its inputs", function()
  local prev = set(b(1, 0, 0, { 1 }))
  local cur = set(b(2, 0, 0, { 1 }))
  m.compare(prev, cur, 0, 0, 6)
  ok(prev[1] and cur[2] and not prev[2] and not cur[1])
end)

test("measure: allDistances over every building", function()
  local s = m.allDistances(set(b(1, 3, 4), b(2, 0, 10), b(3, 0, 20)), 0, 0)
  eq(s.n, 3); eq(s.min, 5); eq(s.median, 10); eq(s.max, 20)
end)

local function sample(extra)
  local s = {
    date = "3/2/05", day = 12.5, name = "Plain field", option = "off", sinceDays = 10, level = 2, xp = 100, factor = 1.04,
    developmentActive = true, target = { 100, 50, 25 }, built = { 90, 40, 20 }, engineTarget = { 95, 45, 22 },
    initial = { 90, 45, 22 }, sizes = { 1.104, 1.104, 1.104 }, buildings = 33, streets = { 12, 40 }, radii = { 400, 1000 },
    allDist = { n = 3, min = 5, median = 10, max = 20 },
  }
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end

test("measure: the baseline line has base=1, the state fields and no change fields", function()
  local line = m.line(sample())
  eq(line:sub(1, 7), "TGMEAS ")
  ok(line:find('town="Plain field"', 1, true))
  ok(line:find("base=1", 1, true))
  ok(line:find("target(RCI)=100/50/25", 1, true))
  ok(line:find("sizes(RCI)=1.104/1.104/1.104", 1, true))
  ok(line:find("streets(r400/r1000)=12/40", 1, true))
  ok(line:find("all-dist(min/med/max)=5/10/20", 1, true))
  ok(not line:find("added=", 1, true))
end)

test("measure: a later line has the change fields and no base=1", function()
  local c = m.compare(set(b(1, 0, 0, { 1 }, 1, 10)), set(b(2, 0, 0, { 1 }, 1, 34), b(3, 30, 40, { 4 }, 2, 8, 2)), 0, 0, 6)
  local line = m.line(sample({ change = c }))
  ok(not line:find("base=1", 1, true))
  ok(line:find("added=2 removed=1 replaced=1 fresh=1", 1, true), line)
  ok(line:find("fresh-cap(RCI)=0/8/0", 1, true), line)
  ok(line:find("replaced-gain(RCI)=+24/+0/+0", 1, true), line)
  ok(line:find("added-dist(min/med/max)=0/25/50 fresh-dist=50/50/50", 1, true), line)
end)

test("measure: no new buildings print a dash for their distances", function()
  local c = m.compare({}, {}, 0, 0, 6)
  ok(m.line(sample({ change = c })):find("added-dist(min/med/max)=- fresh-dist=-", 1, true))
end)

test("measure: problem lines carry the prefix", function()
  eq(m.problem("x"), "TGMEAS PROBLEM x")
end)

test("measure: a line says whether the mod controls the town, with its target and captured initial", function()
  ok(m.line(sample()):find(" ctl=0 ", 1, true))
  local line = m.line(sample({ controlled = true, modTarget = { 10, 20, 30 }, takenInitial = { 1, 2, 3 } }))
  ok(line:find("ctl=1 mod-target(RCI)=10/20/30 taken-initial(RCI)=1/2/3", 1, true), line)
end)

test("measure: a later line counts capacities read again", function()
  local c = m.compare({}, {}, 0, 0, 6)
  c.recovered = 2
  c.recoveredCapacity = { 0, 30, 4 }
  ok(m.line(sample({ change = c })):find("recap=2 recap-cap(RCI)=0/30/4", 1, true))
end)

test("measure: a trace line has the label, live target (initial x sizes) and the mod's numbers when controlled", function()
  local t = {
    label = "giveback-before", date = "1/1/05", day = 10.5, name = "Plain field", option = "off", developmentActive = false, level = 3,
    initial = { 100, 50, 25 }, sizes = { 2, 2, 2 }, engineTarget = { 190, 100, 50 }, built = { 180, 90, 50 }, buildings = 70,
  }
  local line = m.traceLine(t)
  eq(line:sub(1, 7), "TGMEAS ")
  ok(line:find(" TRACE giveback-before town=\"Plain field\" day=10.5 opt=off dev=0 level=3", 1, true), line)
  ok(line:find("initial(RCI)=100/50/25 sizes(RCI)=2.000/2.000/2.000 live-target(RCI)=200/100/50", 1, true), line)
  ok(line:find("engine-target(RCI)=190/100/50 built(RCI)=180/90/50 buildings=70", 1, true), line)
  ok(not line:find("mod-target", 1, true))
  t.modTarget = { 1, 2, 3 }; t.takenInitial = { 4, 5, 6 }
  ok(m.traceLine(t):find("mod-target(RCI)=1/2/3 taken-initial(RCI)=4/5/6", 1, true))
end)
