-- Specs for upgrade_log.tl (the upgrade-log test build).
local test, eq = T.test, T.eq
local ul = ug_require "/town_rci/upgrade_log.tl"

local function b(type, level, capacity, dist)
  return { type = type, level = level, capacity = capacity, x = 10, y = 20, dist = dist or 100 }
end

test("upgrade log: the option picks the mode; anything unknown is automatic", function()
  eq(ul.mode(0), 0)
  eq(ul.mode(1), 1)
  eq(ul.mode(2), 2)
  eq(ul.mode(nil), 0)
  eq(ul.mode(7), 0)
end)

test("upgrade log: automatic mode is a year of A, a year of B, then done", function()
  local year = 1000
  eq(ul.phase(0, 0, year), "A")
  eq(ul.phase(0, 999, year), "A")
  eq(ul.phase(0, 1000, year), "B")
  eq(ul.phase(0, 1999, year), "B")
  eq(ul.phase(0, 2000, year), "DONE")
  eq(ul.phase(1, 5000, year), "A")
  eq(ul.phase(2, 0, year), "B")
end)

test("upgrade log: diff reports new, removed and changed buildings, with what changed", function()
  local before = { [1] = b(0, 1, 10), [2] = b(1, 2, 20), [3] = b(2, 1, 30), [4] = b(0, 3, 40) }
  local after = { [1] = b(0, 2, 10), [2] = b(1, 2, 25), [3] = b(0, 1, 30), [5] = b(1, 1, 5), [4] = b(0, 3, 40) }
  local changes = ul.diff(before, after)
  eq(#changes, 4)
  eq(changes[1].id, 1); eq(changes[1].kind, "level")
  eq(changes[2].id, 2); eq(changes[2].kind, "capacity")
  eq(changes[3].id, 3); eq(changes[3].kind, "type")
  eq(changes[4].id, 5); eq(changes[4].kind, "new")
  local gone = ul.diff({ [9] = b(2, 1, 5) }, {})
  eq(#gone, 1); eq(gone[1].kind, "removed")
  eq(#ul.diff(after, after), 0)
  eq(ul.diff({ [1] = b(0, 1, 10) }, { [1] = b(0, 2, 12) })[1].kind, "level+capacity")
end)

test("upgrade log: lines carry the id, the change and the distance", function()
  eq(ul.changeLine(7, ul.diff({ [1] = b(0, 1, 10, 250) }, { [1] = b(0, 2, 14, 250) })[1]),
    "TUPG CHANGE town=7 id=1 level+capacity type=0 level=1>2 capacity=10>14 dist=250m at=(10,20)")
  eq(ul.buildingLine(7, 3, b(1, 2, 20, 80)), "TUPG BUILDING town=7 id=3 type=1 level=2 capacity=20 dist=80m at=(10,20)")
end)

test("upgrade log: level by distance band, the last band open-ended, empty bands left out", function()
  local list = { b(0, 1, 1, 50), b(0, 3, 1, 90), b(0, 2, 1, 450), b(0, 4, 1, 5000) }
  eq(ul.bands(list, 100, 5), "0-100m n=2 L1=1 L2=0 L3=1 L4=0 avg=2.00; 400+m n=2 L1=0 L2=1 L3=0 L4=1 avg=3.00")
end)
