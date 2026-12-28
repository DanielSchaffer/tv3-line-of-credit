-- Specs for delivery_probe.tl: the delivery-probe test build's tallies and log lines.
local test, eq, ok = T.test, T.eq, T.ok
local probe = ug_require "/town_rci/delivery_probe.tl"

local function shop(id, inCatchment, dist, values)
  return { id = id, listInfo = tostring(id), x = 0, y = 0, level = 1, capacity = 3, inCatchment = inCatchment, stationDist = dist, values = values }
end

test("delivery probe: keys are every candidate in order, each followed by its @list variant when read", function()
  local keys = probe.keys({ shop(1, true, 10, { stored = 0, events = 1, ["stored@list"] = 2 }) })
  eq(table.concat(keys, ",", 1, 4), "events,stored,stored@list,consumeFreq")
  eq(#keys, #probe.CANDIDATES + 1)
end)

test("delivery probe: tally counts non-zero and read shops, in and outside the catchments", function()
  local t = probe.tally({
    shop(1, true, 10, { events = 3 }), shop(2, true, 20, { events = 0 }),
    shop(3, false, 300, { events = 2 }), shop(4, false, 400, {}),
  }).events
  eq(t.inNonZero, 1); eq(t.inRead, 2); eq(t.inSum, 3)
  eq(t.outNonZero, 1); eq(t.outRead, 1); eq(t.outSum, 2)
end)

test("delivery probe: the result line names the non-zero candidates and the ones always zero", function()
  local line = probe.resultLine(7, { shop(1, true, 10, { events = 3, stored = 0 }), shop(2, false, 50, { events = 1, stored = 0 }) })
  ok(line:find("non%-zero: events%(2 shops%)"), line)
  ok(line:find("always zero: stored; "), line)
  ok(line:find("never readable: consumeFreq "), line)
end)

test("delivery probe: the distance line bands shops by distance, the last band taking the rest", function()
  local line = probe.distanceLine(7, "events", {
    shop(1, true, 50, { events = 2 }), shop(2, true, 150, { events = 0 }), shop(3, false, 999, { events = 1 }), shop(4, false, -1, { events = 5 }),
  }, 100, 3)
  ok(line:find("0%-100m in 1/1 out 0/0 sum 2"), line)
  ok(line:find("100%-200m in 0/1 out 0/0 sum 0"), line)
  ok(line:find("200%-%+m in 0/0 out 1/1 sum 1"), line)
end)

test("delivery probe: the shop line shows unread values as -", function()
  local line = probe.shopLine(7, shop(1, true, 10, { events = 2 }), { "events", "stored" })
  ok(line:find("events=2 stored=%-$"), line)
end)

test("delivery probe: the sample takes the nearest and farthest in-catchment shops, the nearest outside ones and every shop with events", function()
  local shops = {
    shop(1, true, 10, {}), shop(2, true, 20, {}), shop(3, true, 30, {}), shop(4, true, 40, {}),
    shop(5, false, 100, {}), shop(6, false, 200, {}), shop(7, false, 900, { events = 1 }), shop(8, false, -1, {}),
  }
  eq(table.concat(probe.pickSample(shops, 1, 1, 1, 10), ","), "1,4,5,7")
  eq(#probe.pickSample(shops, 4, 4, 4, 3), 3)
end)
