# Time, ticks, and scheduling

LoC month turns use **simulation game time**, aligned with base loan billing (not the real-world calendar or calendar-speed UI alone).

## `GAME_TIME` component

On world entity: `api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME)` → `Engine.Component.GameTime` (`api/tealdef/api/engine.d.tl`).

| Field | Semantics |
|-------|-----------|
| `gameTime` | Current simulation time (ms) |
| `gameTime0` | Previous step's `gameTime` |
| `dates` | Calendar date mapping |
| `timeOfDaySec` | Time-of-day |
| `tickCount` | Increments every frame (even when paused) |
| `updateCount` | Simulation updates (frozen when paused) |

Display: `api.engine.util.getCalendarDate(timestamp)` + `api.util.formatDate` (`scripts/util.tl`).

## Default durations

`api/tealdef/api/util.d.tl`:

- `getDefaultDayDuration()` → ms per game day
- `getDefaultMonthDuration()` → ms per game month
- `getDefaultYearDuration()` → ms per game year

**LoC indices:**

```text
monthIndex = floor(gameTime / getDefaultMonthDuration())
dayIndex   = floor(gameTime / getDefaultDayDuration())
```

Process months while `state.lastMonthProcessed < monthIndex`, one month per step (idempotent catch-up). Run daily hooks when `dayIndex ~= state.lastDayProcessed`.

## `update(dt)`

- `dt == 0` → simulation paused; base loan script returns early (`loan.script.tl:43–45`). LoC should skip month/day processing too.
- **LIVE:** exact `dt` units per step in normal play (ms vs seconds); scheduling logic should depend on `gameTime` deltas, not `dt` accumulation.

Calendar speed (`makeGameSetCalendarSpeedCmd`, `GameSpeed.millisPerDay`) can differ from simulation speed; base loans and LoC month indices both key off `gameTime`, so changing calendar speed does not by itself retime loan/LoC logic.

## Contrast: base loans vs LoC month batches

| Aspect | Base loans (`loan.script.tl`) | LoC (design) |
|--------|------------------------------|--------------|
| Period | Per-loan `timeStep` from obtain anchor | Global month boundary |
| Trigger | `lastPayDay + timeStep <= gameTime` | `lastMonthProcessed < floor(gameTime/month)` |
| Pause / infinite money | Skip `update` work | Same guards |

## Notifications timing

Auto-dismiss uses `gameTime` + `autoDismissDuration` (`notifications.script.tl:89–91`). `autoDismissDuration` is in **game time ms**, same units as `Notification.autoDismissDuration` field semantics in sim update (see base `notification_util.defaultAutoDismissDurationMs`).

## Testing

Use debug mod params (`debugPanel`, forced month turn) per repo README once the in-game script exists. Compare `gameTime` before/after force-month in console if available.