# Finance: journal, account, and base loans

Evidence: read from the installed game's files (`loan.script.tl`, `loan_util.tl`, `api/tealdef/api/cmd.d.tl`) and the tf3-docs reference. Not tested in game unless marked.

## Journal entries

**Types** (`base/tealdef/scripts/journal.d.tl`):

| `JournalEntry.Type` | Typical use |
|---------------------|-------------|
| `LOAN` | Loan principal taken or repaid |
| `INTEREST` | Loan interest |
| `CONSTRUCTION`, `ACQUISITION`, `MAINTENANCE`, `INCOME`, `OTHER`, `SUBSIDY` | Other finance categories |

Each entry has `time : number`, `amount : number`, and `category : Category` (with nested subcategories per type).

### Booking API

```text
api.cmd.makeJournalBookAssetCmd(player, entry, position?) → Command
api.cmd.sendCommand(cmd [, callback])
```

- **Data:** `JournalBookAssetCommandData` — `playerEntity`, `journalEntry`, `position` (`Vec3f`, often `(0,0,0)`). See `api/tealdef/api/cmd.d.tl`.
- **From engine `update` / `handleEvent`:** commands run immediately.
- **From GUI:** commands are deferred to the next simulation step (see [events.md](events.md)).

### Base loan journal convention

Base loan script sets `time = -1` on all loan/interest bookings (`game_mechanics/finance/loan.script.tl`, lines 94–98, 135, 174).

Helper pattern (`game_mechanics/finance/loan_util.tl`):

```lua
-- paraphrased
entry = api.type.JournalEntry.new()
entry.amount = amount
entry.time = time
entry.category.type = api.type.JournalEntry.Type.LOAN  -- or INTEREST
```

## Player account

`Engine.Component.Account` on the player entity (`api/tealdef/api/engine.d.tl`):

| Field | Meaning |
|-------|---------|
| `balance` | Cash (integer dollars) |
| `loan` | Debt aggregate (integer; sign as exposed by finances UI) |

No command writes `loan` directly. Base loans keep authoritative state in game-script state and only book `LOAN` / `INTEREST` journal lines.

**Inferred (High):** Finances "Debt", debt charts, and company value track base loans, so the engine likely derives `Account.loan` from `LOAN` journal history. **LIVE:** confirm journal `LOAN` entries move `Account.loan` and the debt chart.

**Balance read:** `api.engine.util.finance.getPlayersBalance(player)` returns an integer, or **`nil` when money is infinite** (`api/tealdef/api/engine/util.d.tl`). Base loan `update` skips accounting when balance is `nil` (`loan.script.tl:47–50`).

## Base loan game script

**Resource:** `::/game_mechanics/finance/loan.gs`  
**State type:** `LoanTable` (`game_mechanics/finance/loan.d.tl`)

```text
LoanTable { availableLoans, obtainedLoans, freeId }
Loan { type, amount, duration, percentage, lastPayDay, timesPaid, birthDay, cooldownUntil, id }
```

**Read state:**

```text
entity = api.engine.system.gameScriptSystem.getEntityForGameScript(
  "::/game_mechanics/finance/loan.gs")
gs = api.engine.getComponent(entity, api.type.ComponentType.GAME_SCRIPT)
loanTable = gs.state
```

### Offers

- Four `availableLoans` slots labelled Small / Medium / Large / ExtraLarge. A new game fills each slot with a **random** size class under that label (`loan_util.createAvailableLoans`, `loan_util.tl:60–74`).
- A slot is re-created after half a game year (`birthDay + getDefaultYearDuration()/2`) or when `cooldownUntil < gameTime`. The new offer takes the class named by the slot's **label**, so after its first renewal a "Small" slot is a real small loan (`loan.script.tl:59–78`).
- Taking a loan replaces that slot with `{ type, cooldownUntil }` only (no `amount`) until `cooldownUntil`, which is 4–8 game months later (`loan.script.tl:148–151`).
- Size classes (`loan_util.tl:12–58`; amounts in millions, × the year multiplier below):

  | Class | Amount | Term | Total interest |
  |-------|--------|------|----------------|
  | Small | 5–10 | 1–5 years | 3–5 % |
  | Medium | 15–25 | 3–8 years | 5–8 % |
  | Large | 30–50 | 5–12 years | 8–10 % |
  | ExtraLarge | 40–60 | 10–24 years | 10–12 % |

  The `Custom` type exists in `LoanType` and is not offered.
- Max **4** simultaneous `obtainedLoans` (`loan_util.maximalObtainableLoans = 4`).
- Amount scales by year via `adjustMultiplier` (`loan_util.tl`: ×0.4 at 1900 → ×2.4 at 2020). Difficulty does not affect amounts.

### Interest semantics

`percentage` is **total** interest over the full term, not an annual rate.

- `numberOfMonths = round(duration / getDefaultMonthDuration())`
- Monthly principal ≈ `amount / numberOfMonths`; monthly interest ≈ `percentage * (amount / numberOfMonths)`
- Total interest ≈ `round(amount * percentage)` (`getMonthlyLoanAndInterestWithErrors`, `loan_util.tl:126–135`)
- Rounding residuals on the **last** payment (`loan.script.tl:93–95`)

### Billing schedule

In `loan.script.tl` `update` (when `dt != 0` and balance is not nil):

- `timeStep = duration / numberOfMonths`
- Payment due when `lastPayDay + timeStep <= gameTime`; then `lastPayDay = gameTime` (drift up to one step per payment)
- `createNewObtainedLoan` sets `lastPayDay = gameTime` at obtain time (`loan_util.tl:92`)

Uses simulation `gameTime`, not wall clock.

### Early repayment

`Repay` books `LOAN −remainingPrincipal` with `time = -1`; remaining interest booking is commented out (`loan.script.tl:178–185`). `loan_util.getFullLoanAndInterestPayBack(loan)` returns the remaining principal and the remaining interest; only the principal is booked. GUI enables repay when `remainingPrincipal <= balance`.

### Loan GUI events

```text
api.cmd.makeScriptingSendEventCmd("", "Loan", "Obtain"|"Repay", { availedLoan, obtainedLoan })
```

Handler requires `id == "Loan"` and subscribed name `Obtain` / `Repay`. See [events.md](events.md).

## Finances UI

Rows include "New Loans", "Principal Repayment", "Loan Interest", "Bank Account", "Debt" (`finances_table.tl`, `finances_charts.tl`). Loans tab hidden when `getPlayersBalance == nil` (`account.tl:14–17`).