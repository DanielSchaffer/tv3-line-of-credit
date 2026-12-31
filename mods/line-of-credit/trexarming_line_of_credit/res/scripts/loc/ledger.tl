-- PURE ledger for the Line of Credit: batches, draw, repay, month turn,
-- rollover, auto-draw, repay/draw ladders.
--
-- Must not reference `api`, `game` or any other engine global. Every
-- mutating function takes `state` and `now` (month index = year * 12 + month),
-- never modifies its input, and returns `newState, effects` on success or
-- `nil, errorMessage` on failure. `effects` is a list of money effects
-- `{ kind = "draw"|"payment"|"fee"|"repay", amount, interest, principal }`
-- for the engine adapter to book; `amount` is always a positive integer and
-- the adapter decides the sign (draw = income, the rest = expense).
--
-- All money values are whole dollars stored as integers.
local config = ug_require "config.tl" as LocConfig

local M : LocLedger = {} as LocLedger

M.STATE_VERSION = config.STATE_VERSION
M.AUTO_DRAW_COVER_WINDOW = 12 -- months

local floor = math.floor

local function round(x : number) : integer
  return floor(x + 0.5)
end

local function isPositiveInt(x : any) : boolean
  return type(x) == "number" and (x as number) > 0 and x == floor(x as number) and (x as number) < math.huge
end

local function deepCopy(v : any) : any
  if type(v) ~= "table" then return v end
  local out : {any : any} = {}
  for k, x in pairs(v as {any : any}) do out[k] = deepCopy(x) end
  return out
end

M.round = round
M.copy = deepCopy

-- ---------------------------------------------------------------- state --

function M.newState() : LocState
  return {
    version = M.STATE_VERSION,
    month = nil,          -- last month index processed
    line = nil,           -- { limit, ratePct, termMonths, graceMonths, tier }
    batches = {},         -- oldest first; this month's manual and auto batches (if any) are last
    nextBatchId = 1,
    autoDraw = { enabled = false, triggerBelow = 0, targetBalance = 0 },
    -- Month turn that most recently billed LoC payments, for detecting
    -- auto-draw refilling cash those payments drained.
    lastTurn = { month = nil, payments = 0, autoChecked = true },
    -- Months in which auto-draw covered LoC payments (rolling window).
    autoDrawCover = { months = {} },
    history = {
      points = 0,                -- credit-history points (§3.8)
      baseLoansRepaid = 0,
      locPrincipalRepaid = 0,    -- cumulative principal repaid on any LoC
      locPrincipalDrawn = 0,     -- cumulative principal drawn on any LoC
      -- Principal repaid from batches that have left grace (scheduled
      -- payments always qualify), minus principal drawn by auto-draw. Points come from passing multiples of
      -- the current limit; locLimitMultiples is the highest multiple credited.
      locCreditableRepaid = 0,
      locLimitMultiples = 0,
    },
  }
end

local migrations : {number : function({string : any}) : {string : any}} = {
  -- [n] = function(state) ... return state at version n + 1 end
}

-- Brings a stored state (possibly nil or from an older version) up to the
-- current version. Fills in fields missing from partially written states.
function M.migrate(state : any) : LocState, string
  if state == nil then return M.newState() end
  if type(state) ~= "table" then return nil, "state is not a table" end
  local s = deepCopy(state) as {string : any}
  s.version = s.version or 1
  if (s.version as number) > M.STATE_VERSION then
    return nil, "state version " .. tostring(s.version) .. " is newer than supported " .. M.STATE_VERSION
  end
  while (s.version as number) < M.STATE_VERSION do
    local step = migrations[s.version as number]
    if not step then return nil, "no migration from version " .. tostring(s.version) end
    s = step(s)
    s.version = (s.version as number) + 1
  end
  local fresh = M.newState() as any as {string : any}
  for k, v in pairs(fresh) do
    if s[k] == nil then s[k] = v end
  end
  for k, v in pairs(fresh.history as {string : any}) do
    if (s.history as {string : any})[k] == nil then (s.history as {string : any})[k] = v end
  end
  for _, k in ipairs({ "autoDraw", "lastTurn", "autoDrawCover" }) do
    for kk, v in pairs(fresh[k] as {string : any}) do
      if (s[k] as {string : any})[kk] == nil then (s[k] as {string : any})[kk] = v end
    end
  end
  return s as any as LocState
