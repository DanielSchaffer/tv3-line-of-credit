-- Specs for the option, the log text and the default settings of the town growth control.
local test, eq, ok = T.test, T.eq, T.ok
local option = ug_require "/urban_development/growth_option.tl"
local glog = ug_require "/urban_development/growth_log.tl"
local config = ug_require "/urban_development/growth_config.tl"

test("option: only the 'On' entry of the mod option turns the control on", function()
  eq(option.isOn(1), true)
  eq(option.isOn(true), true)
  eq(option.isOn(0), false)
  eq(option.isOn(false), false)
  eq(option.isOn(nil), false)
  eq(option.isOn("garbage"), false)
end)

test("config: streets stay off, buildings on, speed 1", function()
  eq(config.DEVELOP_STREETS, false)
  eq(config.UPGRADE_BUILDINGS, true)
  eq(config.SPEED_MULTIPLIER, 1)
  ok(config.MAX_TOWNS_PER_STEP >= 1 and config.MAX_CALLS_PER_VISIT >= 1)
end)

test("log: the summary line carries the prefix, the name and the numbers", function()
  local line = glog.summaryLine({
    date = "1 Jan 1900", name = "Fordbridge", xp = 4200, level = 3, factor = 1.52,
    target = { 120.4, 80, 60 }, built = { 100, 70, 59 }, engineTarget = { 110, 77, 65 },
    buildings = 33, calls = 40, added = 31, empty = 9, streak = 2, steered = 30, unsteered = 10, held = 7, speed = 1,
  })
  eq(line:sub(1, 6), "TGROW ")
  ok(line:find("Fordbridge", 1, true)); ok(line:find("xp=4200 level=3", 1, true))
  ok(line:find("target(RCI)=120/80/60", 1, true)); ok(line:find("built(RCI)=100/70/59", 1, true))
  ok(line:find("calls=40 added=31 empty=9 streak=2 steered=30 unsteered=10 held=7", 1, true))
  eq(glog.problem("x"), "TGROW PROBLEM x")
end)
