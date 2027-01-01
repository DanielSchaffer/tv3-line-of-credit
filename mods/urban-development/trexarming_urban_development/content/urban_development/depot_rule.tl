-- PURE: how a depot's district goods follow the cargo delivered to the town industry buildings around it, and what was
-- delivered to each depot and market. No engine globals. Deliveries are counted per step of STEP_DAYS and summed over the
-- last WINDOW_DAYS.
local M : DepotRule = {}

M.PER_ITEM = 0.5              -- district goods made per delivered item
M.STEP_DAYS = 1               -- how often the counts are closed and productivity set
M.WINDOW_STEPS = 60
M.WINDOW_DAYS = M.STEP_DAYS * M.WINDOW_STEPS
-- The engine waits WAIT_DAYS_AT_CAPACITY_1 / (capacity * productivity) days between two batches of a rule
-- (the cargo and industry notes in docs).
M.WAIT_DAYS_AT_CAPACITY_1 = 3184000 / 4000   -- 796 days
-- The longest wait between batches: productivity never goes below what gives it, so a depot reacts to new deliveries
-- within a step plus this.
M.MAX_WAIT_DAYS = 9

function M.newTally() : DepotRule.Tally
  return { current = 0, buckets = {} }
end

-- Counts one delivered item.
function M.add(tally : DepotRule.Tally)
  tally.current = tally.current + 1
end

-- Items delivered in the finished steps of the window.
function M.delivered(tally : DepotRule.Tally) : integer
  local n = 0
  for _, count in ipairs(tally.buckets) do n = n + count end
  return n
end

-- Ends a step: the current count becomes the newest bucket and the oldest beyond the window is dropped. Returns the
-- window's total.
function M.closeStep(tally : DepotRule.Tally) : integer
  table.insert(tally.buckets, tally.current)
  tally.current = 0
  while #tally.buckets > M.WINDOW_STEPS do table.remove(tally.buckets, 1) end
  return M.delivered(tally)
end

-- District goods the window's deliveries should give over WINDOW_DAYS.
function M.output(delivered : integer) : number
  return delivered * M.PER_ITEM
end

-- Days the engine waits between two batches of a rule with this capacity at this productivity.
function M.waitDays(productivity : number, capacity : integer) : number
  return M.WAIT_DAYS_AT_CAPACITY_1 / (capacity * productivity)
end

-- The productivity that makes the depot's rule (`batch` items per batch, `capacity` from its rule) produce output()
-- per WINDOW_DAYS, but at least the one whose wait is MAX_WAIT_DAYS.
function M.productivity(delivered : integer, batch : integer, capacity : integer) : number
  local perDay = M.output(delivered) / M.WINDOW_DAYS
  local wanted = perDay * M.WAIT_DAYS_AT_CAPACITY_1 / (batch * capacity)
  return math.max(wanted, M.WAIT_DAYS_AT_CAPACITY_1 / (capacity * M.MAX_WAIT_DAYS))
end

-- Items the depot's trigger stock should hold: its rule consumes one per batch, so with none the depot makes nothing.
-- One while the window shows any delivery, else none.
function M.triggerWanted(delivered : integer) : integer
  return delivered > 0 and 1 or 0
end

-- The nearest site of a kind within `radius` of (x, y): its entity, or nil.
function M.nearest(sites : {TownDistrict}, kind : string, x : number, y : number, radius : number) : integer
  local best : integer = nil
  local bestDist : number = nil
  for _, s in ipairs(sites) do
    local d = math.sqrt((s.x - x) ^ 2 + (s.y - y) ^ 2)
    if s.kind == kind and d <= radius and (bestDist == nil or d < bestDist) then best, bestDist = s.entity, d end
  end
  return best
end

return M
