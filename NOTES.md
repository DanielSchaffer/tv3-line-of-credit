# Phase 0 findings (BRIEF §7)

Sources:
- **The base Teal sources**, which ship with the game in `base/content/*.zip` (`game_mechanics`, `gui`, `scripts`, `mission`, `base`, `economy`, …), plus the definitions in `base/tealdef/**` and `api/tealdef/api/*.d.tl`. The file and line references below are into those sources.
- The bundled mods in `mods/release/`.
- The community docs (https://tf3-docs.transportfever.net/en/, v2026.10.23.2) and the official wiki.
- Example mods: `Staery/tf3-planner`, `AlasdairH/tf3-warehouse-to-buildings`, `sweetgiorni/tf3-lua-bridge`.

Confidence: **High** = read in the base sources or definitions. **Medium** = strong inference. **Low** = guess. Items that still need a running game are in the [LIVE checklist](#live-checklist) at the end.

**Stop conditions (BRIEF §7):** neither item 1 nor item 3 is impossible.

---

## 1. Journal booking

- Categories (`base/tealdef/scripts/journal.d.tl`): `LOAN` ("Loan taken or repaid") and `INTEREST`. The full set is LOAN, INTEREST, CONSTRUCTION, ACQUISITION, MAINTENANCE, INCOME, OTHER, SUBSIDY. **High.**
- Base loans build their entries with `loan_util.makeLoan(amount, time)` (`LOAN`) and `loan_util.makeInterest(amount, time)` (`INTEREST`), and book them with `api.cmd.makeJournalBookAssetCmd(player, entry, Vec3f(0,0,0))`. **Every base loan booking uses `time = -1`** (`loan.script.tl:94-98,134,174`). **High.**
- LoC mapping, following the base signs:
  - Draw: `LOAN +amount`.
  - Principal repayment (scheduled or manual): `LOAN −principal`.
  - Interest: `INTEREST −interest`.
  - Draw fee: `OTHER −fee` (a design choice).
  - Every entry uses `time = -1`.
- Finances tab rows: "New Loans" (`FinanceData.loanBorrowing`), "Principal Repayment" (`loanRepayment`), "Loan Interest" (`interest`), "Bank Account", and "Debt" (`-FinanceData.loan`, `finances_table.tl:638`).
- **Debt and `ACCOUNT.loan`:** `Engine.Component.Account { balance, loan }` (`api/engine.d.tl:22`) can only be read, and no command touches loans. Base loan state lives only in script state, and the engine only ever sees `LOAN` journal entries. Yet three things all reflect base loans:
  - the "Debt" row;
  - the debt chart (`finances_charts.tl`: `getDebtChart(player, cfg, getCompaniesValue().debt)`);
  - company value (`totalAssets + balance − debt`, `finances_charts.tl:264`).

  So the engine derives debt from `LOAN` entries, and LoC bookings get the same treatment. **High (inferred).**

## 2. Rank

- State: `::/game_mechanics/company/company_progression.gs` (`company_growth.script`) holds `CompaniesGrowthState.companyState[playerEntity] = { experience, level, potentialLevel, ticketPriceMultiplier }`.
  - `level` is the **applied** rank: `applyLevel` raises it, but only up to `potentialLevel`.
  - `potentialLevel` is the rank reached by experience (world population). **High.**
- Read it with `ug_require("::/game_mechanics/company/company_progression_util.tl").getCompanyProgressionState(api.engine.util.getPlayer())`.
  - It applies `CompanyGrowthConfig.enforcedLevel` (`::/game_mechanics/company/company_growth_config.res`, nil by default).
  - It **can return nil** (no entry yet and no enforced level), so guard the call.
  - The base code uses both resource-name spellings: `"::game_mechanics/company/company_progression.gs"` (`company_progression_util.tl:79`) and `"::/game_mechanics/..."` elsewhere. **High.**
- LoC eligibility uses `level`, falling back to `potentialLevel` only if `level` is nil.
- `getMaxRank()` = **15**. Names from `company_static_util.getRole(i)` (`company_static_util.tl:6-23`):

  | Rank | Name | Rank | Name | Rank | Name |
  |---|---|---|---|---|---|
  | 1 | Junior | 6 | Team Leader | 11 | CEO |
  | 2 | Mechanic | 7 | Supervisor | 12 | Chairperson |
  | 3 | Engineer | 8 | Manager | 13 | Vice President |
  | 4 | Coordinator | 9 | Director | 14 | President |
  | 5 | Expert | 10 | Senior Director | 15 | Tycoon |

  Outside 1–15, `getRole` returns "Rank n". The names are localised through `_()`, so call `getRole` at runtime for labels. `eligibilityRank` default 3 = Engineer.
- XP per rank: `company_progression_util.calcXpNeededForRank` interpolates between the normalised base population (725) and the actual `basePopulation`, times `townGrowthFunction.worldGrowthFactor(rank)`.
- The company state is reset to `{}` on **`initNewGameFromMap` and `initMission`**, and `basePopulation` is recomputed then. The rank-up notification type is `::/game_mechanics/company/company_notification_rank_up.script`; it is suppressed when `enforcedLevel` is set.
- **Tycoon mod:** `urbangames_tycoon` sets `companyGrowthConfig.enforcedLevel = 15` in its `postRunFn` (`res:setData`), so the rank always reads 15 and the LoC would be at maximum eligibility and tier from the start. Detect it with `enforcedLevel ~= nil`. **Decision needed:** accept a maxed LoC under Tycoon, or base the standing on `potentialLevel` in that case.
- Poll the rank once a day; no event subscription is needed.

## 3. Base loans

- Read the state: `api.engine.getComponent(api.engine.system.gameScriptSystem.getEntityForGameScript("::/game_mechanics/finance/loan.gs"), api.type.ComponentType.GAME_SCRIPT).state`, which gives a `LoanTable { availableLoans, obtainedLoans, freeId }`. **High.**
- `Loan` = `{ type, amount, duration (ms), percentage, lastPayDay (ms), timesPaid, birthDay (ms), cooldownUntil (ms), id }`.
- **Offers:**
  - There are four slots, each filled with a random size class.
  - A slot renews after half a game year (`birthDay`). A taken slot stays empty until `cooldownUntil` (4–8 months).
  - At most 4 loans can be held at once.
  - Amount ranges, × the year coefficient:

    | Class | Amount | Total interest |
    |---|---|---|
    | Small | 5–10M | 3–5 % |
    | Medium | 15–25M | 5–8 % |
    | Large | 30–50M | 8–10 % |
    | ExtraLarge | 40–60M | 10–12 % |

  - The year coefficient is `adjustMultiplier` = \(2^{\text{mapClamp(year, 1900, 2020, }\log_2 0.4, \log_2 2.4)}\), i.e. ×0.4 in 1900 to ×2.4 in 2020. **Difficulty plays no part.** **High.**
- **Limit anchor:** `max(amount)` over the non-empty `availableLoans`. Cache the last good value in LoC state, because slots can be empty. Don't use the size label.
- **Interest:** `percentage` is the **total** surcharge over the whole term, not an annual rate.
  - Monthly interest = `pct × amount / months`, so total interest = `round(amount × pct)` whatever the duration.
  - Rounding remainders (`loanError`, `interestError`) are added to the **last** payment (`timesPaid == numberOfMonths`).
- **Early repayment** books only `LOAN −remaining principal`; all remaining interest is forgiven (the interest booking is commented out, `loan.script.tl:177-185`).
  - The GUI enables Repay only when `remainingPrincipal <= balance`.
  - The loan is removed from `obtainedLoans` immediately.
- **Events:** the GUI sends `makeScriptingSendEventCmd("", "Loan", "Obtain"|"Repay", {availedLoan, obtainedLoan})`, with a positional param.
  - The handler filters on `id == "Loan"` as well as the subscribed name. Subscriptions match by name, so LoC events still get unique names (see [Design rules](#design-rules)).
  - Obtain books `LOAN +amount` and updates the state in the command callback.
- **Payoff detection:** keep the previous set of `obtainedLoans[*].id` and count each id that disappears as +1 history point. Scheduled and early payoff both `table.remove` the entry, and ids are unique (`freeId`). **High.**

## 4. Ticks

- `GAME_TIME` gives `gameTime` (simulation ms), `gameTime0`, `dates` and `timeOfDaySec`. The calendar speed can differ from the simulation (`makeGameSetCalendarSpeedCmd`; `GameSpeed.millisPerDay`, where 0 means the calendar is paused).
- **Base loan billing** (`loan.script.tl`) runs **per loan, on game time**:
  - `numberOfMonths = round(duration / getDefaultMonthDuration())`, `timeStep = duration / numberOfMonths`.
  - A payment is due when `lastPayDay + timeStep <= gameTime`; then `lastPayDay = gameTime`, so the schedule drifts by up to one update step per payment.
  - The schedule is anchored to the moment the loan was taken (`createNewObtainedLoan` sets `lastPayDay = gameTime`).
  - `update` returns early when `dt == 0` (paused) and when `getPlayersBalance == nil` (infinite money). **High.**
- **LoC tick:**
  - Month index `m = floor(gameTime / getDefaultMonthDuration())`; day index `d = floor(gameTime / getDefaultDayDuration())`.
  - In `update`, skip when `dt == 0` or the balance is nil.
  - While `state.lastMonthProcessed < m`, process the next month and store it. This makes processing idempotent and lets it catch up after a jump.
  - Run the daily checks when `d ~= state.lastDayProcessed`.
  - Display dates with `getCalendarDate`.
  - This differs from the base game in one respect: LoC batches turn over on a global month boundary, while base loans each bill on their own anchor. Both run on game time, so calendar speed and `makeGameSetDateCmd` don't affect either. Use the debug panel's "force month turn" for tests.
- Game scripts run in several Lua states, and module-level variables can exist in several copies (tf3-lua-bridge, warehouse mod). All authoritative data goes in `state:get()`/`state:set()`; module variables are only caches.

## 5. Existing saves

- Players choose mod params "when creating a new game or loading an existing savegame" (wiki), so a mod can be added to an existing save. `initNewGame` doesn't fire in that case.
- The base scripts subscribe from `update` when `not state:hasEventSubscriptions()` (`loan.script.tl:38-41`, `game_time.script`), and on `initNewGame`/`handleLegacy`.
- LoC rule: initialise the state in `update` when it is empty or has no `version`, subscribe from `update`, and seed `lastMonthProcessed` to the current month so nothing is billed retroactively.

## 6. Campaign

- A mission is a set of mods plus a savegame. The framework is the `::/mission/mission.gs` game script (`MissionState { tasks, version, isComplete, … }`).
- `initMission` fires once, when the mission starts. It resets the company state, and the notifications script starts paused until the mission script unpauses it.
- The LoC disables itself in missions and in the map editor, using every signal because `initMission` isn't re-sent when a save is reloaded:
  1. On `initMission` or `initTutorial` (with empty `src`/`id`), set `state.disabled`, which persists.
  2. If any active mod id in `getModParams()` starts with `urbangames_campaign_mission_`, disable.
  3. If the `mission.gs` state has a non-empty `tasks`, disable.
  4. In the map editor, `api.engine.config.getModParams()[""]["isMapEditor"]` (as at `company.script.tl:232`), disable.

## 7. Consoles

- The upload validates the mod; "if it fits to the stricter console requirements … automatically approved for PS5 and Xbox Series" (wiki, publishing). The console-only rules ban custom shaders and gameplay changes that compromise performance, and "only the official scripting API" applies on every platform.
- Script mods aren't excluded. tf3-lua-bridge "stays idle on consoles, which have no file access". **Medium** that the LoC passes.
- Constraints: no `io`/`os` file access, and modules load only through `ug_require` and game paths.

## 8. Notifications

- A notification type is two files with the **same base name** in the mod's `content/`; `notification_util` maps `.script` to `.res`:
  - `loc_auto_draw_notification.res.lua`: `function data() return { type = "notification", data = { guiType = "Info", label = _("Line of Credit"), initiallyIgnoredType = false } } end`
  - `loc_auto_draw_notification.script.lua` (every base type script is `.tl`): returns `{ useDataState = function(params) return { title = …, description = …, icon = "::/game_mechanics/finance/icons/symbol_hand_dollar.tga", onClick = … } end }`
- Send it from the engine: `api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd("", "Notifications", "add", { type = "<modId>::/…/loc_auto_draw_notification.script", params = {…plain data…}, autoDismissDuration = 60000 }))`. The base default is `notification_util.defaultAutoDismissDurationMs`.
  - `add` events are dropped while notifications are paused (at mission start) and for ignored types.
  - `useDataState` runs in the GUI.
- `NotificationGuiData` = `title`, `description`, `icon`, plus optional `onClick(stack, dryRun)`, `wouldClick`, `soundOnMount`, `progress`, `status` and others. The rank-up notification's `onClick` opens the Company window; a LoC notification can open the LoC window the same way.
- Icon paths are written without `@2x` (file `x@2x.tga`, path `x.tga`). Finance icons:
  - `::/game_mechanics/finance/icons/symbol_hand_dollar.tga`
  - `::/gui/context_helper/icons/menu_loans.tga`
  - `::/gui/construction/menu/symbol_coin_stack.tga`
  - `::/gui/entity_window/icons/symbol_dollar_arrow.tga`

---

## GUI integration

- **Extension points** (each is a resource of type `react-plugin ::<Name>` with `data.filePath = "<modId>::/…script@RecipeName"`, registered through `react.RegisterPluginRecipe(ext, name, fn)`). `react.lua getPlugins` sorts by **`order`** and supports an optional `condition` filePath. The base earnings plugin's `priority` field isn't read, so use `order`.

  | Extension point | Source | LoC use |
  |---|---|---|
  | `GameBarInfoDisplayExtension` | `gui/game_bar/game_bar_widgets.tl:70` | the game-bar credit indicator (template: `gui/game_bar/game_bar_display_earnings_plugin/`) |
  | `MainModButtonAreaExtension` | `gui/main/main_mod_button_area.tl` | an "open LoC window" button; once any plugin exists, the radial menu gains a "Mods" entry that focuses this bar |
  | `RadialMenuExtension` | `gui/main/radial_menu_extension.tl` | a wrapper extension point for `builtin.RadialMenuChild`, i.e. a LoC entry directly in the radial menu |
  | `ModEntryPointExtension` | `gui/main/mod_entry_point.tl`, mounted in `game.tl:84` | an invisible root mount to host the LoC tool and window and its event listeners |

- **The LoC window is its own tool window:** `tool_react_util.registerToolWithWindow(name, windowId, WindowRecipe)`, opened with `firePushToolEvent`, the same way the Finances and Company windows open.
- **Company and Finances windows can't be extended.**
  - `company.tl` keeps `CompanyWindowContent`/`CompanyWindow` local and returns only `CompanyTool`.
  - The Finances module keeps `FinanceAccount`/`FinancesWindow` local and returns only `FinanceTool`.
  - Neither has an extension point, and `ReplaceRecipe` needs the recipe object, which isn't exported. The BRIEF §6 stretch goal (a tab in the Company window) is therefore not feasible.
- **Game-bar money figure:** `MoneyDisplay` is a local recipe (`game_bar.tl:209`), switched by `GameBarParam.setup.money.show`/`editable`. The only way to change it is to replace the exported `game_bar.GameBar` and call `react.CallOriginalRecipe` with modified params. `CallOriginalRecipe` ignores other mods' replacements, so two mods doing this conflict (high risk).
- `ReplaceRecipe` only works during the `react-replacement-config` phase (`bootstrap_game.tl`). The replacement "must be fully compatible", and `CallOriginalRecipe` doesn't work for builtins.

## Design rules

- **Event names are global:** `makeScriptingSendEventCmd` broadcasts to all scripts, and subscriptions match by name. Prefix every LoC event (`LineOfCredit_Draw`, `LineOfCredit_Repay`, `LineOfCredit_SetAutoDraw`, `LineOfCredit_EnsureCash`, …).
- Commands sent from the engine state run immediately; commands from the GUI run in the next simulation step. Only the engine script books journal entries or writes the ledger.
- **Infinite money:** `getPlayersBalance(player) == nil` is engine behaviour when money is infinite; `account.tl:16` (the Finances window's Loans tab) and the game bar branch on it. Disable the LoC when it is nil or `api.res.getBaseConfig().noCosts == true`.
- `api.engine.config.getModParams()[modId]` returns our params. Capture the mod id at load time (`getCurrentModId`), because `getOwningModId` can't be called from helper files.
- Game-script resource names come from the file path. Never move or rename `line_of_credit.gs.lua` after release.
- Mod layout, following the bundled mods: `mod.json`, `_metadata/modinfo.json` and `content/…`. Every bundled mod also ships a `_content.json` listing its content files (`{"archives": null, "files": ["mod.script.tl"]}`). Keep it in the mod folder and check whether the Mod Hub publisher regenerates it.

---

## Building with cash ≤ 0, funded from the LoC

**Verdict:**
- The engine's "not enough money" check can't be overridden or bypassed. It's engine-native: no script in the base sources contains it.
- No API intercepts a build before cost validation.
- An overdraft poller that keeps cash near zero can't fund builds, because the check compares the cost with cash before the purchase.
- Two routes work: pre-funding at preview time (below), or the [two-pools model](#two-pools-model-credit-parked-in-the-engine-balance).

### Hooks that exist

- **Builder events:** `builder.proposalCreate` (preview), `builder.proposalPrepareForApply` (just before apply; company reserves permits here) and `builder.proposalApply` (built).
  - **The param is a positional table** `{ Proposal, ProposalData [, {Entity} result] }` (`company.script.tl:561`, `mission_sim.script.tl:270-283`), so read the cost as `param[2].costs`. `ProposalData.errorState { critical, messages, warnings, infos }` is also available. **High.**
  - Base `company.script` subscribes to these names with `state:subscribeToEvent(...)` from the engine-side `handleEvent` (on `initNewGame`/`handleLegacy`, plus the same check from `update`) and handles them in **`guiHandleEvent`**. A mod game script whose `.gs.lua` has a `guiHandleEventScript` entry receives them the same way. **High.**
  - `guiHandleEvent(userParams, state (read-only), guiState, src, id, name, param)` can return `{ errorMessages = { [msg] = true }, skipRender = bool }` for `proposalCreate`, as company does for permit exhaustion. `api.gui.fireGuiScriptEvent("", "company.lockPermits", …)` works the same way. Both are **add-only**: they block or warn, and can't clear engine errors.
- **No command interception:** `api.cmd` has only factories and `sendCommand`, with no pre-execution hook.
- `makeWorldBuildProposalCmd(proposal, context, ignoreErrors, playerInitiated)`, which has `withCostRep` to ignore costs, can't take over the player's own build. **Not viable.**
- `BaseConfig.noCosts` is global and set at load time (see [Bundled mods](#bundled-mods)). **Not viable.**

### Pre-funding at preview time (recommended for the standard design)

1. The LoC script's `guiHandleEvent` receives `builder.proposalCreate`, reads `param[2].costs` and the current cash, and keeps its debounce data in the writable `guiState`.
2. If `cost > cash` and the shortfall fits within `available`, it sends `makeScriptingSendEventCmd("", "LineOfCredit", "LineOfCredit_EnsureCash", { target = cost + margin })`. The engine draws `min(target − cash, available)` from the live balance, so repeated events while the player drags are idempotent.
3. GUI commands run in the next simulation step, so the money arrives before a normal click. `proposalPrepareForApply` comes too late for a draw to land before apply.
4. If no `builder.proposalApply` follows within T seconds, repay the unused draw. It sits in the open month batch, which bears no interest until the month closes, so repaying costs nothing. Waive `drawFeePct` for these draws, or charge it only on apply.
5. Gate it behind a setting (`fundBuildsFromLoC`).
- Vehicle purchases have no proposal event, so only the auto-draw buffer can fund them.

### Overdraft poller (negative-cash guard only)

- **Frequency:** `update` runs every simulation step (`dt == 0` when paused). The step length isn't documented (see the LIVE checklist).
- **Tick cost:** one `getPlayersBalance` call plus a `state:get()` (about 17 µs measured by tf3-lua-bridge), and `state:set()` only when a draw happens. Tens of µs per step.
- **Behaviour:** when cash < `floor` (default 0), draw up to `floor + buffer`, capped by `available`. Hysteresis is required (buffer ≈ a month of running costs, or `targetBalance`). Aggregate notifications to one per day.
- **Interaction with the per-day auto-draw:** both use the same engine draw path, which recomputes from the live balance, so they can't double-draw.
  - The daily check (and the one after month-turn processing) refills to `targetBalance` below `triggerBelow`.
  - The per-step guard fires below `floor`, which is lower than `triggerBelow`.
  - When `available == 0`, post one notification and stop.

---

## Two-pools model (credit parked in the engine balance)

The mod books the undrawn credit into the engine balance and tracks real cash = balance − parked. Whenever the balance falls below the parked amount, the difference is a draw.

**Verdict:**
- Feasible, and it lets the player build with real cash ≤ 0 without any hook: the engine check sees `balance = real cash + parked`.
- **Recommended form: a hybrid that parks a bounded buffer** (`min(undrawn, bufferTarget)`, sized to about `targetBalance` or 1–2 months of spending, topped up with hysteresis), not the whole limit. That caps the display distortion and the removal exploit at the buffer size. Parking the full limit should be an opt-in at most.

### Journal category

- No category nets out everywhere, because every booking changes the balance.
- **`LOAN` is the right category.** Debt is derived from `LOAN` entries ([§1](#1-journal-booking)), so parking raises balance and debt together, and company value (`totalAssets + balance − debt`) stays flat. The side effect: "New Loans" and the debt chart include the parked amount, which overstates debt by the undrawn credit.
- `OTHER` or `INCOME` would show the parked credit as income and inflate company value. Don't use them.
- Bookings over the line's life:

  | Event | Booking |
  |---|---|
  | Open | `LOAN +parked` |
  | Draw | none (an internal move from parked to drawn) |
  | Principal repayment | `LOAN −principal` |
  | Interest | `INTEREST −interest` |
  | Limit decrease or close | `LOAN −Δparked` |
  | Limit increase, or buffer top-up | `LOAN +Δ` |

### Display

- Recommended: a `GameBarInfoDisplayExtension` plugin showing "Cash $X · Credit $Y". It's additive, so there's no conflict risk; the base money figure keeps showing the full balance.
- Hiding the base figure means replacing `GameBar` (see [GUI integration](#gui-integration)), which carries a high conflict risk. Even then, the radial menu, the Finances window and the savegame list (`GameMetadata.balance`) still show the full balance.

### Other readers, and mod removal

- **Misled:**
  - Every base money display.
  - Every affordability check, including the vehicle store, construction and perks. Base loan Repay (`remainingPrincipal <= balance`) can then be paid from credit, which counts as a draw.
  - Other mods that read `getPlayersBalance` or `ACCOUNT.balance`.
  - The game's negative-cash rules, which apply only once real cash plus the parked amount is exhausted.
- **Unaffected:**
  - Rank: XP is world population.
  - AI: the company state is player-only.
  - Achievements: already off, because `cosmetic` is false.
- **Removal:** there's no uninstall hook. The parked money stays as free cash, and the `LOAN` debt stays in the charts. With the full limit parked, a player could open a line, save, remove the mod and keep the limit. Mitigations:
  - the hybrid buffer;
  - a "Close line" action that unparks the credit;
  - `severityRemove: Critical` with a clear description.

### Draw detection

- There's no journal or balance-change event. Poll in the engine `update` every step:
  - `deficit = parked − balance`; if it's > 0, draw `min(deficit, parked)` into the current month batch and `state:set()`.
  - It's idempotent, lags at most one step, and costs tens of µs.
- When real cash is short, scheduled LoC payments become new draws, so the line capitalises its own payments. **Decision needed:** allow this (default, with a warning) or block it.

---

## Bundled mods

- **`urbangames_no_costs`:**
  - Files: `mod.json`, `_metadata/modinfo.json`, `_content.json`, `content/mod.script.tl`.
  - `mod.json`: `modId "urbangames_no_costs_1"`, `revision 1`, `params null`, `preRunScript "urbangames_no_costs_1::/mod.script@preRunFn"`, `severityAdd "None"`, `severityRemove "None"`.
  - The whole mechanism is `preRunFn` running `baseConfig.noCosts = true`. It has no money-check hook, no interception and no runtime code.
  - Nothing documented changes `noCosts` while the game runs, and the flag makes everything free.
- **`urbangames_sandbox`:** its `preRunFn` sets `baseConfig.sandboxMode = true`, which enables the money editor and the sandbox editor plugins.
- **`urbangames_tycoon`:** its `postRunFn` sets `companyGrowthConfig.enforcedLevel = 15` ([§2](#2-rank)).
- **`urbangames_vehicles_no_end_year`:** its `runFn` has `addModifier("loadModel", …)`; it uses the `function data() return {…} end` Lua form.
- What the LoC reuses: the infinite-money check, the `preRunFn(captureParams, configDict, allModParams, baseConfig)` signature, and the folder layout including `_content.json`. It doesn't copy the `_1` id suffix (versions go in `revision`), and its `severityRemove` is `Critical`.

---

## LIVE checklist

These need a running game. tf3-lua-bridge isn't installed on the dev machine yet.

1. Does `LOAN ±X` move `Account.loan` and the debt chart as inferred in §1?
2. Does `param[2].costs` from `builder.proposalCreate` equal the displayed cost? Does the money error clear once cash rises, without moving the mouse?
3. With the mod added to an existing save, do `update`/`handleEvent` fire, and is `handleLegacy` sent?
4. Does a notification type implemented as `.script.lua` load?
5. Can mods be enabled for campaign missions? Is the `mission.gs` state empty in a free game?
6. Console approval after a private Mod Hub upload.
7. What is the `dt` and game-time delta per `update` step at 1×, 2× and 4× speed?
8. For two-pools: do game-bar earnings exclude `LOAN` entries?
