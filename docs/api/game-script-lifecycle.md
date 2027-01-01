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

A script that has saved nothing yet gets an **empty table** from `state:get()`, not `nil`, so `state:get() or newState()` never makes the first state. Test for a missing field, or `next(state) == nil`. **game** (2026-12-31: a script added by a mod, on a new map, found its fields nil and the table not nil) and **files** (`towns.script.tl` tests `next(townsState) == nil`).

Module-level globals can exist in multiple Lua VM copies; durable data belongs in `state:get()` / `set()`.

- **game** (2026-12-27, a 13,700-resident save with 48 lines): one game script loaded once (a single "Creating entity for newly added GameScript" line for `town_growth.gs`), yet module-level variables of a script module existed in several copies after that one load: 4 first-`update` runs before the first `Resetting Lua StateProvider` line and 11 by the end of the log, more appearing during play. Each copy ran its own first-`update` code (a `started` flag set per copy), kept its own counters and timers, and ran its own `update` calls; they logged from the same `update` hook, with interleaved lines, so a log line cannot be tied to one copy. A module-level flag, timer or counter therefore means once per copy, not once per game.
- **game**: `state:get()` is shared between the copies (a state-gated log line appeared once per town although every copy stepped); see `docs/urban-development/README.md`, "Copies of the script module". Reading it from 10 copies agrees: they returned the same `state:get()` values (21 controlled towns, call counts equal or within a few of each other at the same game time, and rising together).
- **game**: the log shows `Resetting Lua StateProvider` shortly after the load finished. The copies look like extra Lua states the engine creates, not reloads of the script's saved state (inferred).
- **game** (2026-12-29, a save with 16 towns, normal speed): the calls are shared out between the copies rather than each copy getting every step. One copy, doing work only it held, got 283 `update` calls in about 590 s of game time, one in about 10 of the 200 ms simulation steps (the step length is **inferred** from logged `gameTime` values, all multiples of 200). Time a copy's work by how many calls it gets, not by steps. Not measured at higher game speeds.

## Threads and parallel work

### Game scripts

- The [wiki's Game Scripts page](https://wiki.transportfever3.com/doku.php?id=modding:scripting:gamescripts), which says it is not yet adapted for TF3, has `updateScript` "executed in parallel for every game script" and says it "may not write the state itself". It speaks of every game script, not of copies of one. The base TF3 `loan.script.tl` calls `state:set()` from `update`, so the second statement does not describe TF3 (**files**).
- "The engine runs game scripts on its Sim Pool threads, each with its own Lua state": **community**, reverse-engineered ([road names notes](https://github.com/k8se10/TF3OpenAPI/blob/main/re_notes/map_export/road_names.md); [Lua VM notes](https://github.com/k8se10/TF3OpenAPI/blob/main/re_notes/scripting/lua_vm.md) list the Sim Pool threads as running `update`). This would explain the module copies above (**inferred**).
- The game binary has a symbol for `ThreadPool::Enqueue` of `GameScriptSystem::Update` work that returns a `JoiningFuture` (**files**). That the simulation waits for that work is **inferred** from the name.
- Unknown: whether copies of one script run at the same time, when the engine adds copies, and whether an `update` has a time budget.

### GUI: work in another thread

These are GUI (react) calls (`base/tealdef/scripts/react.d.tl`, `gui/main/react.lua`, `gui/main/engine_react_util.tl`). All **files**, not tested in game.

- `react.enqueueParallel(useFnName, params, join)` "computes result in another thread". `useFnName` is a `file.script@table.function` reference. The function gets `params`; its return value is passed to `join(result, params)` on the main thread, once the parallel react work is complete.
- `engine_react_util.useStepStateParallel(useFnName, params, finalize, …)` wraps it as react state: it calls the function directly for the first value, then enqueues it on every GUI step and stores `finalize(result, params, old)` when that differs.
- The function is not limited to its params. The base `town_util_parallel.script` functions, used by the town windows, `ug_require` modules and read the engine through `api.engine` (components, systems, `util`), another game script's state among them, and `api.res`. Unknown: whether it may send commands or call GUI APIs, and what module-level variables it sees.
- `react.enqueueDeferredStep(fn, scope)` runs `fn` "with restricted api, in parallel to rendering preparations"; the restriction is not listed. `onStepTimer` callbacks run this way.
- `getGameStepTimes()` returns the simulation update time and is GUI only (`api/tealdef/api/gui.d.tl`).
- `Async<T>` (`api/tealdef/api/type.d.tl`) wraps the game's own tasks, such as listing savegames. No declaration that submits a mod's function as one was found.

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

`api.engine.getComponent` can raise `Invalid entity`: seen while reading town buildings by ids kept from an earlier step (**game**); that those buildings had been removed is **inferred**. On an existing entity without the component it returns `nil` (**game**). Check `api.engine.entityExists(entity)` before reading an entity whose id was kept from an earlier step.

## Mod game scripts that handle events

`town_growth.gs.lua` (urban-development) sets `updateScript` and `handleEventScript` like the base `town_cargo.gs.lua`, and calls `state:subscribeToEvent(name)` for `OnCalcTicketPrice`, `OnToArriveAtDestination` and `addExperiencePercentage` from `update`. That a mod's game script resource in `content/` is found and updated every step: **game** (the growth experiment's `growth_test.gs.lua` logged each cycle). A mod script that subscribes to `OnCalcTicketPrice` from `update` receives it in `handleEvent`, once per delivered item (**game**: a test script's item count rose with the town's `getTownDeliveriesStats` total, and a second mod subscribed in the same run received the events too; [cargo-industry-stocks.md](cargo-industry-stocks.md)). The other two events were not checked this way.

A game script read another mod's script state this way, found with `api.engine.system.gameScriptSystem.getEntityForGameScript("<modId>::/<path>.gs")`, and saw it change over time. **game** (2026-12-30, by Daniel)

## Errors inside engine callbacks

A Lua error thrown inside the function given to `forEachEntityWithComponent` passes through the engine before a `pcall` around the loop catches it. The `pcall` then gets only `std::exception`; the real message is in the log just before it (`Error message: ...`, with the stack). **game** (2026-12-31)

- Each such error also writes a minidump of about 2.4 MB to `crash_dump/`, although the game goes on. Writing one took 82 ms (median of 625, 68 to 121 ms, from the files' creation and last write times). An error on every `update` gave about 11 dumps a second, which took about 0.9 s of each second. **game** (2026-12-31)
- An error outside such a callback, caught by `pcall`, wrote no minidump (142 errors in the same run). **game**

## Command callbacks

`api.cmd.sendCommand(cmd, callback)` called from the game script's `update` throws "Callbacks are currently disallowed". **game** (2026-12-28), seen twice: inside the function given to `forEachEntityWithComponent` (error scope `forEachEntityWithComponent`), and again after the loop, still in `update`. Being outside the entity loop is not enough.

- `sendCommand` without a callback worked in `update`, inside and outside such a loop (productivity and owner commands of a depot). **game**
- Where callbacks are allowed is only **files**: the base game scripts send commands with a callback from `handleEvent` (`finance/loan.script.tl`) and from `postUpdate` (`industries/industries.script.tl`, `upgradeIndustryAppearance`, fed by what `update` returns), never from `update` itself. Not tried in a mod.
- Without a callback, read the result on a later step from the entity's state.
