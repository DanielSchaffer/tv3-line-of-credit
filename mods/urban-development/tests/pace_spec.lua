-- Specs for pace.tl (how many buildings to ask for, the books) and roads.tl (which segments to ask about).
local test, eq, ok = T.test, T.eq, T.ok
local pace = ug_require "/urban_development/pace.tl"
local roads = ug_require "/urban_development/roads.tl"

test("pace: callsNeeded is 0 at or above the target", function()
  eq(pace.callsNeeded({ 100, 50, 50 }, { 100, 50, 50 }, 20, 12, 1, 4), 0)
  eq(pace.callsNeeded({ 120, 60, 60 }, { 100, 50, 50 }, 20, 12, 1, 4), 0)
end)

test("pace: callsNeeded counts the total gap in average buildings", function()
  -- built 200 over 20 buildings = 10 each; target 200 + 30 = 230 in total: 3 buildings
  eq(pace.callsNeeded({ 100, 80, 20 }, { 130, 80, 20 }, 20, 12, 1, 10), 3)
  -- a type above its target does not hide a gap elsewhere: 30 short in R, 20 over in C, so 10 short in total
  eq(pace.callsNeeded({ 100, 80, 20 }, { 130, 60, 20 }, 20, 12, 1, 10), 1)
end)

test("pace: callsNeeded asks for nothing once total built reaches total target, whatever one type lacks", function()
  eq(pace.callsNeeded({ 100, 80, 20 }, { 70, 100, 20 }, 20, 12, 1, 10), 0, "commercial 20 short, but 10 over in total")
  eq(pace.callsNeeded({ 100, 80, 20 }, { 80, 100, 20 }, 20, 12, 1, 10), 0, "exactly at the total")
end)

test("pace: Golden Glades replay stops at the total target instead of running on until commercial catches up", function()
  -- seen in game (tgmeas-fixed-on-off.log): built 422/171/261 in 166 buildings, mod target 426/176/268; only
  -- commercial was short, and the game went on to 453/179/279 in 181 buildings before it stopped.
  local built, target, buildings = { 422, 171, 261 }, { 426, 176, 268 }, 166
  local calls = 0
  -- the game chose homes and industry for most buildings (seen: R +31, C +8, I +18 over 15 buildings)
  local pattern = { { 3, 0, 0 }, { 0, 2, 0 }, { 0, 0, 2 } }
  for visit = 1, 20 do
    local n = pace.callsNeeded(built, target, buildings, 12, 1, 4)
    if n == 0 then break end
    for k = 1, n do
      local add = pattern[(calls % 3) + 1]
      for i = 1, 3 do built[i] = built[i] + add[i] end
      buildings = buildings + 1
      calls = calls + 1
    end
  end
  local total = built[1] + built[2] + built[3]
  ok(total >= 870 - 10 and total <= 870 + 10, "ends within about 1 % of the total target 870, not at 911 (got " .. total .. ")")
  ok(calls <= 8, "a handful of calls, not 15 (got " .. calls .. ")")
  eq(pace.callsNeeded(built, target, buildings, 12, 1, 4), 0)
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
  local added, wasted = pace.settle(4, 100, 103, 0)
  eq(added, 3); eq(wasted, 1)
  added, wasted = pace.settle(4, 100, 100, 0)
  eq(added, 0); eq(wasted, 4)
  added, wasted = pace.settle(2, 100, 110, 0)
  eq(added, 2); eq(wasted, 0)
  added, wasted = pace.settle(2, 100, 95, 0)
  eq(added, 0); eq(wasted, 2)
end)

test("pace: calls held back by the density rule are never wasted, and buildings beside them still count", function()
  local added, wasted = pace.settle(5, 100, 100, 5)
  eq(added, 0); eq(wasted, 0)
  added, wasted = pace.settle(5, 100, 100, 3)
  eq(added, 0); eq(wasted, 2)
  added, wasted = pace.settle(5, 100, 101, 3)
  eq(added, 1); eq(wasted, 1)
  eq(pace.nextStreak(2, 0, 0), 2, "only held-back calls: the streak stays")
  eq(pace.nextStreak(2, 0, 1), 0, "unless one of them built")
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

test("pace: nextPace starts at the cap", function()
  eq(pace.nextPace(0, 0, 0, 4), 4)
end)

test("pace: nextPace halves after calls that gained nothing, never below 1", function()
  eq(pace.nextPace(4, 4, 0, 4), 2)
  eq(pace.nextPace(2, 2, -3, 4), 1)
  eq(pace.nextPace(1, 1, 0, 4), 1)
end)

test("pace: nextPace doubles after a gain, up to the cap", function()
  eq(pace.nextPace(1, 1, 2, 4), 2)
  eq(pace.nextPace(2, 2, 12, 4), 4)
  eq(pace.nextPace(4, 4, 12, 4), 4)
end)

test("pace: nextPace is unchanged when no calls were sent", function()
  eq(pace.nextPace(2, 0, 0, 4), 2)
  eq(pace.nextPace(1, 0, 20, 4), 1)
end)
