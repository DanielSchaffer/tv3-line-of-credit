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

`api.engine.util.proposal` has two calls that return a `Proposal` for `makeWorldBuildProposalCmd(proposal, nil, ignoreErrors, playerInitiated)`. What a swapped town building is like afterwards: [../game-mechanics/buildings.md](../game-mechanics/buildings.md#placing-a-building-by-script).

- **`refreshConstruction(entity, file)` works on a town building with another type's file** (**game**, a home to a shop and a home to an industry building).
- **It drops the last extension of `file`, so pass `….con.lua`.** Given `….con`, the game logs `Refreshing construction: … for file …/c_com_l1_3x4_01`, finds no such resource (`Assertion '(iindex)>(-1)' failed`) and makes no proposal (**game**). Shipped missions pass `….con.lua` (missions 04, 06 and 08, `substitute_constructions` with `useRefreshFn`; **files**).
- **`createProposalReplaceConstruction(entity, params, file)` takes the `….con` name**: `landmark_requirements.tl` passes the name it has just looked up with `constructionRep.find` (**files**). On a town building it did not work on the two homes tried, even with cargo names; why is not known (**game**).
- **Cargo types in a construction's `params` are names, not ids.** For a town building `params.cargoTypes` is `{ { name, factor }, … }` and goes straight into the stock list (`townbuildingutil.lua`, **files**). `TOWN.cargoNeeds` holds ids, so convert with `api.res.cargoTypeRep.getName(id)`. With ids the replace call fails: `Value is not a string, but a number`, then `Error in createProposalReplaceConstruction` (**game**).
- **A failed call does not throw.** The type file says the replace call returns nil then. The error comes from the next call, `makeWorldBuildProposalCmd`: `Error decoding argument #2: The lua object can't be cast to desired type` (**game**). That is the missing proposal, not the nil context, which shipped scripts pass everywhere (**inferred**). The real cause is in the log lines just above it.
- **`proposal.makeProposalData(proposal).errorState` tells why a swap was refused** (**files**).
- **`refreshConstruction` has no argument for params** (**files**). A town building's stocks are made from `params.cargoTypes`, one input stock per entry (`townbuildingutil.lua`), and `makeTownUpdateCargoNeedsCmd(town, needs, true)` "updates all buildings immediately" (`cmd.d.tl`) (**files**). Sending a town the needs it already has gave each of four swapped buildings the town's cargo list and input stocks for its new type within a day; the town's own nearest building of that type kept its cargo list in all four (**game**, 2026-12-30, by Daniel). Other buildings were not compared.

## Changing a road by script

Everything here is read from files; none of it is tried in game.

- No command sets a field of an existing street segment. A script builds it again: a `SimpleProposal` with the segment in `streetProposal.edgesToRemove` and a `SegmentAndEntity` in `edgesToAdd` (`entity = -1`, `comp` the changed `BaseEdge`, `streetEdge` its `BaseEdgeStreet`, `type = 0` for a street), sent with `makeWorldBuildProposalCmd(proposal, nil, false, false)`. The game's `mission/tasks/auto_builder/electrify.tl` changes rail segments this way.
- The segment gets a new entity. Its nodes are the same ones (**inferred**).
- `SegmentAndEntity.playerOwned` is optional; left unset, the segment belongs to nobody. With no build context and `playerInitiated` false, no charge is expected (**inferred**).

## A station needs a terminal

- **A construction with a station subconstruction that has no terminals crashes the game when placed** (**game**, 2026-12-28): `Assertion '!subconstruction.station->terminals.empty()' failed` (`create_proposal_data.cpp`).
- `industryutil.lua` adds a station subconstruction whenever the construction has a terminal list, even an empty one (**files**). `params.disableStation` skips it (**files**), and a depot and a market built that way place (**game**, 2026-12-28).