end

-- -------------------------------------------------------------- queries --

function M.totalOwed(state : LocState) : number
  local t : number = 0
  for _, b in ipairs(state.batches) do t = t + b.principalRemaining end
  return t
end

function M.totalInterestRemaining(state : LocState) : number
  local t : number = 0
  for _, b in ipairs(state.batches) do t = t + b.interestRemaining end
  return t
end

function M.available(state : LocState) : number
  if not state.line then return 0 end
  local a = state.line.limit - M.totalOwed(state)
  return a > 0 and a or 0
end

-- Payment a batch would make at its next billed month turn.
function M.batchPayment(b : LocBatch) : number, number, number
  if b.monthsRemaining <= 1 then
    return b.principalRemaining + b.interestRemaining, b.principalRemaining, b.interestRemaining
  end
  local p = round(b.principalRemaining / b.monthsRemaining)
  local i = round(b.interestRemaining / b.monthsRemaining)
  return p + i, p, i
end

-- Sum of payments due at the coming month turn (state.month + 1).
function M.minimumPayment(state : LocState) : number
  if state.month == nil then return 0 end
  local due = state.month + 1
  local t : number = 0
  for _, b in ipairs(state.batches) do
    if b.firstPayMonth <= due then t = t + (M.batchPayment(b)) end
  end
  return t
end

-- Earliest month index at which a batch still in grace makes its first
-- payment, or nil if no batch is in grace.
function M.nextGraceExit(state : LocState) : number
  local best : number
  local cur = state.month or -math.huge
  for _, b in ipairs(state.batches) do
    if b.firstPayMonth > cur and (best == nil or b.firstPayMonth < best) then
      best = b.firstPayMonth
    end
  end
  return best
end

function M.isInGrace(state : LocState, b : LocBatch) : boolean
  return state.month == nil or b.firstPayMonth > state.month
end

-- ---------------------------------------------------------------- ladders --

