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
