# Game script lifecycle and state

Types: `scripts/gamescript.d.tl`. Mods ship a **game script** resource (`*.gs.lua` / `.gs` + `.script`).

## Resource file

A `*.gs.lua` file is a data file. `data()` returns `{ updateScript = { fileName = "<name>.script@update" }, handleEventScript = { fileName = "<name>.script@handleEvent" }, … }`, and may also set `postUpdateScript`, `guiUpdateScript` and `guiHandleEventScript`. The base `loan.gs.lua` sets the first two. Evidence: read from files (`loan.gs.lua`, `gamescript.d.tl`), not tested in game.

TF3 game scripts keep their state through `GameScriptState` (`state:get()` / `state:set()`). The `save` / `load` callbacks and `game.interface.sendScriptEvent` that the wiki's Game Scripts page describes are not in the TF3 definitions.

## Interfaces

### `GameScript<StateT>`

| Callback | When |
|----------|------|
| `update(userParams, state, dt)` | Each simulation step (`dt == 0` when paused) |
| `postUpdate(...)` | After all `update` calls |
| `handleEvent(userParams, state, src, id, name, param)` | Subscribed events (engine thread) |

### `GameScriptWithGui<StateT, GuiStateT>`

| Callback | When |
|----------|------|
| `guiUpdate(userParams, stateReadOnly, guiState)` | GUI frame |
| `guiHandleEvent(userParams, stateReadOnly, guiState, src, id, name, param)` | GUI-delivered events |

In `guiHandleEvent`, engine `state` is **read-only**; `guiState` is writable (debounce, UI-only caches).

## State API

`GameScriptState<T>`:

| Method | Purpose |
|--------|---------|
| `get()` / `set(T)` | Persisted script state |
| `get_native()` / `set_native()` | Raw table interop |
| `hasEventSubscriptions()` | Any subscription registered |
| `subscribeToEvent(name)` | Subscribe by global event **name** |
| `subscribeToAllEvents()` / `subscribeToNoEvents()` | Broad control |

Module-level globals can exist in multiple Lua VM copies; durable data belongs in `state:get()` / `set()`.

- **game** (2026-12-27, a 13,700-resident save with 48 lines): one game script loaded once (a single "Creating entity for newly added GameScript" line for `town_growth.gs`), yet module-level variables of a script module existed in several copies after that one load: 4 first-`update` runs before the first `Resetting Lua StateProvider` line and 11 by the end of the log, more appearing during play. Each copy ran its own first-`update` code (a `started` flag set per copy), kept its own counters and timers, and ran its own `update` calls; they logged from the same `update` hook, with interleaved lines, so a log line cannot be tied to one copy. A module-level flag, timer or counter therefore means once per copy, not once per game.
- **game**: `state:get()` is shared between the copies (a state-gated log line appeared once per town although every copy stepped); see `docs/urban-development/README.md`, "Copies of the script module". Reading it from 10 copies agrees: they returned the same `state:get()` values (21 controlled towns, call counts equal or within a few of each other at the same game time, and rising together).
- **game**: the log shows `Resetting Lua StateProvider` shortly after the load finished. The copies look like extra Lua states the engine creates, not reloads of the script's saved state (inferred).
- **game** (2026-12-29, a save with 16 towns, normal speed): the calls are shared out between the copies rather than each copy getting every step. One copy, doing work only it held, got 283 `update` calls in about 590 s of game time, one in about 10 of the 200 ms simulation steps (the step length is **inferred** from logged `gameTime` values, all multiples of 200). Time a copy's work by how many calls it gets, not by steps. Not measured at higher game speeds.

## Lifecycle events (`id == ""`)

| `name` | Typical base behavior |
|--------|----------------------|
| `initNewGame` | New free game; reset / subscribe |
| `initNewGameFromMap` | Map-based new game |
| `initMission` | Mission start; stricter resets (e.g. notifications paused) |
| `initTutorial` | Tutorial flow |
| `handleLegacy` | Save upgrade or mod added mid-save; migrate, subscribe |

**Adding a mod to an existing save:** `initNewGame` does not run. Base pattern: init in `update` when state empty; subscribe when `not state:hasEventSubscriptions()` (`loan.script.tl:38–41`).

## Mission framework signal

`::/mission/mission.gs` holds `MissionState` (e.g. `tasks`). `initMission` fires at mission start; it is **not** re-sent when reloading a mission save.

## Infinite money

`getPlayersBalance(player) == nil` → infinite money. `BaseConfig.noCosts` can be set in mod `preRunFn` (`urbangames_no_costs`).

## Resource identity

Game script resource names derive from file paths. Renaming after release breaks saves unless migrated.

## Entity lookup

```text
api.engine.system.gameScriptSystem.getEntityForGameScript(resName) → Entity
api.engine.getComponent(entity, api.type.ComponentType.GAME_SCRIPT)
```

## Mod game scripts that handle events

`town_growth.gs.lua` (urban-development) sets `updateScript` and `handleEventScript` like the base `town_cargo.gs.lua`, and calls `state:subscribeToEvent(name)` for `OnCalcTicketPrice`, `OnToArriveAtDestination` and `addExperiencePercentage` from `update`. That a mod's game script resource in `content/` is found and updated every step: **game** (the growth experiment's `growth_test.gs.lua` logged each cycle). A mod script that subscribes to `OnCalcTicketPrice` from `update` receives it in `handleEvent`, once per delivered item (**game**: a test script's item count rose with the town's `getTownDeliveriesStats` total, and a second mod subscribed in the same run received the events too; [cargo-industry-stocks.md](cargo-industry-stocks.md)). The other two events were not checked this way.
