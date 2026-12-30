# Time, ticks, and scheduling

## `GAME_TIME` component

```text
api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME)
```

`Engine.Component.GameTime` (`api/tealdef/api/engine.d.tl`):

| Field | Semantics |
|-------|-----------|
| `gameTime` | Simulation time (ms) |
| `gameTime0` | Previous step's `gameTime` |
| `dates` | Calendar mapping |
| `timeOfDaySec` | Time-of-day |
| `tickCount` | Every frame (even paused) |
| `updateCount` | Simulation updates (paused when sim frozen) |

Display: `api.engine.util.getCalendarDate(timestamp)` + `api.util.formatDate` (`scripts/util.tl`).

## Default durations

`api/tealdef/api/util.d.tl`: `getDefaultDayDuration()`, `getDefaultMonthDuration()`, `getDefaultYearDuration()` — all in ms.

Common derived indices:

```text
monthIndex = floor(gameTime / getDefaultMonthDuration())
dayIndex   = floor(gameTime / getDefaultDayDuration())
```

## `update(dt)`

- `dt == 0` → paused; base loan script returns early (`loan.script.tl:43–45`).
- **game** (2026-12-27): `update` is still called while the game is paused, with `dt == 0`, several times per 20 s; a script that reads game values then reads frozen ones (see [transport-signals.md](transport-signals.md)).
- **LIVE:** exact `dt` units per step; prefer `gameTime` for scheduling, not accumulating `dt`.

Calendar speed (`makeGameSetCalendarSpeedCmd`) can differ from simulation speed; base loan billing keys off `gameTime`.

## Base loan billing (reference)

Per-loan `timeStep = duration / numberOfMonths`; payment when `lastPayDay + timeStep <= gameTime`; anchor at obtain time. Skips work when paused or `getPlayersBalance == nil`.

## Notifications

Auto-dismiss compares `gameTime` to `timestamp + autoDismissDuration` (`notifications.script.tl:90–92`). `autoDismissDuration` uses game-time ms (`notification_util.defaultAutoDismissDurationMs`).

## Real time (timing script code)

- `api.type.Clock.new()` starts a clock; `clock:getTime()` is the microseconds since then (**files**, `api/type.d.tl`). A performance monitor mod uses it as the wall clock on the simulation thread (**files**, and its in-game screen names it, **game**).
- `os.clock` is not real time on macOS: it counts the CPU time of several threads, read as 3.9 times real time by that monitor in one save (**game**). It is wall time on Windows (**files**, the monitor's source says so; not tested here).