-- Round values 1/2/5 x 10^n that are >= 10% of total and < total; keep the
-- largest three, then append total ("Pay all" / "Draw all").
function M.ladder(total : number) : {number}
  local out : {number} = {}
  if not total or total <= 0 then return out end
  local steps : {number} = {}
  local mag = 1
  while mag < total do
    for _, m in ipairs({ 1, 2, 5 }) do
      local v = m * mag
      if v >= total * 0.1 and v < total then steps[#steps + 1] = v end
    end
    mag = mag * 10
  end
  for i = math.max(1, #steps - 2), #steps do out[#out + 1] = steps[i] end
  out[#out + 1] = total
  return out
end

-- Repay buttons: { amount, enabled, all }. Disabled when above cash.
function M.repayButtons(state : LocState, cash : number) : {LocButton}
  local out : {LocButton} = {}
  local amounts = M.ladder(M.totalOwed(state))
  for i, a in ipairs(amounts) do
    out[i] = { amount = a, enabled = cash ~= nil and a <= cash, all = i == #amounts }
  end
  return out
end

function M.drawButtons(state : LocState) : {LocButton}
  local out : {LocButton} = {}
  local amounts = M.ladder(M.available(state))
  for i, a in ipairs(amounts) do
    out[i] = { amount = a, enabled = true, all = i == #amounts }
  end
  return out
end

-- ------------------------------------------------------------- month turn --

-- Repaying a batch still in grace and auto-draw funding its own
-- payments earn nothing (see recordRepaid and doDraw).
local function creditHistory(s : LocState)
  local h = s.history
  if s.line and s.line.limit > 0 then
    local multiples = floor(h.locCreditableRepaid / s.line.limit)
    if multiples > h.locLimitMultiples then
      h.points = h.points + (multiples - h.locLimitMultiples)
      h.locLimitMultiples = multiples
    end
  end
end

-- `creditable` = the part of `principal` repaid from batches whose
-- firstPayMonth has been reached.
local function recordRepaid(s : LocState, principal : number, creditable : number)
  s.history.locPrincipalRepaid = s.history.locPrincipalRepaid + principal
  s.history.locCreditableRepaid = s.history.locCreditableRepaid + creditable
end

-- One month turn into month `m` (§3.4 steps 1-3; step 4, auto-draw, needs
-- cash and is done by M.autoDraw after the adapter books the payments).
local function monthTurn(s : LocState, m : number, effects : {LocEffect})
  -- 1. The previous month's batch closes implicitly: draws only join a batch
  --    whose drawMonth equals the current month.
  s.month = m
  -- 2. Bill every batch out of grace, oldest first.
  local keep : {LocBatch} = {}
  local billed : number = 0
  for _, b in ipairs(s.batches) do
    if b.firstPayMonth <= m then
      local amount, p, i = M.batchPayment(b)
      b.principalRemaining = b.principalRemaining - p
      b.interestRemaining = b.interestRemaining - i
      b.monthsRemaining = b.monthsRemaining - 1
      recordRepaid(s, p, p) -- billed batches are always closed
      billed = billed + amount
      if amount > 0 then
        effects[#effects + 1] = { kind = "payment", amount = amount, principal = p, interest = i, batchId = b.id, month = m }
      end
    end
    if b.monthsRemaining > 0 and (b.principalRemaining > 0 or b.interestRemaining > 0) then
      keep[#keep + 1] = b
    end
  end
  s.batches = keep
  s.lastTurn = { month = m, payments = billed, autoChecked = false }
  local recent : {number} = {}
  for _, cm in ipairs(s.autoDrawCover.months) do
    if cm > m - M.AUTO_DRAW_COVER_WINDOW then recent[#recent + 1] = cm end
  end
  s.autoDrawCover.months = recent
  -- 3. Credit history.
  creditHistory(s)
end

-- Processes every month turn from state.month + 1 up to `now`, one at a time.
-- The first call on a fresh state only records `now` as the current month.
function M.advanceTo(state : LocState, now : number) : LocState, {LocEffect} | string
  if type(now) ~= "number" or now ~= floor(now) then return nil, "invalid month" end
  local s = deepCopy(state) as LocState
  local effects : {LocEffect} = {}
  if s.month == nil then
    s.month = now
    return s, effects
  end
  if now < s.month then return nil, "time went backwards" end
  for m = s.month + 1, now do monthTurn(s, m, effects) end
  return s, effects
end

-- ---------------------------------------------------------- draw / repay --

local function prepare(state : LocState, now : number) : LocState, {LocEffect}, string
  local s, effects = M.advanceTo(state, now)
  if not s then return nil, nil, effects as string end
  return s, effects as {LocEffect}
end

-- Auto-draws go into their own batch with no grace, so auto-draw cannot
-- defer payments by refinancing them through grace.
local function currentBatch(s : LocState, auto : boolean) : LocBatch
  for i = #s.batches, 1, -1 do
    local b = s.batches[i]
    if b.drawMonth ~= s.month then break end
    if (b.auto or false) == auto then return b end
  end
  local line = s.line
  local grace = auto and 0 or line.graceMonths
  local b : LocBatch = {
    id = s.nextBatchId,
    drawMonth = s.month,
    principalRemaining = 0,
    interestRemaining = 0,
    monthsRemaining = line.termMonths,
    firstPayMonth = s.month + 1 + grace,
    ratePct = line.ratePct,
    termMonths = line.termMonths,
    graceMonths = grace,
    auto = auto or nil,
  }
  s.nextBatchId = s.nextBatchId + 1
  s.batches[#s.batches + 1] = b
  return b
end

local function doDraw(state : LocState, now : number, amount : number, opts : LocDrawOpts, auto : boolean) : LocState, {LocEffect} | string
  if not state.line then return nil, "no line of credit open" end
  if not isPositiveInt(amount) then return nil, "amount must be a positive whole number" end
  local s, effects, err = prepare(state, now)
  if not s then return nil, err end
  if amount > M.available(s) then return nil, "amount exceeds available credit" end
  local b = currentBatch(s, auto)
  s.history.locPrincipalDrawn = s.history.locPrincipalDrawn + amount
  if auto then
    s.history.locCreditableRepaid = s.history.locCreditableRepaid - amount
  end
  b.principalRemaining = b.principalRemaining + amount
  b.interestRemaining = b.interestRemaining + round(b.ratePct * amount)
  effects[#effects + 1] = { kind = "draw", amount = amount, principal = amount, interest = 0, batchId = b.id }
  local feePct = opts and opts.drawFeePct or 0
  if feePct > 0 then
    local fee = round(amount * feePct)
    if fee > 0 then effects[#effects + 1] = { kind = "fee", amount = fee, principal = 0, interest = 0 } end
  end
  return s, effects
end

-- opts.drawFeePct: fraction charged as an expense on top of the draw.
function M.draw(state : LocState, now : number, amount : number, opts : LocDrawOpts) : LocState, {LocEffect} | string
  return doDraw(state, now, amount, opts, false)
end

-- Applies `amount` to the oldest batches first. A fully repaid batch is
-- removed with its unbilled interest forgiven; a partially repaid batch keeps
-- monthsRemaining and loses interest in proportion to the principal repaid.
function M.repay(state : LocState, now : number, amount : number, cash : number) : LocState, {LocEffect} | string
  if not isPositiveInt(amount) then return nil, "amount must be a positive whole number" end
  local s, effects, err = prepare(state, now)
  if not s then return nil, err end
  if amount > M.totalOwed(s) then return nil, "amount exceeds total owed" end
  if cash == nil or amount > cash then return nil, "amount exceeds cash" end
  local left = amount
  local creditable : number = 0
  local keep : {LocBatch} = {}
  for _, b in ipairs(s.batches) do
    if left > 0 and b.principalRemaining > 0 then
      local P = b.principalRemaining
      local A = left < P and left or P
      b.principalRemaining = P - A
      b.interestRemaining = round(b.interestRemaining * ((P - A) / P))
      left = left - A
      if b.firstPayMonth <= s.month then creditable = creditable + A end
    end
    if b.principalRemaining > 0 or b.interestRemaining > 0 then
      keep[#keep + 1] = b
    end
  end
  s.batches = keep
  recordRepaid(s, amount, creditable)
  effects[#effects + 1] = { kind = "repay", amount = amount, principal = amount, interest = 0 }
  return s, effects
end

-- ------------------------------------------------------------- auto-draw --

function M.setAutoDraw(state : LocState, enabled : boolean, triggerBelow : number, targetBalance : number) : LocState, {LocEffect} | string
  if type(triggerBelow) ~= "number" or type(targetBalance) ~= "number"
      or triggerBelow < 0 or targetBalance ~= floor(targetBalance) or triggerBelow ~= floor(triggerBelow) then
    return nil, "trigger and target must be whole non-negative numbers"
  end
  if targetBalance <= triggerBelow then return nil, "target must be greater than trigger" end
  local s = deepCopy(state) as LocState
  s.autoDraw = { enabled = not not enabled, triggerBelow = triggerBelow, targetBalance = targetBalance }
  return s, {}
end

-- Amount auto-draw would take at this cash level (0 when not triggered).
function M.autoDrawAmount(state : LocState, cash : number) : number
  local ad = state.autoDraw
  if not state.line or not ad or not ad.enabled or cash == nil then return 0 end
  if cash >= ad.triggerBelow then return 0 end
  local want = ad.targetBalance - cash
  local avail = M.available(state)
  local amt = want < avail and want or avail
  amt = floor(amt)
  return amt > 0 and amt or 0
end

-- Draws per auto-draw settings. `cash` must already include the payments of
-- any month turn this call (or an earlier advanceTo) processed. Returns the
-- state and no new effects when nothing is drawn.
--
-- The first auto-draw check after a month turn that billed LoC payments
-- flags its draw `coversLoCPayments = true` when cash was only below the
-- trigger because of those payments, and records the month in the rolling
-- window read by M.autoDrawWarning.
function M.autoDraw(state : LocState, now : number, cash : number, opts : LocDrawOpts) : LocState, {LocEffect} | string
  local s, effects, err = prepare(state, now)
  if not s then return nil, err end
  local amt = M.autoDrawAmount(s, cash)
  local turn = s.lastTurn
  local firstCheckAfterTurn = turn.month == s.month and not turn.autoChecked
  turn.autoChecked = true
  if amt <= 0 then return s, effects end
  local covers = firstCheckAfterTurn and turn.payments > 0
    and cash + turn.payments >= s.autoDraw.triggerBelow
  local s2, e2 = doDraw(s, s.month, amt, opts, true)
  if not s2 then return nil, e2 end
  for _, e in ipairs(e2 as {LocEffect}) do
    if e.kind == "draw" then
      e.auto = true
      if covers then e.coversLoCPayments = true end
    end
    effects[#effects + 1] = e
  end
  if covers then
    local months = s2.autoDrawCover.months
    months[#months + 1] = s2.month
  end
  return s2, effects
end

-- Derived UI warning: `active` when auto-draw covered LoC payments this
-- month; `count` = months it did so within the last `window` months.
function M.autoDrawWarning(state : LocState, window : number) : LocAutoDrawWarning
  window = window or M.AUTO_DRAW_COVER_WINDOW
  local cur = state.month
  local count, active = 0, false
  if cur then
    for _, m in ipairs(state.autoDrawCover.months) do
      if m > cur - window and m <= cur then count = count + 1 end
      if m == cur then active = true end
    end
  end
  return { active = active, count = count, window = window }
end

-- ------------------------------------------------- open / close / rollover --

local function validTerms(terms : any) : boolean
  local t = terms as LocLine
  return type(terms) == "table" and isPositiveInt(t.limit) and type(t.ratePct) == "number" and t.ratePct >= 0
    and isPositiveInt(t.termMonths) and type(t.graceMonths) == "number" and t.graceMonths >= 0
    and t.graceMonths == floor(t.graceMonths)
end

local function lineFromTerms(t : LocLine) : LocLine
  return { limit = t.limit, ratePct = t.ratePct, termMonths = t.termMonths, graceMonths = t.graceMonths, tier = t.tier }
end

function M.openLine(state : LocState, now : number, terms : LocLine) : LocState, {LocEffect} | string
  if state.line then return nil, "a line of credit is already open" end
  if not validTerms(terms) then return nil, "invalid terms" end
  local s, effects, err = prepare(state, now)
  if not s then return nil, err end
  s.line = lineFromTerms(terms)
  return s, effects
end

function M.closeLine(state : LocState, now : number) : LocState, {LocEffect} | string
  if not state.line then return nil, "no line of credit open" end
  local s, effects, err = prepare(state, now)
  if not s then return nil, err end
  if M.totalOwed(s) > 0 then return nil, "line can only be closed when nothing is owed" end
  s.line = nil
  s.batches = {}
  return s, effects
end

-- Switches the open line to `terms`. Existing batches (including the current
-- month's open batch) are re-priced per `mode`; firstPayMonth never changes,
-- so batches in repayment get no new grace and batches in grace keep theirs.
--   keep_schedule: monthsRemaining unchanged,
--                  interest = newRate * principal * monthsRemaining / termMonths
--   respread:      monthsRemaining = newTerm, interest = newRate * principal
function M.rollover(state : LocState, now : number, terms : LocLine, mode : string) : LocState, {LocEffect} | string
  if not state.line then return nil, "no line of credit open" end
  if not validTerms(terms) then return nil, "invalid terms" end
  mode = mode or config.defaults.rolloverMode as string
  if not config.rolloverModes[mode] then return nil, "unknown rollover mode" end
  local s, effects, err = prepare(state, now)
  if not s then return nil, err end
  if terms.limit < M.totalOwed(s) then return nil, "total owed exceeds the new limit" end
  for _, b in ipairs(s.batches) do
    if mode == "respread" then
      b.monthsRemaining = terms.termMonths
      b.termMonths = terms.termMonths
      b.interestRemaining = round(terms.ratePct * b.principalRemaining)
    else
      b.interestRemaining = round(terms.ratePct * b.principalRemaining * b.monthsRemaining / b.termMonths)
    end
    b.ratePct = terms.ratePct
  end
  s.line = lineFromTerms(terms)
  return s, effects
end

-- ----------------------------------------------------------- base loans --

-- Called by the adapter when it detects a base-game loan was fully repaid.
function M.recordBaseLoanRepaid(state : LocState, count : number) : LocState, {LocEffect} | string
  local s = deepCopy(state) as LocState
  count = count or 1
  s.history.baseLoansRepaid = s.history.baseLoansRepaid + count
  s.history.points = s.history.points + count
  return s, {}
end

return M
