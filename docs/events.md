# Scripting events

Cross-cutting contract for LoC engine ↔ GUI communication and integration with base systems.

## Sending events

```text
api.cmd.makeScriptingSendEventCmd(src, id, name, param) → Command
api.cmd.sendCommand(cmd [, callback])
```

**Fields** (`ScriptingSendEventCommandData`, `api/tealdef/api/cmd.d.tl`):

| Field | Role |
|-------|------|
| `fileName` / `src` | Pretended origin script; often `""` from UI |
| `id` | Element id (second routing key) |
| `name` | Event name (**subscription key**) |
| `param` | Payload (context-specific) |

### Delivery timing

- **Engine context** (`handleEvent` in game script): `sendCommand` for journal/state updates runs **immediately**.
- **GUI context:** same commands queue for the **next simulation step**. Important for build pre-funding: a draw triggered from `builder.proposalCreate` lands before a normal click on the next step, but not before synchronous apply unless cash was already sufficient.

## Subscriptions

In game script `update` or lifecycle `handleEvent`:

```text
if not state:hasEventSubscriptions() then
  state:subscribeToEvent("LineOfCredit_Draw")
  -- ...
end
```

`subscribeToEvent` matches **`name` only** (global broadcast). Every game script receives events for names it subscribed to.

Handlers typically filter twice:

1. Lifecycle: `if id == "" then … end`
2. Domain: `elseif id == "Loan" then …` (base loans)

Base loan GUI events use `id == "Loan"` **and** `name == "Obtain"|"Repay"`. A stray event named `Repay` with a different `id` would not run loan logic.

## LoC naming rule

Prefix all mod-specific names: `LineOfCredit_Draw`, `LineOfCredit_Repay`, `LineOfCredit_SetAutoDraw`, `LineOfCredit_EnsureCash`, etc. Never reuse base names `Obtain`, `Repay`, `add` without accepting collisions with base handlers' subscription lists.

Use a dedicated **`id`** for LoC UI events (e.g. `"LineOfCredit"`) and check it in `handleEvent` alongside `name`.

## Base patterns to mirror

| Source | `id` | `name` | `param` |
|--------|------|--------|---------|
| Finances loan GUI | `Loan` | `Obtain` / `Repay` | `{ availedLoan, obtainedLoan }` |
| Notifications | `Notifications` | `add`, `dismiss`, … | See [notifications.md](notifications.md) |
| Company GUI | `""` / various | `company.lockPermits`, … | Custom |
| Builder | (event name only) | `builder.proposalCreate`, … | Positional table |

## `guiHandleEvent` returns

For builder preview (and similar), GUI handler may return:

```text
{ errorMessages = { [msg] = true, ... }, skipRender = boolean }
```

Additive only: cannot clear engine-native errors (e.g. insufficient funds). See [builder-proposals.md](builder-proposals.md).

## Fire-from-GUI without commands

`api.gui.fireGuiScriptEvent(src, name, param)` pushes GUI-side script events (used for permit locking). Distinct from `makeScriptingSendEventCmd`.