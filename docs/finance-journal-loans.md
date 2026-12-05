# Finance: journal, account, and base loans

## Journal entries

**Types** (`base/tealdef/scripts/journal.d.tl`):

| `JournalEntry.Type` | LoC use |
|---------------------|---------|
| `LOAN` | Draws (`+amount`) and principal repayments (`−amount`) |
| `INTEREST` | Billed interest (`−amount`) |
| `OTHER` | Draw fees (mod design choice) |
| `CONSTRUCTION`, `ACQUISITION`, `MAINTENANCE`, `INCOME`, `SUBSIDY` | Not used by LoC |

Each entry has `time : number`, `amount : number`, and `category : Category` (with nested subcategories per type).

### Booking API

```text
api.cmd.makeJournalBookAssetCmd(player, entry, position?) → Command
api.cmd.sendCommand(cmd [, callback])
```

- **Data:** `JournalBookAssetCommandData` — `playerEntity`, `journalEntry`, `position` (`Vec3f`, often `(0,0,0)`). See `api/tealdef/api/cmd.d.tl`.
- **From engine `update` / `handleEvent`:** commands run immediately.
- **From GUI:** commands are deferred to the next simulation step (see [events.md](events.md)).

### LoC convention (matches base loans)

Base loan script always sets `time = -1` on entries (`game_mechanics/finance/loan.script.tl`, lines 94–98, 134, 174). LoC should do the same.

Helper pattern in base (`game_mechanics/finance/loan_util.tl`):

```lua
-- paraphrased
entry = api.type.JournalEntry.new()
entry.amount = amount
entry.time = time
entry.category.type = api.type.JournalEntry.Type.LOAN  -- or INTEREST
```

## Player account (read-only debt signal)

`Engine.Component.Account` on the player entity (`api/tealdef/api/engine.d.tl`):

| Field | Meaning |
|-------|---------|
| `balance` | Cash (integer dollars) |
| `loan` | Debt aggregate (integer; sign as exposed by finances UI) |

There is no command that writes `loan` directly. Base loans keep authoritative state in game-script state and only book `LOAN` / `INTEREST` journal lines.

**Inferred (High):** Finances "Debt", debt charts, and company value all track base loans, so the engine derives `Account.loan` (and chart debt) from `LOAN` journal history. LoC draws/repays should update the same aggregates. **LIVE:** confirm `LOAN ±X` moves `Account.loan` and the debt chart in one session.

**Balance read:** `api.engine.util.finance.getPlayersBalance(player)` returns an integer, or **`nil` when money is infinite** ("won the lottery"; `api/tealdef/api/engine/util.d.tl`). Base loan `update` skips accounting when balance is `nil` (`loan.script.tl:47–50`). LoC should disable or no-op similarly.

## Base loan game script

**Resource:** `::/game_mechanics/finance/loan.gs`  
**State type:** `LoanTable` (`game_mechanics/finance/loan.d.tl`)

```text
LoanTable {
  availableLoans : {Loan},
  obtainedLoans  : {Loan},
  freeId         : integer
}
```

```text
Loan {
  type, amount, duration, percentage,
  lastPayDay, timesPaid, birthDay, cooldownUntil, id
}
```

**Read state:**

```text
entity = api.engine.system.gameScriptSystem.getEntityForGameScript(
  "::/game_mechanics/finance/loan.gs")
gs = api.engine.getComponent(entity, api.type.ComponentType.GAME_SCRIPT)
loanTable = gs.state   -- LoanTable
```

(Exact cast pattern follows Teal `Engine.Component.GameScript<LoanTable>`.)

### Offers and limits

- Four `availableLoans` slots (Small / Medium / Large / ExtraLarge labels fixed per slot); each slot is filled with a random class generator (`loan_util.createAvailableLoans`, `loan_util.tl:60–74`).
- Slot refreshes after half a game year (`birthDay + getDefaultYearDuration()/2`) or when `cooldownUntil < gameTime` (4–8 months after taking that slot's type).
- Max **4** simultaneous `obtainedLoans` (`loan_util.maximalObtainableLoans = 4`).
- Amount scales by year via `adjustMultiplier` in `loan_util.tl` (×0.4 at 1900 → ×2.4 at 2020). Difficulty does not affect amounts.

**LoC limit anchor:** use `max(amount)` over non-empty `availableLoans`, not the size label. Cache when slots are empty.

### Interest semantics (gotcha)

`percentage` is **total** interest over the full term, not an annual rate.

- `numberOfMonths = round(duration / getDefaultMonthDuration())`
- Monthly principal ≈ `amount / numberOfMonths`; monthly interest ≈ `percentage * (amount / numberOfMonths)`
- Total interest ≈ `round(amount * percentage)` regardless of duration (`getMonthlyLoanAndInterestWithErrors`, `loan_util.tl:126–135`).
- Rounding residuals `loanError` / `interestError` are applied on the **last** payment (`loan.script.tl:93–95`).

### Billing schedule (per loan, game time)

In `loan.script.tl` `update` (when `dt != 0` and balance is not nil):

- `timeStep = duration / numberOfMonths`
- Payment due when `lastPayDay + timeStep <= gameTime`; then `lastPayDay = gameTime` (schedule **drifts** up to one step per payment).
- Anchor: `createNewObtainedLoan` sets `lastPayDay = gameTime` at obtain time (`loan_util.tl:92`).

LoC month-batch logic intentionally differs (global month index); both use **simulation** `gameTime`, not wall calendar.

### Early repayment

`Repay` books only `LOAN −remainingPrincipal` with `time = -1`; remaining interest booking is **commented out** (`loan.script.tl:177–185`). GUI enables repay when `remainingPrincipal <= balance`.

### Base loan events

GUI sends:

```text
api.cmd.makeScriptingSendEventCmd("", "Loan", "Obtain"|"Repay", { availedLoan, obtainedLoan })
```

Handler requires `id == "Loan"` **and** subscribed name (`Obtain` / `Repay`). LoC must use **distinct event names** (e.g. `LineOfCredit_Draw`) so subscriptions do not collide; see [events.md](events.md).

**Payoff detection for LoC history:** track `obtainedLoans[*].id`; any id that disappears (scheduled completion or early repay) counts as one base-loan repayment event.

## Finances UI labels (for parity)

From finances table/charts (`finances_table.tl`, `finances_charts.tl`): rows include "New Loans", "Principal Repayment", "Loan Interest", "Bank Account", "Debt". Loans tab hidden when `getPlayersBalance == nil` (`account.tl:14–17`).