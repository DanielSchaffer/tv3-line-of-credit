# Engine integration

## Journal (engine adapter only)

The game script (via the planned `engine_adapter.tl`, not yet in the tree) is the **only** writer to the journal. GUI sends events; adapter books:

| Ledger effect | `JournalEntry.Type` | Sign |
|---------------|---------------------|------|
| Draw | `LOAN` | `+amount` |
| Principal repay | `LOAN` | `−principal` |
| Interest billed | `INTEREST` | `−interest` |
| Draw fee | `OTHER` | `−fee` |

Always `time = -1` (base loan convention). Whole-dollar integers; last payment of a batch carries rounding remainder (`ledger.tl`).

**LIVE:** confirm custom `LOAN` lines update Finances debt like base loans ([finance-journal-loans](../api/finance-journal-loans.md)).

Disable accounting when `getPlayersBalance == nil` or `api.res.getBaseConfig().noCosts == true`.

## Events

Prefix every mod event name: `LineOfCredit_Draw`, `LineOfCredit_Repay`, `LineOfCredit_SetAutoDraw`, `LineOfCredit_EnsureCash`, … Use `id == "LineOfCredit"` (or similar) in `handleEvent` alongside `name`. Never subscribe using bare `Repay` / `Obtain`.

Only the engine script books journal entries or mutates LoC state.

## Game script lifecycle

Planned resource: `line_of_credit.gs.lua` under mod `content/` (path fixes `modId` permanently).

On load / existing save:

- Initialize or `migrate` when state missing or `version` < `config.STATE_VERSION`.
- Subscribe from `update` when `not state:hasEventSubscriptions()`.
- On first init, set `lastMonthProcessed` to current `floor(gameTime / getDefaultMonthDuration())` so past months are not billed retroactively.

Authoritative data in `state:get()` / `set()` only.

## Time scheduling

Month index `m = floor(gameTime / getDefaultMonthDuration())`; day index `d = floor(gameTime / getDefaultDayDuration())`.

In `update`: skip when `dt == 0` or balance is nil. While `lastMonthProcessed < m`, process one month (idempotent catch-up). Daily hooks when `d ~= lastDayProcessed`.

This uses **global month boundaries**, unlike per-loan anchors in base `loan.script.tl`. Both use simulation `gameTime`.

## Company rank

Eligibility and offer tier read `company_progression_util.getCompanyProgressionState(player)`:

- Prefer `level`, else `potentialLevel`.
- Default minimum rank param: **3 (Engineer)** (`config.tl`).
- Poll once per game day; no event subscription.

**Tycoon mod:** `enforcedLevel = 15` makes rank read maxed. Detect `enforcedLevel ~= nil` via `company_growth_config.res`; decide whether standing uses `potentialLevel` in that case (product choice).

## Base loan credit history

Read `::/game_mechanics/finance/loan.gs` state; track `obtainedLoans[*].id`. Each id that disappears (scheduled payoff or early repay) → `recordBaseLoanRepaid` (+1 history point).

Limit anchor for offers: `max(amount)` over non-empty `availableLoans`; cache last good value when slots are empty (not the size label).

## When the mod is disabled

Persist `state.disabled` when any signal fires; combine for reliability:

1. `initMission` or `initTutorial` (`id == ""`).
2. Active mod id in `getModParams()` matching `urbangames_campaign_mission_*`.
3. `::/mission/mission.gs` state has non-empty `tasks`.
4. `getModParams()[""]["isMapEditor"]`.
5. Infinite money / `noCosts` as above.

`initMission` is not re-sent on mission save reload — persistent flag matters.

Free Game only; removing the mod erases outstanding balance (player-facing rule).

## Build pre-funding (`fundBuildsFromLoC`)

Engine cannot override insufficient-funds on apply ([builder-proposals](../api/builder-proposals.md)).

Recommended flow when param enabled:

1. `guiHandleEvent` on `builder.proposalCreate`: read `param[2].costs` and cash; debounce in `guiState`.
2. If `cost > cash` and shortfall ≤ available credit, `makeScriptingSendEventCmd` → `LineOfCredit_EnsureCash` with `target = cost + margin`. Engine draws `min(target − cash, available)` on the next step(s).
3. If no `builder.proposalApply` within T seconds, repay unused draw (open-month batch; waive draw fee for these jit draws or charge only on apply — mod policy).
4. `proposalPrepareForApply` is too late for deferred GUI commands to fund apply.

Vehicles have no proposal event; only auto-draw buffer can cover them.

## Notifications

Type pair under mod `content/` (e.g. `loc_auto_draw_notification.res.lua` + `.script.tl`). Send:

```text
makeScriptingSendEventCmd("", "Notifications", "add", {
  type = "<modId>::/…/loc_auto_draw_notification.script",
  params = { … },
  autoDismissDuration = …,
})
```

`useDataState` can set `onClick` to open the LoC tool window (`firePushToolEvent`). Icon example: `::/game_mechanics/finance/icons/symbol_hand_dollar.tga`.

Respect notifications `paused` during missions.

## GUI

Planned:

| UI | Mechanism |
|----|-----------|
| Game bar indicator | `GameBarInfoDisplayExtension` plugin (template: earnings plugin) |
| Open window | `MainModButtonAreaExtension` and/or `RadialMenuExtension` |
| Root mount | `ModEntryPointExtension` for tool + listeners |
| Main window | `registerToolWithWindow` + `firePushToolEvent` |

No Finances or Company tab — those windows are not extensible ([gui-react-plugins](../api/gui-react-plugins.md)). Do not replace `GameBar` for money display.

GUI reads state; sends `LineOfCredit_*` events only.

## Debug

Mod params: `debugRankOverride`, `debugHistoryOverride`, `debugPanel` (force month turn). See repo root README for in-game testing.