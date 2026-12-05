# Builder proposal events

Used for **pre-funding builds** from the LoC when cash is below preview cost (see repo NOTES § "Building with cash ≤ 0").

## Event names

Subscribe in game script (engine `handleEvent` on `initNewGame` / `handleLegacy`, or lazy from `update`):

| `name` | When |
|--------|------|
| `builder.proposalCreate` | Player previews a construction (cost known) |
| `builder.proposalPrepareForApply` | Immediately before apply; company reserves permits here |
| `builder.proposalApply` | Construction applied / built |

`builder.proposalPrepareForApply` is easy to miss in high-level docs; LoC cannot rely on it for funding (too late for deferred GUI commands to land before apply).

## Payload shape (gotcha)

**Not** `{ proposal = …, data = … }`. Base casts:

```text
param as { Proposal, ProposalData [, {Entity} result ] }
proposal = param[1]
data     = param[2]
```

(`company.script.tl:561–563`, `mission_sim.script.tl:270–283`.)

**Cost:** `data.costs` (and `data.errorState` with `critical`, `messages`, `warnings`, `infos`).

**LIVE:** whether `data.costs` always equals UI-shown cost; whether engine money errors clear when cash rises after a failed apply.

## Handler context

Base `company.script`:

- Subscribes via `state:subscribeToEvent("builder.proposal…")` from engine `handleEvent`.
- Handles logic in **`guiHandleEvent`** (`GameScriptWithGui`), not engine `handleEvent` for permit checks.

A mod game script whose `.gs.lua` exposes `guiHandleEventScript` and subscribes to the same **names** receives builder events on the GUI path. No `subscribeToAllEvents` required.

Signature (`gamescript.d.tl`):

```text
guiHandleEvent(userParams, stateReadOnly, guiState, src, id, name, param) → any
```

Use **`guiState`** for idempotent pre-fund debounce (target cash + margin).

## Return contract (`proposalCreate`)

Company returns permit exhaustion errors like:

```text
{
  errorMessages = { [localizedString] = true, ... },
  skipRender = boolean
}
```

Same pattern as `api.gui.fireGuiScriptEvent("", "company.lockPermits", …)`. **Add-only:** cannot remove or override engine "not enough money" failures.

**Verified in sources:** no script implements affordability checks; insufficient funds is **engine-native** (rg over base sources). LoC cannot hook command execution (`api.cmd` has no pre-hook). `makeWorldBuildProposalCmd(..., ignoreErrors, ...)` is not a viable player-build replacement.

## Recommended pre-fund flow (LoC design)

1. `guiHandleEvent` → `builder.proposalCreate`: if `cost > cash` and shortfall ≤ `available`, send `LineOfCredit_EnsureCash` via `makeScriptingSendEventCmd` with target `cost + margin`.
2. Engine script draws `min(target - cash, available)` on next step(s).
3. Optional timeout: repay unused draw if no `builder.proposalApply` within T seconds (open-month batch, no interest until month close).
4. Gate behind mod param `fundBuildsFromLoC`.

**Vehicle purchases** lack proposal events; only auto-draw buffer can cover them.

## Permits interaction

On `proposalCreate`, company counts permits using `getCompanyProgressionState` and `guiState.reservedCountPerType`. LoC pre-fund does not replace permit checks; both can return `errorMessages`.