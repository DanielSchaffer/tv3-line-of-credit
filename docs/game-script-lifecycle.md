# Game script lifecycle and state

LoC will ship a **game script** resource (`*.gs.lua`) with engine hooks and optional GUI hooks. Types: `scripts/gamescript.d.tl`.

## Script interfaces

### `GameScript<StateT>`

| Callback | When |
|----------|------|
| `update(userParams, state, dt)` | Each simulation step (`dt == 0` when paused) |
| `postUpdate(...)` | After all `update` calls |
| `handleEvent(userParams, state, src, id, name, param)` | Subscribed events (engine context) |

### `GameScriptWithGui<StateT, GuiStateT>`

Adds GUI-thread callbacks:

| Callback | When |
|----------|------|
| `guiUpdate(userParams, stateReadOnly, guiState)` | GUI frame |
| `guiHandleEvent(userParams, stateReadOnly, guiState, src, id, name, param)` | Events delivered to GUI handler |

**Writable vs read-only:** engine `state` in `guiHandleEvent` is **read-only** (`GameScriptStateReadOnly`). Use **`guiState`** for debounce buffers (e.g. build pre-funding). See [builder-proposals.md](builder-proposals.md).

## State API

`GameScriptState<T>` (`gamescript.d.tl`):

| Method | Purpose |
|--------|---------|
| `get()` / `set(T)` | Authoritative persisted state |
| `get_native()` / `set_native()` | Raw Lua table interop |
| `hasEventSubscriptions()` | Whether any `subscribeToEvent` ran |
| `subscribeToEvent(name)` | Subscribe to **global event name** |
| `subscribeToAllEvents()` / `subscribeToNoEvents()` | Broad control |

Persist all LoC data in `state`; module-level globals are unsafe because scripts can load in multiple Lua states.

## Lifecycle events (`id == ""`)

Observed across base scripts (e.g. `loan.script.tl`, `notifications.script.tl`):

| `name` | Typical use |
|--------|-------------|
| `initNewGame` | New free game; reset/subscribe |
| `initNewGameFromMap` | Map-based new game; company/notifications reset |
| `initMission` | Campaign/mission start; often stricter reset + notifications paused |
| `initTutorial` | Tutorial flow (LoC may disable like mission) |
| `handleLegacy` | Save upgraded or mod added to existing save; migrate state, subscribe |

**Existing saves:** `initNewGame` does **not** run when adding a mod to a save. Base pattern: lazy init in `update` when state empty, and subscribe when `not state:hasEventSubscriptions()` (`loan.script.tl:38–41`).

**LoC rules (from NOTES):**

- Initialize/migrate when state missing or `version` stale.
- Subscribe from `update` if not yet subscribed.
- Seed `lastMonthProcessed` to current month on first init to avoid retroactive billing.

## Campaign / mission detection

Signals to disable LoC (combine for reliability):

1. `initMission` / `initTutorial` with `id == ""` → set persistent `disabled` flag.
2. Any active mod id in `getModParams()` starting with `urbangames_campaign_mission_`.
3. `::/mission/mission.gs` state has non-empty `tasks`.
4. Map editor param (see [company-rank.md](company-rank.md)).

`initMission` is **not** re-fired on mission save reload; persistent `disabled` matters.

## Infinite money / no costs

- `getPlayersBalance(player) == nil` → infinite money; skip loan/LoC accounting.
- `BaseConfig.noCosts` (set by `urbangames_no_costs` `preRunFn`) → disable LoC when true.

## Resource identity

Game script resource names derive from the file path. Do not rename the LoC `.gs.lua` after release without migration. Register the script in mod content and reference it from `mod.json` when the mod scaffold lands.

## Entity lookup

```text
api.engine.system.gameScriptSystem.getEntityForGameScript(resName : string) → Entity
api.engine.getComponent(entity, api.type.ComponentType.GAME_SCRIPT)
```

Use for reading other scripts' state (base loans, company progression, mission framework).