# Phase 0 findings (BRIEF §7)

Status: desk research only, no live game. Sources read on 2026-12-04:

- Community docs, version 2026.10.23.2 (https://tf3-docs.transportfever.net/en/), including the agent skill zip (`references/index.tsv` plus per-module references generated from `api/tealdef` and `base/tealdef`). The index contains "used in the base game" snippets with file and line numbers. These are the only base-script excerpts available to us, because the shipped `.tl` sources aren't public.
- Official wiki: modding start, guidelines, publishing, mod scripts, missions.
- Example mods: `Staery/tf3-planner` (reads loans, rank and the finance table through the API, and cites TF3 source files), `AlasdairH/tf3-warehouse-to-buildings` (README says it is untested in game), `sweetgiorni/tf3-lua-bridge` (works in game, engine eval runs through a game script).

Confidence: **High** = stated in the definitions or shown in base-game code snippets. **Medium** = strong inference from types or other mods. **Low** = guess. Each **LIVE** tag is a check for the tf3-lua-bridge session.

**Verdict on the stop conditions:** neither item 1 nor item 3 is impossible. The one gap is item 1's debt chart (`ACCOUNT.loan`). Nothing can write it directly, but booking our entries as `LOAN` will most likely update it the way base loans do. This doesn't change the design.

---

## 1. Journal booking: feasible

- Categories (`base/tealdef/scripts/journal.d.tl`): `JournalEntry.Type.LOAN` ("Loan taken or repaid") and `JournalEntry.Type.INTEREST` ("Loan interest"). **High.**
- Base loans build entries with `loan_util.makeLoan(amount, time)` (type `LOAN`, `loan_util.tl:203-206`) and `loan_util.makeInterest(amount, time)` (type `INTEREST`, `loan_util.tl:214`). `loan.script.tl:101` books them with `api.cmd.makeJournalBookAssetCmd(api.engine.util.getPlayer(), loanEntry, api.type.Vec3f.new(0,0,0))`, which is public API. **High.**
- Mapping for the LoC. **Medium** on the signs: `JournalEntry.amount` is "positive for income, negative for costs", and `FinanceData` splits `loanBorrowing` from `loanRepayment`.
  - Draw: `LOAN`, `+amount`.
  - Principal repayment (scheduled or manual): `LOAN`, `-principal`.
  - Interest: `INTEREST`, `-interest`.
  - Draw fee: `OTHER`, `-fee`, or `INTEREST` if we want fees to show next to interest. This is a design choice; the default is `OTHER`.
- `time`: the console snippet uses `-1`, and the docs say the base game uses `-1` for subsidies. `makeLoan` takes an explicit time argument. **LIVE:** read what `loan.script` passes. Use the current `GAME_TIME.gameTime` if `-1` misfiles entries.
- **Debt chart / `ACCOUNT.loan`:** `Engine.Component.Account { balance, loan }` can only be read. Components are read through `api.engine`, and none of the ~60 `api.cmd` factories touches loans. A direct update is **not possible**. Base loans are pure script and only book journal entries, though, and `computeFinanceTable` returns `loan`, `loanBorrowing`, `loanRepayment` and `interest` rows. So the engine most likely derives those rows, and probably `ACCOUNT.loan`, from `LOAN` entries. If it does, LoC debt appears in the charts for free. **Medium.**
  - **LIVE:** book `LOAN +1,000,000` and check that `ACCOUNT.loan` and `computeFinanceTable(...).loan` both rise by 1M. Then book `LOAN -1,000,000` and check they fall back.
  - If they don't move, document the gap: LoC debt then shows only in the LoC window, and the cash flows still show in the Finances tab under Loan/Interest.

## 2. Rank: readable; 15 ranks

- State: game script `::/game_mechanics/company/company_progression.gs` (`company_growth.script`). Its state is `CompaniesGrowthState.companyState[playerEntity] = { experience, level, potentialLevel, ticketPriceMultiplier }`. **High.**
  - `level` is the **applied** rank (the player clicks the rank in the Company window, which sends the `applyLevel` event, and that unlocks perks).
  - `potentialLevel` is the rank reached by experience (world population).
- The preferred read is `ug_require("::/game_mechanics/company/company_progression_util.tl").getCompanyProgressionState(api.engine.util.getPlayer())`. It also applies `CompanyGrowthConfig.enforcedLevel`, and tf3-planner uses this module via `pcall(ug_require, ...)`. **High** that the function exists; **Medium** that a mod's game script can `ug_require` it. The docs spell the resource name both with and without a slash after `::`, so planner tries both. **LIVE:** confirm the exact name.
- Design decision: use **`level`** (the applied rank, which matches what the UI shows as rank and how perks work). Fall back to `potentialLevel` only if `level` is nil.
- Count: `company_progression_util.getMaxRank()` returns **15**. **High.**
- Names: `company_static_util.getRole(i)`. 1 = "Junior" and 15 = "Tycoon"; "CEO" is another one; outside 1..15 it returns "Rank n". The full list isn't in the docs, so read the names at runtime with `getRole` instead of hardcoding them. **LIVE:** dump `getRole(1..15)` for the param labels.
- XP thresholds come from `getXpNeededForRank(basePopulation, rank)`. tf3-planner gives the growth factor W(r) = 1.00, 1.23, 1.53 … 12.50 × the starting population.
- Events: rank changes come from the company script's `applyLevel` handling. A rank-up notification and celebration exist (`CompanyLevelUp`), but polling the state once a day is simpler and robust, so no subscription is needed. `eligibilityRank` default 3 stays.

## 3. Base loans: readable

- `api.engine.getComponent(api.engine.system.gameScriptSystem.getEntityForGameScript("::/game_mechanics/finance/loan.gs"), api.type.ComponentType.GAME_SCRIPT).state` gives a `LoanTable`. **High:** tf3-planner does exactly this in `export.lua`, `stats.lua` and `blueprint.lua`, and base `company_util.externalGetCompaniesState` follows the same pattern.
- `LoanTable` = `{ availableLoans : {Loan}, obtainedLoans : {Loan}, freeId }`.
- `Loan` = `{ type, amount, duration (ms), percentage (fraction, flat), lastPayDay (ms), timesPaid, birthDay (ms), cooldownUntil (ms), id }`.
- **Limit anchor:** `max(amount)` over `availableLoans`. Caveats:
  - Offers renew after half a game year (`birthDay`).
  - A taken offer's slot **stays empty for 4–8 game months** (`cooldownUntil`), so the largest offer can be missing at times. Cache the last good anchor in our state and recompute it only when `availableLoans` is non-empty.
  - `createAvailableLoans` labels four slots Small…ExtraLarge, "each with random terms of any size class", so slot labels don't guarantee sizes. Use the max amount, not the `ExtraLarge` slot.
  - Amounts scale with the game year (1900–2020), per `loan_util.createSmallLoan`. Nothing shows them scaling with difficulty, and `maximumLoanScale` no longer exists in TF3's `BaseConfig`. The brief's "difficulty" claim is unsupported. The anchor still follows era and inflation.
- **Payoff detection:** keep the set of `obtainedLoans[*].id` from the previous daily read; each id that disappears counts as +1 history point. This covers scheduled and early payoff alike. Ids are unique (`freeId` counter). **High.**
  - Optionally also subscribe to the `Repay` event name to catch early repayments sooner, but the scheduled final payment sends no event, so polling stays the main mechanism.
- Base loan math (`loan_util`) confirms the brief's flat-surcharge model: `getMonthlyLoanAndInterestWithErrors(amount, duration, pct)` returns a rounded monthly repayment and interest **plus the rounding remainders**, and `getFullLoanAndInterestPayBack(loan)` returns the remaining principal and the remaining interest. Max 4 loans. **High.**
  - **LIVE:** the rounding step, and whether remainders go on the first or the last payment. The brief puts them on the last, which is fine either way.

## 4. Ticks: base loans run on simulation time, not the calendar

- `GAME_TIME` gives `gameTime` (ms, simulation), `gameTime0` (last update), `dates`, and `timeOfDaySec`. **High.**
- **Important:** the calendar is decoupled from the simulation. `makeGameSetCalendarSpeedCmd(millisPerDay)` "affects only the speed of the calendar"; `GameSpeed.millisPerDay` exists, and 0 means the calendar is paused. `getCalendarDate(gameTime)` maps a time to a date "assuming current ingame speed". Base loans store `duration`, `lastPayDay` and `birthDay` in **game-time ms** and convert them with `getDurationInMonths(ms)` and `api.util.getDefaultMonthDuration()` (tf3-planner: 1 year = 1461 s of game time). So base billing almost certainly happens every `getDefaultMonthDuration()` ms of game time, not when the calendar month changes. **Medium-High.**
- Recommendation, to match base loans:
  - Month index `m = floor(gameTime / api.util.getDefaultMonthDuration())`.
  - Day index `d = floor(gameTime / api.util.getDefaultDayDuration())`.
  - In `update`, with `dt == 0` meaning paused: while `state.lastMonthProcessed < m`, process month `lastMonthProcessed + 1` and store it. Process the daily auto-draw and polls when `d ~= state.lastDayProcessed`. This makes processing idempotent and catch-up safe.
  - Display dates with `getCalendarDate(m * monthDuration)`.
  - `makeGameSetDateCmd` changes the **calendar** date only. It may therefore *not* trigger LoC month turns, and doesn't for base loans either. Use the debug panel's "force month turn" (or advance game time) to test.
- **LIVE:**
  - Take a base loan mid-month and record `lastPayDay` across two payments. If the difference equals `getDefaultMonthDuration()` and doesn't line up with the calendar 1st, base billing is per loan and anchored to the loan's start. In that case, decide whether LoC batches bill on a global month index (simpler, as recommended) or per batch.
  - Check what a "calendar paused" setting does to base loans.
- Module-level variables aren't reliable: the game runs game scripts in **several Lua states**, so module variables "may exist in several copies" (tf3-lua-bridge PROTOCOL.md; warehouse mod README). All authoritative data must go in `state:get()`/`state:set()`, and module variables can only be caches. **High.**

## 5. Existing saves: likely yes, if we initialize lazily

- Wiki (mod scripts): params are chosen "when creating a new game or loading an existing savegame", so the UI allows adding a mod to a save. **High.**
- `initNewGame` won't fire for a save that already exists. The base scripts subscribe on `initNewGame`/`handleLegacy`, and also in `update` when `not state:hasEventSubscriptions()` (as `game_time.script` does). tf3-lua-bridge (`severityAdd: None`) subscribes from `update` and works after "Load a save", which suggests `update` runs for a script newly added to a save. **Medium.**
- Design: initialize the state in `update` when it is empty or has no `version`. Subscribe in `update` when there are no subscriptions. Seed `lastMonthProcessed` to the current month, so no back-billing happens. Never rely on `initNewGame`.
- **LIVE:** add the mod to an existing save, check that `update` and `handleEvent` (our event) fire, and check whether `handleLegacy` is sent on load.

## 6. Campaign: partially answered

- Missions are mods plus a savegame. The mission framework is the game script `::/mission/mission.gs` (state `MissionState`, with `tasks`, `version`, `isComplete` and other fields). **High.**
- `initMission` is sent once, when a mission starts. On that event `company_growth.script` **resets the company state** (`companyState = {}`), and the notifications script pauses until the mission script unpauses it. Ranks therefore restart in missions, or are overridden by `enforcedLevel`. **High** on the reset; **Low** on how ranks progress afterwards.
- Whether the player can enable third-party mods for a campaign mission is **not documented**. The wiki only says the mission mod must be active when the mission savegame is made. **LIVE**.
- Detection, using several signals because `initMission` isn't re-sent when a save is reloaded:
  1. On `initMission` (empty `src`/`id`), set `state.disabled = "mission"`, which persists.
  2. If `getModParams()` has any key starting with `urbangames_campaign_mission_`, disable.
  3. If the `::/mission/mission.gs` state has a non-empty `tasks`, disable. Free games may still run the separate `guide_system.gs`. **LIVE:** confirm `mission.gs` is empty in a free game. Tutorials use `initTutorial`; treat those like missions.
  4. Also disable in the map editor: `api.engine.config.getModParams()[""].isMapEditor`, as `company.script.tl:232` does.

## 7. Consoles: probably accepted; unconfirmed

- Wiki publishing: upload validates the mod; "if it fits to the stricter console requirements, a version with adapted textures is prepared and automatically approved for PS5 and Xbox Series". The console-only rules are "No shaders" and "Mods may not alter fundamental gameplay features that could compromise performance". Script mods aren't excluded, and "Scripts: only the official scripting API" applies to every platform. **Medium** that we pass.
- Evidence that script mods run on consoles: tf3-lua-bridge says it "stays idle on consoles, which have no file access", which implies script mods load there. The official script mods (`urbangames_no_costs`, sandbox, tycoon) are presumably on every platform. **Low-Medium.**
- Constraints this implies: no `io`/`os` file access, no `require` outside `ug_require`/the game paths, and no debug commands in normal use. Our design already fits.
- **LIVE:** a private upload, then check the per-platform approval status in the mod.io "Files" tab (wiki publishing step).

## 8. Notifications: minimal resource known

Two files with the **same base name**. `notification_util` finds the `.res` by replacing `.script` with `.res`. **High**, from the deluxe DLC balloon and the docs.

`content/line_of_credit/loc_auto_draw_notification.res.lua`:

```lua
function data()
  return { type = "notification", data = { guiType = "Info", label = _("Line of Credit"), initiallyIgnoredType = false } }
end
```

`content/line_of_credit/loc_auto_draw_notification.script.lua` (plain Lua should work like other `.script.lua` files; **LIVE:** confirm a `.lua` type script loads):

```lua
local data = {}
data.useDataState = function(p)
  return { title = _("Line of Credit"), description = <formatted amount and remaining credit from p>, icon = "<existing base .tga>" }
end
return data
```

Send it from the engine script:

```lua
api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd("", "Notifications", "add", {
  type = "<modId>::/line_of_credit/loc_auto_draw_notification.script",
  params = { amount = a, available = av },
  autoDismissDuration = 60000 }))
```

Notes:
- `params` are stored in the notifications state, so they must be plain data.
- `add` events are dropped while notifications are paused (at mission start) and for ignored types.
- `useDataState` runs in the GUI recipe, so text formatting happens there. The `NotificationGuiData` fields are `title`, `description` and `icon`, plus optional extras.
- **LIVE:** a missing or invalid `icon` path; pick a base icon such as `::/game_mechanics/notifications/gui/icons/...`.

---

## Other findings that affect the design

- **Event names are global.** `makeScriptingSendEventCmd` "broadcasts to all scripts" and subscriptions match by **name**. Prefix every LoC event (`LineOfCredit_Draw`, `LineOfCredit_Repay`, `LineOfCredit_SetAutoDraw`, ...) so it can't collide with base names like `Obtain`/`Repay`.
- Commands sent from the engine state run **immediately** (`cmd.d.tl` header), so journal bookings from `update` and `handleEvent` take effect at once. Bookings from the GUI happen a few frames later; the GUI must never book.
- "No Costs" mod: `getPlayersBalance` returns `nil` (the base `account.tl:16` checks this). **High.**
- `finances_util.scaleWithInflation` (×1 in 1900 to ×4 in 2000) is available if the fallback anchor (trailing revenue) is ever needed.
- `api.engine.config.getModParams()[getCurrentModId()]` returns our params. Capture the mod id at load, because `getOwningModId` can't be called from helper files.
- Game-script resource names come from the file path. Never rename or move `line_of_credit.gs.lua` after release, because saves reference it (tf3-lua-bridge comment).

## LIVE checklist (for the tf3-lua-bridge session)

1. `LOAN ±1M` bookings: effect on `ACCOUNT.loan` and `computeFinanceTable` loan rows; Finances tab labels.
2. The `time` value `loan.script` uses (`-1` or `gameTime`).
3. `lastPayDay` deltas of a base loan taken mid-month; behaviour with the calendar paused.
4. Resource names: `::/game_mechanics/company/company_progression.gs` vs `::game_mechanics/...`; `ug_require` from a mod game script.
5. `getRole(1..15)` names.
6. Mod added to an existing save: does `update`/`handleEvent` run, and is `handleLegacy` received?
7. Can mods be enabled for campaign missions? `mission.gs` state in a free game.
8. A notification type from a `.script.lua` with a base icon.
9. A private Mod Hub upload: console approval status.

---

## Addendum: building with cash ≤ 0, funded from the LoC

**Verdict.**
- No documented way exists to override or remove the engine's "not enough money" check, or to intercept a build command before cost validation.
- A plain overdraft poller that keeps cash just above zero does **not** let the player build: the check runs against cash *before* the purchase, so cash near zero still blocks any build that costs more than the margin. Polling only covers running costs that push cash negative.
- What can work is **pre-funding at preview time**. The builder sends a `builder.proposalCreate` event that carries the proposal's cost. A GUI-side game script can react by asking the engine script to draw the shortfall before the player clicks Build. **Medium** confidence; it needs the LIVE checks below. Vehicle purchases have no such event, so they can only be funded from the auto-draw buffer.

### What exists

- **Proposal events:** `builder.proposalCreate` (preview) and `builder.proposalApply` (built).
  - Their payload is `ProposalEventData { proposal, data : ProposalData, result }` (`api/tealdef/api/type.d.tl:2808`).
  - `ProposalData` has `costs : integer` ("Total cost of the proposal") and `errorState { critical, messages, warnings, infos }` ("the proposal cannot be built while `messages` is not empty").
  - The mission framework handles these events GUI-side (`TaskScript.guiHandleProposal`). Its answer `ProposalHandlerResult { error, warning, priority, isWhitelist }` can only **add** a blocking error or a warning. Nothing documented lets a handler remove an engine error such as insufficient funds. **High** that the events exist; **Medium** that a free-game mod's `guiHandleEvent` receives them, because the documented consumer is the mission script, which uses `subscribeToAllEvents`.
- **`api.gui.fireGuiScriptEvent`** returns values "like an error string to prevent the operation" (for example `construction_react_util.tl:1531` fires `company.lockPermits` and collects error messages). This is again add-only: base GUI code asks scripts for *extra* reasons to block. It can't grant permission.
- **No command interception.** `api.cmd` has factories and `sendCommand`, with no pre-execution hook, listener or filter. Commands that the base builder sends from C++/GUI never pass through mod code.
- **`makeWorldBuildProposalCmd(proposal, context, ignoreErrors, playerInitiated)`.** Its data has `withCostRep` ("tells to ignore costs if set to true"), and `ignoreErrors` only skips *non-critical* errors.
  - In theory a mod could rebuild the player's proposal itself, with costs ignored, and book the cost through the journal (`CONSTRUCTION`).
  - In practice it can't stop the base builder's own attempt or replay its exact proposal (snapping, modules, parallel strips), and building for free while booking the cost by hand would break the cost and asset statistics. **Not viable.**
- **Replacing the construction GUI recipes** (`ReplaceRecipe` on `construction_react_util` or the builder tools) to drop the money error is invasive. The builder's error state is computed by the engine, not by the recipe, so it probably wouldn't work, and it would conflict with other mods. **Not viable.**
- `BaseConfig.noCosts` makes everything free globally. That isn't a per-purchase switch.

### Recommended mechanism: just-in-time draw on preview

1. A GUI-side game script (`guiHandleEvent` of `line_of_credit.gs`) sees `builder.proposalCreate`. It reads `param.data.costs` and the current cash.
2. If `cost > cash` and the shortfall fits within `available`, it sends `makeScriptingSendEventCmd("", "LineOfCredit", "LineOfCredit_EnsureCash", { target = cost + margin })`. The engine script draws `min(target - cash, available)`, recomputing cash at execution time, so repeated events while the player drags are idempotent and never over-draw. Debounce in the GUI state (send again only when the cost changes by more than X, at most once every N frames).
3. GUI commands run "in the next simulation step … noticeable after a few frames", so the money normally arrives before the click.
4. Cancelled previews: if no `builder.proposalApply` follows within T seconds, optionally repay the unused draw. The draw sits in the current open batch, which bears no interest until the month closes, so a same-month repayment costs nothing (minus any `drawFeePct`, so waive the fee for these draws or charge it only on apply).
5. Gate all of this behind a setting (`fundBuildsFromLoC`), only when auto-draw is allowed and the line is open.

LIVE checks (add to the checklist above):
- (a) A mod's `guiHandleEvent` in a free game receives `builder.proposalCreate`/`builder.proposalApply` (with or without `subscribeToEvent`, or with `subscribeToAllEvents`), and `param.data.costs` matches the displayed cost.
- (b) Does insufficient money appear in `errorState.messages` at preview time, and does the error clear by itself once cash rises, or only after the mouse moves?
- (c) Is the rule `cost > balance` or `balance ≤ 0`?
- (d) How fast does a draw arrive after a preview, measured in frames?

### Fallback: overdraft poller (negative-cash guard only)

- **Frequency:** `update` runs every simulation step (missions guide: `onUpdate` runs every step; `dt == 0` when paused). The step length isn't documented; tf3-lua-bridge measures an engine round trip of about 440 ms, "one simulation step plus handling". At high game speed, more game time passes per step. **LIVE:** log the `dt` and `gameTime` delta per `update` at 1×, 2× and 4× speed. Polling every step is fine.
- **Tick cost:** one `getPlayersBalance(player)` call and a comparison, plus a `state:get()` that copies the script state into Lua. tf3-lua-bridge measures reading a game script state at about 17 µs per frame. Keep the ledger compact, or cache a "guard armed" flag and the thresholds per Lua state, and call `state:set()` **only when a draw happens**. Expected cost: tens of µs per step, negligible.
- **Behaviour:** when cash < `floor` (default 0), draw up to `floor + buffer`, capped by `available`.
  - Use hysteresis: the buffer is about one month of running costs, or the auto-draw `targetBalance`. Without it, cash hovering at zero would produce one tiny `LOAN` journal entry per step.
  - Draws go into the current month batch like any other draw.
  - Aggregate notifications to one per game day.
- **Interaction with the per-day auto-draw:** the two are one mechanism with two triggers. The daily check (and the post-month-turn check) refills to `targetBalance` when cash < `triggerBelow`; the per-step guard fires only when cash < `floor`.
  - Since `floor < triggerBelow`, the guard is the safety net between daily checks, and both use the same draw path in the engine script.
  - Engine-side commands apply immediately and every draw recomputes from the live balance, so the same step can't double-draw.
  - If both fire on the same day, the second sees the already-raised balance and draws nothing or less.
  - When the line is exhausted (`available == 0`), stop trying and post one notification.
- **Limitation, stated in the UI:** the guard can't fund a purchase larger than current cash. Only the preview pre-funding above, or a large auto-draw target, can do that.

---

## Addendum: "two pools" model (park the whole undrawn limit in the engine balance)

**Verdict: technically feasible, and the only researched option that lets the player build with real cash ≤ 0 without any hook.** The engine's money check sees `balance = real cash + undrawn credit`, so builds and vehicle purchases simply succeed, and the mod reclassifies the shortfall as a draw afterwards. The costs are real, though:
- Every balance display and reader outside our UI shows the inflated number. Only the game-bar figure can be fixed, and only at high mod-conflict risk.
- The debt chart overstates debt by the undrawn amount.
- Removing the mod hands the player the entire undrawn limit as free cash, which is an exploit.

**Recommendation:** don't park the whole limit. Use a **hybrid**: park a bounded **buffer**, e.g. `min(undrawn, bufferTarget)` with `bufferTarget` around the auto-draw target or 1–2 months of spending, and top it up per step. This keeps "build with real cash ≤ 0" for purchases up to the buffer, caps the removal exploit and the display distortion at the buffer size, and reuses the same draw detection. The full-limit variant should be an opt-in setting at most.

### (1) Journal category for the parked credit

- Every journal booking changes `balance`; there is no memo or off-balance category (`JournalEntry.Type` = LOAN, INTEREST, CONSTRUCTION, ACQUISITION, MAINTENANCE, INCOME, OTHER, SUBSIDY). **High.** Nothing nets out everywhere.
- **`LOAN` comes closest to netting out.**
  - The company value is `totalAssets + balance − debt` (`CompanyValue.totalAssets` doc), and the engine keeps a debt series (`CompanyValue.debt`, `api.engine.util.finance.getDebtChart`, `FinanceData.loan`/`loanBorrowing`/`loanRepayment`).
  - Base loans move debt only through `LOAN` journal entries (§1), so parking `+X` as `LOAN` most likely raises balance and debt together, leaving company value unchanged. **Medium; LIVE.**
  - The side effects: the debt chart and `loanBorrowing` show the parked amount as borrowed. Debt is overstated by the undrawn credit, so "owed" in the charts equals limit − principal repaid instead of what was actually drawn.
- **`OTHER` (or `INCOME`) is worse.** It shows the parked credit as income in the Finances tab and inflates company value and probably earnings. Avoid it.
- **Bookings over the line's life:**
  - On open, `LOAN +parked`.
  - A draw needs **no** journal entry. The money was already booked, and the draw is only an internal move from undrawn to drawn principal.
  - Repayments and interest are booked as in the standard design: `LOAN −principal`, `INTEREST −interest`. Principal repaid moves back into undrawn credit, but don't re-park it, or debt and cash would be counted twice. Under the hybrid, the buffer top-up re-parks it explicitly.
  - On a limit decrease, rollover to a smaller limit, or close: `LOAN −Δundrawn`. This reverses the parked money and the debt together.
  - On a limit increase: `LOAN +Δ`.
  - Under the hybrid the same rules apply to the buffer instead of the whole undrawn limit.

### (2) Showing real cash and credit in the game bar

- The money display is **not** its own recipe. It sits inside `game_bar.GameBar` (`Recipe<GameBarParam>`), switched by `param.setup.money.show`/`editable`, which `gui/main/game.tl:421` fills. `game_bar_widgets` exports only the speed control, the calendar, the camera and music buttons, `GameBarInfoDisplay`, and `GameBarInfoDisplayExtension`. **High.**
- **Option A, recommended: a plugin only.** Add a `react-plugin ::GameBarInfoDisplayExtension` that shows "Cash $X · Credit $Y" (real cash = balance − parked; credit = undrawn), the same way the base earnings plugin works. The original money figure stays, showing the inflated balance. Conflict risk: **none**, since plugins are additive. Its tooltip can explain the difference. This is enough under the hybrid, where the inflation is just the buffer.
- **Option B: wrap the game bar to hide the original.** `ReplaceRecipe(game_bar.GameBar, wrapper)`, where the wrapper calls `react.CallOriginalRecipe(game_bar.GameBar, paramWithMoneyShowFalse)`, combined with the plugin from option A. Risks:
  - `CallOriginalRecipe` "calls the original recipe even if a replacement is registered … ignoring replacement configurations". With two mods replacing `GameBar`, only one wins (sorted by `order`), and its call to the original skips the other's change. The game bar is a likely target for UI mods, so the risk is **high**.
  - GameBar is mounted with a node ref (`react.ref{gameBarRef, ...}`), and the replacement "must be fully compatible … provide the same API". It's unclear whether a wrapper passes the ref and API through. **LIVE.**
  - It only fixes the game bar. The radial menu "Finances" entry, the Finances window overview and balance chart, and the savegame list (`GameMetadata.balance`) still show the inflated balance. Fixing those would take further replacements of large recipes.
- Not viable: relabelling the original figure, which isn't exposed, and changing `setup.money` without replacing `GameBar`, since `game.tl` builds the param.

### (3) Other balance readers that would be misled, and mod removal

- **Base game UI:** the game-bar money figure, the Finances overview and balance chart (logbook), the radial menu, the savegame list and metadata (`GameMetadata.balance`), and the company-value chart if the parked credit isn't booked as `LOAN`. Every affordability check would pass, including the vehicle store's `notEnoughMoney`, construction cost checks, base loan repay buttons, and the subsidy and perk costs. That is the point of the model, but it also means the player can repay **base loans out of LoC credit** (it counts as a draw).
- **Rank and progression:** unaffected. Company XP is world population (`company_progression_util`, tf3-planner §12.2), not money. **High.**
- **AI:** TF3 has no AI competitor companies in the docs (the company state is keyed by player and the base scripts only use `getPlayer()`). **Medium.**
- **The game's negative-cash rules:** they never trigger until real cash + buffer runs out, which changes the meaning of the brief's non-goal ("the game's own rules for negative cash apply").
- **Achievements:** no money-based achievement shows up in the docs. **Low**, and moot: `cosmetic: false` already disables achievements.
- **Other mods:** anything calling `getPlayersBalance` or reading `ACCOUNT.balance` (planners, auto-buy or auto-replace mods, finance overlays such as tf3-planner's export) sees the inflated balance. We can't fix that; document it.
- **Mod removal:** there's no uninstall hook. The parked money stays in the balance as free cash, the `LOAN` debt stays in the charts forever, and drawn principal is never repaid.
  - Standard design: only the outstanding drawn balance is forgiven.
  - Full-pool design: the whole undrawn limit is also gifted. The exploit is open line → save → remove mod → keep the limit (up to 8× the largest base loan at tier 5).
  - `severityRemove: Critical` only warns. Mitigations: the hybrid buffer, which caps the gift at the buffer; a "Close line" button that unparks before removal; and a clear warning in the description.

### (4) Detecting draws

- **No journal event exists.** None of the documented engine events (ticket price, line usage, arrivals, construction and proposal events) covers journal bookings or balance changes, and nothing subscribes to the journal. `calculateBalance(entities, t0, t1, ...)` can reconcile after the fact, but it isn't an event. **Medium-High.**
- **Per-step polling in the engine `update`** works and is cheap: one `getPlayersBalance` call plus the state read (about 17 µs, see the previous addendum).
  - `deficit = parked − balance`. If it's > 0, the draw is `min(deficit, parked)`: move it from parked to the current month's batch principal, and `state:set()` only then.
  - It's a pure function of the current balance, so it is idempotent: no double counting across steps or Lua states. Lag is at most one step.
  - Booking-wise nothing is posted at draw time, so GUI-side purchases, which apply in the next step, are caught on the following poll.
- **Edge cases:**
  - Intra-step netting: an expense and income in the same step leave only the net shortfall visible. That's economically fine.
  - Expenses above `balance` (balance < 0): the credit is fully drawn and the rest is real negative cash, so the game's own rules apply.
  - Scheduled LoC payments when real cash is short become new draws, so the line capitalises its own payments. Decide whether to allow that or block payments from the parked pool; the default is to allow it and show a warning.
  - Under the hybrid, the per-step top-up re-parks `min(undrawn, bufferTarget) − parked` with `LOAN +`. Use hysteresis (top up only when the buffer falls below, say, 50 % of the target) so it doesn't post one journal entry per step.
- **LIVE:**
  - Does `LOAN +X` raise `CompanyValue.debt` and leave company value flat?
  - Do earnings in the game bar exclude `LOAN`?
  - Does wrapping `GameBar` with `CallOriginalRecipe` keep its ref and API working?
  - Measure the `dt` per step.

---

## Bundled "No Costs" mod (`urbangames_no_costs`)

Source: the shipped files as quoted in the community docs (getting-started "A minimal mod", mod-structure, scripting "Base config"), plus the `BaseConfig.noCosts` and `getPlayersBalance` definitions. **High** unless marked otherwise.

- **Files:** `mods/release/urbangames_no_costs/` holds `mod.json`, `_metadata/modinfo.json` (translation keys `MOD_NO_COSTS_NAME`, `..._SUMMARY`, `..._DESCRIPTION`; tag `"Script Mod"`; author Urban Games) and `content/mod.script.tl`. It has no game script, GUI code, resources or runtime code.
- **`mod.json`:** `modId: "urbangames_no_costs_1"`, `revision: 1`, `params: null`, `dependencies`/`incompatibilities`/`options: null`, `preRunScript: "urbangames_no_costs_1::/mod.script@preRunFn"`, empty `runScript`/`postRunScript`, **`severityAdd: "None"`, `severityRemove: "None"`**. It sets neither `cosmetic` nor `visible`, so the defaults apply (`visible` true; `cosmetic` presumably false).
- **The whole mechanism** (`content/mod.script.tl`):

  ```teal
  mod.preRunFn = function(captureParams, configDict, allModParams, baseConfig : BaseConfig)
      baseConfig.noCosts = true
  end
  ```

  `BaseConfig.noCosts` is "whether building and buying is free". The cost pipeline and the money check are engine-native and gated by this one global, load-time flag. The mod has no hook into the "not enough money" check, no proposal or command interception, and no per-purchase cost change.
- **`getPlayersBalance` returning `nil`** is engine behaviour. The definition says "balance or nil, if player has won the lottery and money is infinite", and nothing in the mod sets it. `noCosts` is the only documented switch that leads to it. **Medium** that `noCosts` is the sole trigger. The base GUI branches on `balance == nil`, e.g. `account.tl:16` and the game bar.
- **Changing it at runtime:** `BaseConfig` is filled in `preRunFn`/`postRunFn` (load time). Game scripts read it with `api.res.getBaseConfig()`, and no command or setter changes it while the game runs.
  - Toggling `noCosts` mid-game (for example "free while cash ≤ 0", then booking the cost ourselves) has no documented route and would make *everything* free while it is on. **Not viable.**
  - **LIVE**, only out of curiosity: does writing `api.res.getBaseConfig().noCosts` in a running game have any effect?
- **What the LoC can reuse:**
  - Detect infinite money the way the base game does: `getPlayersBalance(player) == nil`, plus `api.res.getBaseConfig().noCosts == true` as a second check. In either case the feature is disabled and the UI hidden (BRIEF §3.1).
  - The minimal-mod layout (three files; `preRunFn` with the `(captureParams, configDict, allModParams, baseConfig)` signature, where `allModParams` carries our params) is the template for any load-time config we need.
  - The `_1` suffix in its `modId` doesn't apply to us. The wiki says new mods take no suffix and versions go in `revision`.
  - Its `severityRemove: "None"` doesn't apply to us either: it keeps no saved state, whereas the LoC keeps a ledger and booked debt, so `Critical` stays.
- **Related bundled mods:** `urbangames_sandbox` (sets `baseConfig.sandboxMode = true`, which enables the money editor `isMoneyEditable` / `setup.money.editable` and the sandbox editor plugins) and `urbangames_tycoon` have the same three-file shape. Neither adds a money-check hook.
- **Effect on the build-with-LoC question:** this confirms the earlier verdict. The only engine-level way to waive the money check is the global `noCosts` flag, set at load time. A per-purchase override doesn't exist in the shipped mods either.
