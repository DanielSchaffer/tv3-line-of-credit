local L = ug_require "/loc/ledger.tl"
local test, eq, ok, list, fails = T.test, T.eq, T.ok, T.list, T.fails

local M = 1000000
local MAR = 2026 * 12 + 2 -- month index of March (months 0-based)

local function mustOk(s, e)
  if s == nil then error("unexpected failure: " .. tostring(e), 2) end
  return s, e
end

local function line(terms)
  local t = { limit = 100 * M, ratePct = 0.06, termMonths = 60, graceMonths = 0, tier = 1 }
  for k, v in pairs(terms or {}) do t[k] = v end
  local s = mustOk(L.advanceTo(L.newState(), MAR))
  return mustOk(L.openLine(s, MAR, t))
end

local function sum(effects, kind, field)
  local t = 0
  for _, e in ipairs(effects) do
    if kind == nil or e.kind == kind then t = t + e[field or "amount"] end
  end
  return t
end

local function runToZero(s, from, limit)
  local all = {}
  local m = from
  while #s.batches > 0 do
    m = m + 1
    local e
    s, e = mustOk(L.advanceTo(s, m))
    for _, x in ipairs(e) do all[#all + 1] = x end
    if m - from > (limit or 1000) then error("did not pay off") end
  end
  return s, all, m
end

-- §3.3 batches --------------------------------------------------------------

test("draws in one month form one batch", function()
  local s = line()
  s = mustOk(L.draw(s, MAR, 10 * M))
  s = mustOk(L.draw(s, MAR, 5 * M))
  eq(#s.batches, 1)
  local b = s.batches[1]
  eq(b.principalRemaining, 15 * M)
  eq(b.interestRemaining, 900000)
  eq(b.monthsRemaining, 60)
  eq(b.drawMonth, MAR)
  eq(b.ratePct, 0.06); eq(b.termMonths, 60); eq(b.graceMonths, 0)
  eq(L.available(s), 85 * M)
end)

test("month turn closes batch; next month draws open a new one", function()
  local s = line()
  s = mustOk(L.draw(s, MAR, 10 * M))
  s = mustOk(L.advanceTo(s, MAR + 1))
  s = mustOk(L.draw(s, MAR + 1, 1 * M))
  eq(#s.batches, 2)
  eq(s.batches[2].drawMonth, MAR + 1)
  ok(s.batches[1].id ~= s.batches[2].id)
end)

local function firstPaymentMonth(grace)
  local s = line({ graceMonths = grace })
  s = mustOk(L.draw(s, MAR, 12 * M))
  eq(s.batches[1].firstPayMonth, MAR + 1 + grace)
  for m = MAR + 1, MAR + 1 + grace do
    local e
    s, e = mustOk(L.advanceTo(s, m))
    if #e > 0 then return m end
  end
end

test("payment start, grace 0: billed at the very next month turn", function()
  eq(firstPaymentMonth(0), MAR + 1)
end)

test("payment start, grace 1: one silent turn, then payment", function()
  eq(firstPaymentMonth(1), MAR + 2)
end)

test("payment start, grace 12: twelve silent turns, then payment", function()
  eq(firstPaymentMonth(12), MAR + 13)
end)

test("worked example: 60 payments of $265,000", function()
  local s = line()
  s = mustOk(L.draw(s, MAR, 10 * M))
  s = mustOk(L.draw(s, MAR, 5 * M))
  eq(L.minimumPayment(s), 265000)
  local _, effects, last = runToZero(s, MAR)
  eq(#effects, 60)
  for _, e in ipairs(effects) do
    eq(e.kind, "payment"); eq(e.amount, 265000); eq(e.principal, 250000); eq(e.interest, 15000)
  end
  eq(effects[1].month, MAR + 1)
  eq(last, MAR + 60)
end)

test("final payment takes the rounding remainder; totals exact", function()
  local s = line({ ratePct = 0.07, termMonths = 7 })
  s = mustOk(L.draw(s, MAR, 1000003))
  local interest = s.batches[1].interestRemaining
  eq(interest, 70000) -- round(0.07 * 1000003) = 70000.21
  local _, effects = runToZero(s, MAR)
  eq(#effects, 7)
  eq(sum(effects, "payment", "principal"), 1000003)
  eq(sum(effects, "payment", "interest"), interest)
  eq(sum(effects, "payment"), 1000003 + interest)
  local paid = 0
  for i = 1, 6 do
    ok(effects[i].principal == 142857 or effects[i].principal == 142858, "even split")
    paid = paid + effects[i].principal
  end
  eq(effects[7].principal, 1000003 - paid)
  for _, e in ipairs(effects) do eq(e.amount, math.floor(e.amount), "integer") end
end)

test("minimum payment sums active batches; next grace exit reported", function()
  local s = line({ graceMonths = 2, termMonths = 10, ratePct = 0 })
  s = mustOk(L.draw(s, MAR, 10 * M))
  eq(L.minimumPayment(s), 0)
  eq(L.nextGraceExit(s), MAR + 3)
  s = mustOk(L.advanceTo(s, MAR + 2))
  eq(L.minimumPayment(s), 1 * M)
  s = mustOk(L.draw(s, MAR + 2, 20 * M))
  eq(L.nextGraceExit(s), MAR + 3)
  s = mustOk(L.advanceTo(s, MAR + 3))
  eq(L.nextGraceExit(s), MAR + 5)
  eq(L.minimumPayment(s), 1 * M)
  s = mustOk(L.advanceTo(s, MAR + 4))
  eq(L.minimumPayment(s), 3 * M)
end)

-- §3.4 month turns ---------------------------------------------------------

test("missed month turns processed one at a time, in order", function()
  local s = line({ termMonths = 12, ratePct = 0 })
  s = mustOk(L.draw(s, MAR, 12 * M))
  local s2, e = mustOk(L.advanceTo(s, MAR + 5))
  eq(#e, 5)
  for i, x in ipairs(e) do eq(x.month, MAR + i); eq(x.amount, 1 * M) end
  eq(s2.batches[1].monthsRemaining, 7)
  eq(s2.month, MAR + 5)
  -- idempotent: re-advancing to the same month does nothing
  local s3, e3 = mustOk(L.advanceTo(s2, MAR + 5))
  eq(#e3, 0); eq(s3.batches[1].monthsRemaining, 7)
  fails(nil, L.advanceTo(s2, MAR + 4))
end)

test("oldest batches billed first", function()
  local s = line({ termMonths = 10, ratePct = 0 })
  s = mustOk(L.draw(s, MAR, 10 * M))
  s = mustOk(L.advanceTo(s, MAR + 1))
  s = mustOk(L.draw(s, MAR + 1, 20 * M))
  local _, e = mustOk(L.advanceTo(s, MAR + 2))
  eq(#e, 2)
  eq(e[1].batchId, s.batches[1].id); eq(e[2].batchId, s.batches[2].id)
end)

test("functions do not mutate their input state", function()
  local s = line()
  local before = L.copy(s)
  mustOk(L.draw(s, MAR, 1 * M))
  mustOk(L.advanceTo(s, MAR + 3))
  eq(#s.batches, #before.batches)
  eq(s.month, before.month)
end)

-- §3.5 draws and repayments -------------------------------------------------

test("draw: effect, limit enforced, integer amounts only", function()
  local s = line({ limit = 10 * M })
  local s2, e = mustOk(L.draw(s, MAR, 4 * M))
  eq(#e, 1); eq(e[1].kind, "draw"); eq(e[1].amount, 4 * M); eq(e[1].principal, 4 * M)
  fails("available", L.draw(s2, MAR, 6 * M + 1))
  mustOk(L.draw(s2, MAR, 6 * M))
  fails("whole", L.draw(s, MAR, 1.5))
  fails("invalid month", L.draw(s, MAR + 0.5, 1)) -- the message from advanceTo reaches the caller
  fails(nil, L.draw(s, MAR, 0))
  fails(nil, L.draw(s, MAR, -5))
  fails("no line", L.draw(L.newState(), MAR, 1))
end)

test("draw that crosses a month turn returns pending payments too", function()
  local s = line({ termMonths = 10, ratePct = 0 })
  s = mustOk(L.draw(s, MAR, 10 * M))
  local s2, e = mustOk(L.draw(s, MAR + 1, 1 * M))
  eq(#e, 2); eq(e[1].kind, "payment"); eq(e[2].kind, "draw")
  eq(#s2.batches, 2)
end)

test("draw fee is an expense and not added to principal", function()
  local s = line()
  local s2, e = mustOk(L.draw(s, MAR, 10 * M, { drawFeePct = 0.01 }))
  eq(#e, 2); eq(e[2].kind, "fee"); eq(e[2].amount, 100000)
  eq(s2.batches[1].principalRemaining, 10 * M)
  eq(L.available(s2), 90 * M)
end)

test("repay: oldest first across batches including the open one", function()
  local s = line({ ratePct = 0.06, termMonths = 60, graceMonths = 3 })
  s = mustOk(L.draw(s, MAR, 10 * M))
  s = mustOk(L.advanceTo(s, MAR + 1))
  s = mustOk(L.draw(s, MAR + 1, 10 * M))
  s = mustOk(L.advanceTo(s, MAR + 2))
  s = mustOk(L.draw(s, MAR + 2, 10 * M)) -- current open batch
  local s2, e = mustOk(L.repay(s, MAR + 2, 25 * M, 100 * M))
  eq(#e, 1); eq(e[1].kind, "repay"); eq(e[1].amount, 25 * M)
  eq(#s2.batches, 1)
  eq(s2.batches[1].drawMonth, MAR + 2)
  eq(s2.batches[1].principalRemaining, 5 * M)
  eq(s2.batches[1].interestRemaining, 300000)
  eq(L.available(s2), 95 * M)
  -- repaying everything clears the open batch too
  local s3 = mustOk(L.repay(s2, MAR + 2, 5 * M, 100 * M))
  eq(#s3.batches, 0); eq(L.totalOwed(s3), 0)
  -- a draw after that in the same month opens a fresh batch
  local s4 = mustOk(L.draw(s3, MAR + 2, 1 * M))
  eq(#s4.batches, 1); eq(s4.batches[1].principalRemaining, 1 * M)
end)

test("repay limited by cash and total owed", function()
  local s = line()
  s = mustOk(L.draw(s, MAR, 10 * M))
  fails("cash", L.repay(s, MAR, 5 * M, 4 * M))
  fails("owed", L.repay(s, MAR, 11 * M, 100 * M))
  fails("cash", L.repay(s, MAR, 1 * M, nil))
end)

test("partial repay forgives interest proportionally; months unchanged", function()
  local s = line({ ratePct = 0.06, termMonths = 60 })
  s = mustOk(L.draw(s, MAR, 15 * M))
  s = mustOk(L.advanceTo(s, MAR + 10)) -- 10 payments of 250k + 15k
  local b = s.batches[1]
  eq(b.principalRemaining, 12500000); eq(b.interestRemaining, 750000); eq(b.monthsRemaining, 50)
  local s2 = mustOk(L.repay(s, MAR + 10, 5 * M, 100 * M))
  b = s2.batches[1]
  eq(b.principalRemaining, 7500000)
  eq(b.interestRemaining, 450000) -- 750000 * 7.5 / 12.5
  eq(b.monthsRemaining, 50)
  eq(L.minimumPayment(s2), 150000 + 9000)
  local _, effects = runToZero(s2, MAR + 10)
  eq(sum(effects, "payment", "principal"), 7500000)
  eq(sum(effects, "payment", "interest"), 450000)
end)

-- ladders --------------------------------------------------------------------

test("ladder: $50M owed -> 5M/10M/20M/50M", function()
  list(L.ladder(50 * M), { 5 * M, 10 * M, 20 * M, 50 * M })
end)

test("ladder: owed exactly a round number", function()
  list(L.ladder(10 * M), { 1 * M, 2 * M, 5 * M, 10 * M })
  list(L.ladder(20 * M), { 2 * M, 5 * M, 10 * M, 20 * M })
end)

test("ladder: owed below $1M and odd amounts", function()
  list(L.ladder(300000), { 50000, 100000, 200000, 300000 })
  list(L.ladder(37500000), { 5 * M, 10 * M, 20 * M, 37500000 })
  list(L.ladder(1), { 1 })
  list(L.ladder(0), {})
  ok(#L.ladder(999999999) <= 5)
end)

test("repay buttons greyed above cash, including when cash < smallest step", function()
  local s = line()
  s = mustOk(L.draw(s, MAR, 50 * M))
  local b = L.repayButtons(s, 12 * M)
  eq(#b, 4)
  eq(b[1].enabled, true); eq(b[2].enabled, true); eq(b[3].enabled, false); eq(b[4].enabled, false)
  eq(b[4].all, true); eq(b[4].amount, 50 * M)
  for _, x in ipairs(L.repayButtons(s, 1000)) do eq(x.enabled, false) end
end)

test("draw buttons use available credit", function()
  local s = line({ limit = 100 * M })
  s = mustOk(L.draw(s, MAR, 50 * M))
  local amounts = {}
  for i, x in ipairs(L.drawButtons(s)) do amounts[i] = x.amount end
  list(amounts, { 5 * M, 10 * M, 20 * M, 50 * M })
  eq(#L.drawButtons(L.newState()), 0)
end)

-- auto-draw ------------------------------------------------------------------

test("auto-draw settings: target must exceed trigger", function()
  local s = line()
  fails("greater", L.setAutoDraw(s, true, 20 * M, 5 * M))
  fails("greater", L.setAutoDraw(s, true, 5 * M, 5 * M))
  local s2 = mustOk(L.setAutoDraw(s, true, 5 * M, 20 * M))
  eq(s2.autoDraw.triggerBelow, 5 * M); eq(s2.autoDraw.targetBalance, 20 * M)
end)

test("auto-draw math", function()
  local s = mustOk(L.setAutoDraw(line({ limit = 100 * M }), true, 5 * M, 20 * M))
  eq(L.autoDrawAmount(s, 6 * M), 0)
  eq(L.autoDrawAmount(s, 5 * M), 0)
  eq(L.autoDrawAmount(s, 4 * M), 16 * M)
  eq(L.autoDrawAmount(s, -3 * M), 23 * M)
  local s2, e = mustOk(L.autoDraw(s, MAR, 4 * M))
  eq(#e, 1); eq(e[1].kind, "draw"); eq(e[1].auto, true); eq(e[1].amount, 16 * M)
  eq(L.available(s2), 84 * M)
  local off = mustOk(L.setAutoDraw(s, false, 5 * M, 20 * M))
  eq(L.autoDrawAmount(off, 0), 0)
end)

test("auto-draw with a limit too small to reach the target", function()
  local s = mustOk(L.setAutoDraw(line({ limit = 10 * M }), true, 5 * M, 20 * M))
  s = mustOk(L.draw(s, MAR, 7 * M))
  eq(L.autoDrawAmount(s, 1 * M), 3 * M)
  local s2, e = mustOk(L.autoDraw(s, MAR, 1 * M))
  eq(e[1].amount, 3 * M); eq(L.available(s2), 0)
  local _, e3 = mustOk(L.autoDraw(s2, MAR, 1 * M))
  eq(#e3, 0)
end)

test("auto-draw after a month-turn payment pushes cash below trigger", function()
  local s = mustOk(L.setAutoDraw(line({ ratePct = 0, termMonths = 10 }), true, 5 * M, 20 * M))
  s = mustOk(L.draw(s, MAR, 20 * M))
  local cash = 6 * M
  local s2, e = mustOk(L.advanceTo(s, MAR + 1))
  cash = cash - sum(e, "payment") -- 4M
  local s3, e2 = mustOk(L.autoDraw(s2, MAR + 1, cash))
  eq(e2[1].amount, 16 * M)
  eq(s3.batches[#s3.batches].drawMonth, MAR + 1)
end)

test("auto-draw batches have no grace; manual draws keep the line's grace", function()
  local s = mustOk(L.setAutoDraw(line({ graceMonths = 6, ratePct = 0, termMonths = 10 }), true, 5 * M, 20 * M))
  s = mustOk(L.draw(s, MAR, 10 * M))
  s = mustOk(L.autoDraw(s, MAR, 0))
  s = mustOk(L.draw(s, MAR, 1 * M))
  s = mustOk(L.autoDraw(s, MAR, 1 * M))
  eq(#s.batches, 2)
  local manual, auto = s.batches[1], s.batches[2]
  eq(manual.auto, nil); eq(manual.graceMonths, 6); eq(manual.firstPayMonth, MAR + 7)
  eq(manual.principalRemaining, 11 * M)
  eq(auto.auto, true); eq(auto.graceMonths, 0); eq(auto.firstPayMonth, MAR + 1)
  eq(auto.principalRemaining, 39 * M)
  local _, e = mustOk(L.advanceTo(s, MAR + 1))
  eq(#e, 1); eq(e[1].batchId, auto.id)
  eq(L.nextGraceExit(s), MAR + 1)
end)

test("auto-draw warning: flags a draw caused by LoC payments; rolling count", function()
  local s = mustOk(L.setAutoDraw(line({ ratePct = 0, termMonths = 10 }), true, 5 * M, 6 * M))
  s = mustOk(L.draw(s, MAR, 20 * M))
  eq(L.autoDrawWarning(s).count, 0)
  -- 2M payment takes cash from 6M to 4M: covered
  local cash = 6 * M
  local s2, e = mustOk(L.advanceTo(s, MAR + 1))
  cash = cash - sum(e, "payment")
  local s3, e2 = mustOk(L.autoDraw(s2, MAR + 1, cash))
  eq(e2[1].coversLoCPayments, true)
  local w = L.autoDrawWarning(s3)
  eq(w.active, true); eq(w.count, 1); eq(w.window, 12)
  -- a later daily check in the same month is not attributed to payments
  local _, e3 = mustOk(L.autoDraw(s3, MAR + 1, 1 * M))
  eq(e3[1].coversLoCPayments, nil)
  -- advanceTo + autoDraw in one call also detects it
  local s4, e4 = mustOk(L.autoDraw(s3, MAR + 2, 6 * M - 2 * M))
  eq(e4[1].kind, "payment")
  local d = e4[#e4]
  eq(d.kind, "draw"); eq(d.coversLoCPayments, true)
  eq(L.autoDrawWarning(s4).count, 2)
  -- the warning clears next month and the count rolls off after the window
  local s5 = mustOk(L.advanceTo(s4, MAR + 3))
  eq(L.autoDrawWarning(s5).active, false); eq(L.autoDrawWarning(s5).count, 2)
  local s6 = mustOk(L.advanceTo(s5, MAR + 13))
  eq(L.autoDrawWarning(s6).count, 1)
  local s7 = mustOk(L.advanceTo(s6, MAR + 14))
  eq(L.autoDrawWarning(s7).count, 0); eq(#s7.autoDrawCover.months, 0)
end)

test("auto-draw warning: not flagged when cash was below trigger anyway", function()
  local s = mustOk(L.setAutoDraw(line({ ratePct = 0, termMonths = 10 }), true, 5 * M, 6 * M))
  s = mustOk(L.draw(s, MAR, 20 * M))
  local s2, e = mustOk(L.advanceTo(s, MAR + 1))
  local cash = 3 * M - sum(e, "payment") -- 3M + 2M payment < 5M trigger
  local s3, e2 = mustOk(L.autoDraw(s2, MAR + 1, cash))
  eq(e2[1].coversLoCPayments, nil)
  eq(L.autoDrawWarning(s3).count, 0)
end)

-- rollover -------------------------------------------------------------------

local function rolloverFixture()
  -- batch A: drawn MAR, grace 0, in repayment; batch B: drawn MAR+2, grace 3, still in grace
  local s = line({ ratePct = 0.06, termMonths = 60, graceMonths = 0 })
  s = mustOk(L.draw(s, MAR, 12 * M))
  s = mustOk(L.advanceTo(s, MAR + 2)) -- two payments made on A
  s = mustOk(L.rollover(s, MAR + 2, { limit = 100 * M, ratePct = 0.06, termMonths = 60, graceMonths = 3 }))
  s = mustOk(L.draw(s, MAR + 2, 6 * M))
  s = mustOk(L.advanceTo(s, MAR + 3))
  return s
end

test("rollover keep_schedule", function()
  local s = rolloverFixture()
  local a, b = s.batches[1], s.batches[2]
  eq(a.monthsRemaining, 57); eq(a.principalRemaining, 11400000)
  eq(b.monthsRemaining, 60); eq(b.firstPayMonth, MAR + 6)
  local s2 = mustOk(L.rollover(s, MAR + 3, { limit = 50 * M, ratePct = 0.04, termMonths = 96, graceMonths = 6 }, "keep_schedule"))
  a, b = s2.batches[1], s2.batches[2]
  eq(a.monthsRemaining, 57)
  eq(a.interestRemaining, L.round(0.04 * 11400000 * 57 / 60))
  eq(a.firstPayMonth, MAR + 1)
  eq(b.monthsRemaining, 60)
  eq(b.interestRemaining, L.round(0.04 * 6 * M))
  eq(b.firstPayMonth, MAR + 6)
  eq(s2.line.limit, 50 * M); eq(s2.line.ratePct, 0.04)
  -- new draws use the new terms
  local s3 = mustOk(L.draw(s2, MAR + 3, 1 * M))
  local c = s3.batches[3]
  eq(c.termMonths, 96); eq(c.graceMonths, 6); eq(c.firstPayMonth, MAR + 10); eq(c.interestRemaining, 40000)
end)

test("rollover respread", function()
  local s = rolloverFixture()
  local s2 = mustOk(L.rollover(s, MAR + 3, { limit = 50 * M, ratePct = 0.04, termMonths = 96, graceMonths = 6 }, "respread"))
  local a, b = s2.batches[1], s2.batches[2]
  eq(a.monthsRemaining, 96); eq(a.interestRemaining, L.round(0.04 * 11400000))
  eq(a.firstPayMonth, MAR + 1) -- no new grace for batches in repayment
  eq(b.monthsRemaining, 96); eq(b.firstPayMonth, MAR + 6)
  local _, e = mustOk(L.advanceTo(s2, MAR + 4))
  eq(#e, 1); eq(e[1].principal, L.round(11400000 / 96))
  local _, all = runToZero(s2, MAR + 3)
  eq(sum(all, "payment", "principal"), 11400000 + 6 * M)
end)

test("rollover blocked when owed exceeds the new limit", function()
  local s = rolloverFixture()
  fails("limit", L.rollover(s, MAR + 3, { limit = 10 * M, ratePct = 0.04, termMonths = 96, graceMonths = 6 }))
  fails("mode", L.rollover(s, MAR + 3, { limit = 50 * M, ratePct = 0.04, termMonths = 96, graceMonths = 6 }, "bogus"))
end)

-- open / close ---------------------------------------------------------------

test("open one line at a time; close only when nothing owed", function()
  local s = line()
  fails("already", L.openLine(s, MAR, { limit = 1, ratePct = 0, termMonths = 1, graceMonths = 0 }))
  s = mustOk(L.draw(s, MAR, 1 * M))
  fails("owed", L.closeLine(s, MAR))
  s = mustOk(L.repay(s, MAR, 1 * M, 2 * M))
  s = mustOk(L.closeLine(s, MAR))
  eq(s.line, nil)
  fails("invalid", L.openLine(s, MAR, { limit = 1.5, ratePct = 0, termMonths = 1, graceMonths = 0 }))
end)

-- credit history -------------------------------------------------------------

test("history: drawing 1/3 of the limit and repaying it three times earns a point", function()
  local s = line({ limit = 30 * M, ratePct = 0, termMonths = 60 })
  local m = MAR
  for round = 1, 3 do
    s = mustOk(L.draw(s, m, 10 * M))
    s = mustOk(L.advanceTo(s, m + 1))
    s = mustOk(L.repay(s, m + 1, L.totalOwed(s), 100 * M))
    s = mustOk(L.advanceTo(s, m + 2))
    eq(s.history.points, round == 3 and 1 or 0, "round " .. round)
    m = m + 2
  end
  eq(s.history.locLimitMultiples, 1)
  s = mustOk(L.recordBaseLoanRepaid(s))
  eq(s.history.points, 2); eq(s.history.baseLoansRepaid, 1)
end)

test("history: scheduled payments count toward points", function()
  local s = line({ limit = 10 * M, ratePct = 0, termMonths = 1 })
  s = mustOk(L.draw(s, MAR, 10 * M))
  s = mustOk(L.advanceTo(s, MAR + 1))
  eq(s.history.locCreditableRepaid, 10 * M); eq(s.history.points, 1)
end)

test("history: same-month draw and repay earns nothing", function()
  local s = line({ limit = 10 * M, ratePct = 0, termMonths = 60 })
  for m = MAR, MAR + 11 do
    s = mustOk(L.draw(s, m, 10 * M))
    s = mustOk(L.repay(s, m, 10 * M, 100 * M))
    s = mustOk(L.advanceTo(s, m + 1))
  end
  eq(s.history.locPrincipalRepaid, 120 * M)
  eq(s.history.locCreditableRepaid, 0)
  eq(s.history.points, 0)
end)

test("history: grace 3 - repaying during grace earns nothing, after grace counts", function()
  local s = line({ limit = 10 * M, ratePct = 0, termMonths = 60, graceMonths = 3 })
  s = mustOk(L.draw(s, MAR, 10 * M))           -- firstPayMonth = MAR + 4
  eq(s.batches[1].firstPayMonth, MAR + 4)
  s = mustOk(L.advanceTo(s, MAR + 3))          -- closed, still in grace
  s = mustOk(L.repay(s, MAR + 3, 5 * M, 100 * M))
  eq(s.history.locCreditableRepaid, 0)
  s = mustOk(L.advanceTo(s, MAR + 4))          -- left grace, first payment billed
  local billed = s.history.locCreditableRepaid
  ok(billed > 0, "scheduled payment counts")
  s = mustOk(L.repay(s, MAR + 4, L.totalOwed(s), 100 * M))
  eq(s.history.locCreditableRepaid, 5 * M)
  s = mustOk(L.advanceTo(s, MAR + 5))
  eq(s.history.points, 0)
end)

test("history: grace snapshot per batch, not the line's current grace", function()
  local s = line({ limit = 100 * M, ratePct = 0, termMonths = 60, graceMonths = 3 })
  s = mustOk(L.draw(s, MAR, 10 * M))
  s = mustOk(L.rollover(s, MAR, { limit = 100 * M, ratePct = 0, termMonths = 60, graceMonths = 0 }))
  s = mustOk(L.advanceTo(s, MAR + 1))
  s = mustOk(L.repay(s, MAR + 1, 10 * M, 100 * M))
  eq(s.history.locCreditableRepaid, 0)
end)

test("history: repay spanning a batch out of grace and the open batch counts only the former", function()
  local s = line({ limit = 100 * M, ratePct = 0, termMonths = 60 })
  s = mustOk(L.draw(s, MAR, 4 * M))
  s = mustOk(L.advanceTo(s, MAR + 1))
  local billed = s.history.locCreditableRepaid
  s = mustOk(L.draw(s, MAR + 1, 6 * M))
  s = mustOk(L.repay(s, MAR + 1, L.totalOwed(s), 100 * M))
  eq(s.history.locCreditableRepaid, 4 * M)
  ok(billed > 0)
end)

test("history: auto-draw funding its own payments earns nothing", function()
  local s = mustOk(L.setAutoDraw(line({ limit = 20 * M, ratePct = 0, termMonths = 2 }), true, 5 * M, 6 * M))
  s = mustOk(L.draw(s, MAR, 20 * M))
  local cash = 5 * M
  for m = MAR + 1, MAR + 24 do
    local e
    s, e = mustOk(L.advanceTo(s, m))
    cash = cash - sum(e, "payment")
    s, e = mustOk(L.autoDraw(s, m, cash))
    cash = cash + sum(e, "draw")
  end
  ok(s.history.locPrincipalRepaid >= 40 * M, "gross repaid passed two limits")
  ok(s.history.locCreditableRepaid <= 20 * M)
  eq(s.history.points, 0)
end)

-- state / migration ----------------------------------------------------------

test("new state is versioned", function()
  eq(L.newState().version, L.STATE_VERSION)
  eq(L.STATE_VERSION, 1)
end)

test("migration from version 1 and nil; rejects future versions", function()
  local s = line()
  s = mustOk(L.draw(s, MAR, 3 * M))
  local m = mustOk(L.migrate(s))
  eq(m.version, L.STATE_VERSION)
  eq(m.batches[1].principalRemaining, 3 * M)
  eq(L.migrate(nil).version, L.STATE_VERSION)
  -- partial v1 state (e.g. written before a field existed) gets defaults
  local partial = mustOk(L.migrate({ version = 1, batches = {}, history = { points = 4 } }))
  eq(partial.history.points, 4); eq(partial.history.locPrincipalRepaid, 0)
  eq(partial.autoDraw.enabled, false); eq(partial.nextBatchId, 1)
  eq(partial.history.locCreditableRepaid, 0); eq(partial.history.locLimitMultiples, 0); eq(#partial.autoDrawCover.months, 0)
  eq(partial.lastTurn.autoChecked, true)
  local unversioned = mustOk(L.migrate({ batches = {} }))
  eq(unversioned.version, L.STATE_VERSION)
  fails("newer", L.migrate({ version = L.STATE_VERSION + 1 }))
end)

-- purity -----------------------------------------------------------------------

test("pure modules reference no engine globals", function()
  local here = (arg and arg[0] and arg[0]:match("^(.*[/\\])")) or "./"
  local scriptDir = here .. "../danielschaffer_line_of_credit/res/scripts/loc/"
  for _, name in ipairs({ "ledger", "config" }) do
    local f = assert(io.open(scriptDir .. name .. ".tl"))
    local src = f:read("*a"):gsub("%-%-[^\n]*", "")
    f:close()
    for _, g in ipairs({ "api", "game" }) do
      ok(not src:find("%f[%w_]" .. g .. "%f[^%w_]"), name .. ".tl references " .. g)
    end
  end
end)
