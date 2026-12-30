-- PURE: log text of the town growth control. No engine globals and no module loads.
local M : TownControlLog = {}

-- Every line starts with this, so one search finds them all (`just log` shows warnings and errors only).
M.PREFIX = "TGROW"

local function triple(v : {number}) : string
  return string.format("%d/%d/%d", math.floor((v[1] or 0) + 0.5), math.floor((v[2] or 0) + 0.5), math.floor((v[3] or 0) + 0.5))
end

-- One line per town, now and then, to compare with vanilla: experience and level, the mod's target, built
-- capacity and the engine's own target (R/C/I), calls, buildings they added, calls that added nothing, and how many calls were aimed at a short type (steered) or not, and were
-- sent with upgrades off by the density rule (held).
function M.summaryLine(s : TownControlLog.Summary) : string
  return string.format(
    "%s %s %s xp=%d level=%d factor=%.3f target(RCI)=%s built(RCI)=%s engine-target(RCI)=%s buildings=%d calls=%d added=%d empty=%d streak=%d steered=%d unsteered=%d held=%d speed=%g",
    M.PREFIX, s.date, s.name, s.xp, s.level, s.factor, triple(s.target), triple(s.built), triple(s.engineTarget),
    s.buildings, s.calls, s.added, s.empty, s.streak, s.steered, s.unsteered, s.held, s.speed)
end

-- One line per visit: the requests of the town's last visit, the built capacity gained since, the pace from now on, and the
-- totals of both over all towns.
function M.visitLine(name : string, pace : integer, sent : integer, gained : number, totalSent : integer, totalGained : number) : string
  return string.format("%s VISIT %s pace=%d sent=%d gained=%.0f total-sent=%d total-gained=%.0f",
    M.PREFIX, name, pace, sent, gained, totalSent, totalGained)
end

-- A problem line, logged once per cause.
function M.problem(text : string) : string
  return string.format("%s PROBLEM %s", M.PREFIX, text)
end

return M
