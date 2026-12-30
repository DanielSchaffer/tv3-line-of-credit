# Builder proposal events

## Event names

Subscribe from game script (`initNewGame` / `handleLegacy` or lazy in `update`):

| `name` | When |
|--------|------|
| `builder.proposalCreate` | Construction preview; cost known |
| `builder.proposalPrepareForApply` | Just before apply (company reserves permits) |
| `builder.proposalApply` | Construction applied |

GUI-initiated commands from events after `proposalCreate` still execute on the **next simulation step**, so cash credited there arrives before a later apply click under normal pacing, not necessarily before synchronous apply in the same frame.

## Payload

Positional table, not named fields:

```text
param as { Proposal, ProposalData [, {Entity} result ] }
proposal = param[1]
data     = param[2]
```

(`company.script.tl:561–563`, `mission_sim.script.tl:270–283`.)

- **Cost:** `data.costs`
- **Errors:** `data.errorState.critical`, `messages`, `warnings`, `infos`

**LIVE:** whether `data.costs` always matches UI; whether money errors clear when cash rises after a failed apply.

## Handler thread

Base `company.script` subscribes in engine `handleEvent`, handles permits in **`guiHandleEvent`**. Mod scripts with `guiHandleEventScript` and the same subscriptions receive events on the GUI path.

```text
guiHandleEvent(userParams, stateReadOnly, guiState, src, id, name, param) → any
```

## Return value (`proposalCreate`)

```text
{ errorMessages = { [localizedString] = true }, skipRender = boolean }
```

Same idea as `api.gui.fireGuiScriptEvent("", "company.lockPermits", …)`. **Add-only** — cannot override engine "not enough money".

## Affordability

No script in base sources implements fund checks; insufficient cash is **engine-native**. `api.cmd` has no pre-execution hook. `makeWorldBuildProposalCmd(..., ignoreErrors, ...)` is not a substitute for normal player builds.

## Permits

`proposalCreate` uses `getCompanyProgressionState` and `guiState.reservedCountPerType`; `proposalPrepareForApply` reserves counts; `proposalApply` clears them (`company.script.tl:559–585`).

## Swapping a construction's file by script

`api.engine.util.proposal` has two calls that return a `Proposal` for `makeWorldBuildProposalCmd(proposal, nil, ignoreErrors, playerInitiated)`. Failures below are from the `TSEED` run of 2026-12-30 (**game**); the corrected calls have not run yet (**LIVE**).

- **`refreshConstruction(entity, file)` drops the last extension of `file`.** Given `….con`, the game logged `Refreshing construction: 21512 for file …/c_com_l1_3x4_01`, found no such resource (`Assertion '(iindex)>(-1)' failed`) and made no proposal (**game**). The shipped missions that use it pass `….con.lua` (missions 04, 06 and 08, `substitute_constructions` with `useRefreshFn`; **files**).
- **`createProposalReplaceConstruction(entity, params, file)` takes the `….con` name**: `landmark_requirements.tl` passes the name it has just looked up with `constructionRep.find` (**files**).
- **Cargo types in a construction's `params` are names, not ids.** For a town building `params.cargoTypes` is `{ { name, factor }, … }` and goes straight into the stock list (`townbuildingutil.lua`, **files**). `TOWN.cargoNeeds` holds ids, so convert with `api.res.cargoTypeRep.getName(id)`. With ids the call fails: `Value is not a string, but a number`, then `Error in createProposalReplaceConstruction` (**game**).
- **When either call fails it does not throw.** The type file says the replace call returns nil then. The error comes from the next call, `makeWorldBuildProposalCmd`: `Error decoding argument #2: The lua object can't be cast to desired type` (**game**). That is the missing proposal, not the nil context, which shipped scripts pass everywhere (**inferred**). The real cause is in the log lines just above it.
