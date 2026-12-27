-- Specs for pace.tl (how many buildings to ask for, the books) and roads.tl (which segments to ask about).
local test, eq, ok = T.test, T.eq, T.ok
local pace = ug_require "/town_rci/pace.tl"
local roads = ug_require "/town_rci/roads.tl"

test("pace: callsNeeded is 0 at or above the target", function()
  eq(pace.callsNeeded({ 100, 50, 50 }, { 100, 50, 50 }, 20, 12, 1, 4), 0)
  eq(pace.callsNeeded({ 120, 60, 60 }, { 100, 50, 50 }, 20, 12, 1, 4), 0)
end)

test("pace: callsNeeded counts the gap in average buildings and ignores types above target", function()
  -- built 200 over 20 buildings = 10 each; gap 30 + 0 + 0 (commercial is above its target) = 3 buildings
  eq(pace.callsNeeded({ 100, 80, 20 }, { 130, 50, 20 }, 20, 12, 1, 10), 3)
end)

test("pace: callsNeeded asks for nothing when the gap is under half a building", function()
  eq(pace.callsNeeded({ 100, 50, 50 }, { 104, 50, 50 }, 20, 12, 1, 4), 0)
  eq(pace.callsNeeded({ 100, 50, 50 }, { 106, 50, 50 }, 20, 12, 1, 4), 1)
end)

test("pace: callsNeeded is capped, and the cap follows the speed multiplier", function()
  eq(pace.callsNeeded({ 0, 0, 0 }, { 500, 500, 500 }, 0, 10, 1, 4), 4)
  eq(pace.callsNeeded({ 0, 0, 0 }, { 500, 500, 500 }, 0, 10, 2, 4), 8)
  eq(pace.callsNeeded({ 0, 0, 0 }, { 500, 500, 500 }, 0, 10, 0.5, 4), 2)
  eq(pace.callsNeeded({ 0, 0, 0 }, { 500, 500, 500 }, 0, 10, 0.01, 4), 1)
end)

test("pace: callsNeeded uses the fallback capacity for a town with no buildings", function()
  eq(pace.callsNeeded({ 0, 0, 0 }, { 24, 0, 0 }, 0, 12, 1, 9), 2)
end)

test("pace: settle counts buildings added and calls that added none", function()
  local added, wasted = pace.settle(4, 100, 103)
  eq(added, 3); eq(wasted, 1)
  added, wasted = pace.settle(4, 100, 100)
  eq(added, 0); eq(wasted, 4)
  added, wasted = pace.settle(2, 100, 110)
  eq(added, 2); eq(wasted, 0)
  added, wasted = pace.settle(2, 100, 95)
  eq(added, 0); eq(wasted, 2)
end)

test("pace: nextStreak grows on calls that add nothing, resets on a building, ignores visits without calls", function()
  eq(pace.nextStreak(0, 3, 0), 1)
  eq(pace.nextStreak(1, 3, 0), 2)
  eq(pace.nextStreak(2, 3, 1), 0)
  eq(pace.nextStreak(2, 0, 0), 2)
end)

test("pace: pickDue takes never-visited towns first, then the longest waiting, only those due", function()
  local towns = { { id = 5, lastMs = 900 }, { id = 2, lastMs = nil }, { id = 3, lastMs = 100 }, { id = 4, lastMs = 400 } }
  local due = pace.pickDue(towns, 1000, 500, 3)
  eq(table.concat(due, ","), "2,3,4")
  due = pace.pickDue(towns, 1000, 500, 10)
  eq(table.concat(due, ","), "2,3,4")
  eq(#pace.pickDue({}, 1000, 500, 3), 0)
end)

test("pace: pickBatch walks the list in turn, wraps, and copes with short, empty or shrunk lists", function()
  local picks, cursor = pace.pickBatch(5, 0, 2)
  eq(table.concat(picks, ","), "1,2"); eq(cursor, 2)
  picks, cursor = pace.pickBatch(5, 4, 2)
  eq(table.concat(picks, ","), "5,1"); eq(cursor, 1)
  picks, cursor = pace.pickBatch(2, 0, 5)
  eq(table.concat(picks, ","), "1,2")
  picks, cursor = pace.pickBatch(0, 7, 5)
  eq(#picks, 0); eq(cursor, 0)
  picks = pace.pickBatch(3, 10, 2)
  eq(table.concat(picks, ","), "2,3")
end)

-- A line of segments 1-2-3-4-5-6, each linked to the next.
local function line(n)
  return function(id)
    local out = {}
    if id > 1 then out[#out + 1] = id - 1 end
    if id < n then out[#out + 1] = id + 1 end
    return out
  end
end

test("roads: collect returns seeds first, then rings of connected segments", function()
  local found = roads.collect({ 3 }, line(6), function() return true end, 2, 10)
  eq(table.concat(found, ","), "3,2,4,1,5")
end)

test("roads: collect walks through locked segments but never returns them", function()
  local found = roads.collect({ 1 }, line(5), function(id) return id ~= 2 end, 10, 10)
  eq(table.concat(found, ","), "1,3,4,5")
end)

test("roads: collect finds a new empty road that only connects to the town's roads", function()
  -- seed 1 is by a building; 2 and 3 are the new empty road
  local found = roads.collect({ 1 }, line(3), function() return true end, 4, 10)
  eq(table.concat(found, ","), "1,2,3")
end)

test("roads: collect stops at the hop and count limits and does not repeat segments", function()
  eq(#roads.collect({ 1 }, line(10), function() return true end, 2, 10), 3)
  eq(#roads.collect({ 1 }, line(10), function() return true end, 9, 4), 4)
  local found = roads.collect({ 2, 2, 3 }, line(4), function() return true end, 3, 10)
  eq(table.concat(found, ","), "2,3,1,4")
  eq(#roads.collect({}, line(4), function() return true end, 3, 10), 0)
end)
