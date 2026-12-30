-- PURE: how a depot's DIY supplies follow the cargo delivered to the town industry buildings around it. No engine globals.
-- Deliveries are counted per depot and cargo, kept in steps of STEP_DAYS, and averaged over the last WINDOW_DAYS.
local M : DepotRule = {}

local PLANKS <const> = "::/cargos/planks/planks.cargo"
local BRICKS <const> = "::/cargos/bricks/bricks.cargo"
local CEMENT <const> = "::/cargos/cement/cement.cargo"
local TOOLS <const> = "::/cargos/tools/tools.cargo"

-- Tuning values, all in one place.
M.PER_TIER0_ITEM = 0.5        -- DIY supplies made per delivered tier 0 item
M.TWO_INPUT_BONUS = 0.25      -- extra output when two or more input groups were delivered in the window
M.STEP_DAYS = 1               -- how often the counts are closed and productivity set
M.WINDOW_STEPS = 60           -- steps the deliveries are averaged over
M.WINDOW_DAYS = M.STEP_DAYS * M.WINDOW_STEPS   -- 60 days
-- The engine waits WAIT_DAYS_AT_CAPACITY_1 / (capacity * productivity) days between two batches of a rule, whatever
-- the batch size, and fixes that wait when a batch is made, from the productivity at that moment (later changes don't
-- shorten it; at productivity 0 it is endless, 2147483647 ms). The first batch is made when the depot is built, at
-- productivity 1. Seen in game, at 4000 ms a day: capacity 20 (16-item batch) waited 159200 ms at productivity 1,
-- capacity 1 (1-item batch) 3184007 ms; some depots wait up to 10 % less, by a factor of their own that stays the same
-- for every batch (143675 and then 574702 ms at productivity 0.25 for one depot, 2946879 ms for another).
M.WAIT_DAYS_AT_CAPACITY_1 = 3184000 / 4000   -- 796 days
-- The longest wait between batches: productivity never goes below what gives it, so a depot reacts to new deliveries
-- within a step plus this, and an idle depot makes one batch per MAX_WAIT_DAYS.
M.MAX_WAIT_DAYS = 9

-- Delivered item to tier 0 items: tools (tier 1) make 2.5 times as much.
M.WEIGHT = { [PLANKS] = 1, [BRICKS] = 1, [CEMENT] = 1, [TOOLS] = 2.5 }
-- Bricks and cement are one input, so both together are not two inputs.
M.GROUP = { [PLANKS] = "planks", [BRICKS] = "masonry", [CEMENT] = "masonry", [TOOLS] = "tools" }
M.INPUTS = { PLANKS, BRICKS, CEMENT, TOOLS }

function M.newDepot() : DepotRule.Depot
  return { current = {}, buckets = {}, active = {} }
end

-- Counts one delivered item if it is an input. Returns whether it counted.
function M.count(depot : DepotRule.Depot, cargo : string) : boolean
  if not M.WEIGHT[cargo] then return false end
  M.add(depot, cargo)
  return true
end

-- Counts one delivered item whatever it is (a market counts the product with the same steps and window).
function M.add(depot : DepotRule.Depot, cargo : string)
  depot.current[cargo] = (depot.current[cargo] or 0) + 1
end

-- Items delivered in the finished steps of the window, all cargoes together.
function M.delivered(depot : DepotRule.Depot) : integer
  local n = 0
  for _, count in pairs(M.totals(depot)) do n = n + count end
  return n
end

function M.totals(depot : DepotRule.Depot) : {string : integer}
  local sum : {string : integer} = {}
  for _, bucket in ipairs(depot.buckets) do
    for cargo, n in pairs(bucket) do sum[cargo] = (sum[cargo] or 0) + n end
  end
  return sum
end

-- Ends a step: the current counts become the newest bucket and the oldest beyond the window is dropped. Returns the
-- window's totals and the inputs that started or stopped (in INPUTS order), and stores the new active set.
function M.closeStep(depot : DepotRule.Depot) : {string : integer}, {DepotRule.Change}
  table.insert(depot.buckets, depot.current)
  depot.current = {}
  while #depot.buckets > M.WINDOW_STEPS do table.remove(depot.buckets, 1) end
  local sum = M.totals(depot)
  local changes : {DepotRule.Change} = {}
  local active : {string : boolean} = {}
  for _, cargo in ipairs(M.INPUTS) do
    local now = (sum[cargo] or 0) > 0
    if now then active[cargo] = true end
    if now ~= (depot.active[cargo] == true) then changes[#changes + 1] = { cargo = cargo, starts = now } end
  end
  depot.active = active
  return sum, changes
end

-- DIY supplies the window's deliveries should give over WINDOW_DAYS, and the number of input groups delivered.
function M.output(totals : {string : integer}) : number, integer
  local items : number = 0
  local groups : {string : boolean} = {}
  local groupCount = 0
  for cargo, n in pairs(totals) do
    local w = M.WEIGHT[cargo]
    if w and n > 0 then
      items = items + n * w
      local g = M.GROUP[cargo]
      if not groups[g] then groups[g] = true; groupCount = groupCount + 1 end
    end
  end
  local bonus = groupCount >= 2 and 1 + M.TWO_INPUT_BONUS or 1
  return items * M.PER_TIER0_ITEM * bonus, groupCount
end

-- Days the engine waits between two batches of a rule with this capacity at this productivity.
function M.waitDays(productivity : number, capacity : integer) : number
  return M.WAIT_DAYS_AT_CAPACITY_1 / (capacity * productivity)
end

-- The productivity that makes the depot's rule (`batch` items per batch, `capacity` from its rule) produce output()
-- per WINDOW_DAYS, but at least the one whose wait is MAX_WAIT_DAYS.
function M.productivity(totals : {string : integer}, batch : integer, capacity : integer) : number
  local perDay = M.output(totals) / M.WINDOW_DAYS
  local wanted = perDay * M.WAIT_DAYS_AT_CAPACITY_1 / (batch * capacity)
  return math.max(wanted, M.WAIT_DAYS_AT_CAPACITY_1 / (capacity * M.MAX_WAIT_DAYS))
end

-- Items the depot's trigger stock should hold: its rule consumes one per batch, so with none the depot makes nothing and
-- no wait is started; with one it makes a batch as soon as the previous wait is over. One while the window shows any
-- delivery, else none.
function M.triggerWanted(totals : {string : integer}) : integer
  return M.output(totals) > 0 and 1 or 0
end

-- The nearest site within `radius` of (x, y): its entity and distance, or nil.
function M.nearest(sites : {DepotRule.Site}, x : number, y : number, radius : number) : integer, number
  local best : integer = nil
  local bestDist : number = nil
  for _, s in ipairs(sites) do
    local d = math.sqrt((s.x - x) ^ 2 + (s.y - y) ^ 2)
    if d <= radius and (bestDist == nil or d < bestDist) then best, bestDist = s.entity, d end
  end
  return best, bestDist
end

return M
