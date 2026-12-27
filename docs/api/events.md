# Scripting events

## Sending events

```text
api.cmd.makeScriptingSendEventCmd(src, id, name, param) → Command
api.cmd.sendCommand(cmd [, callback])
```

**Fields** (`ScriptingSendEventCommandData`, `api/tealdef/api/cmd.d.tl`):

| Field | Role |
|-------|------|
| `fileName` / `src` | Pretended origin; often `""` from UI |
| `id` | Element id (second routing key) |
| `name` | Event name (**subscription key**) |
| `param` | Payload |

`makeScriptingSendEventCmd` broadcasts the event to all scripts. `sendCommand` takes an optional callback `function(data, success, resultEntities)` that runs after the command executes.

### Delivery timing

- **Engine context** (`handleEvent`): journal and state commands from `sendCommand` run **immediately**.
- **GUI context:** same commands run on the **next simulation step**.

## Subscriptions

```text
if not state:hasEventSubscriptions() then
  state:subscribeToEvent("MyMod_SomeAction")
end
```

`subscribeToEvent` matches **`name` only** (global broadcast). Handlers usually filter:

1. Lifecycle: `if id == "" then …`
2. Domain: `elseif id == "Loan" then …`

Base loans require `id == "Loan"` **and** `name == "Obtain"|"Repay"`.

## Mod naming

Event **names are global** across all game scripts. Reusing base names (`Obtain`, `Repay`, `add`, …) can cause duplicate delivery or confusing subscriptions. Use a mod-specific prefix on `name` and a dedicated `id` checked in `handleEvent`.

## Base examples

| Source | `id` | `name` | `param` |
|--------|------|--------|---------|
| Loan GUI | `Loan` | `Obtain` / `Repay` | `{ availedLoan, obtainedLoan }` |
| Notifications | `Notifications` | `add`, `dismiss`, … | See [notifications.md](notifications.md) |
| Builder | — | `builder.proposalCreate`, … | Positional table |

## `guiHandleEvent` returns

May return `{ errorMessages = { [msg] = true }, skipRender = bool }` for builder preview (see [builder-proposals.md](builder-proposals.md)). Additive only — cannot clear engine-native errors.

## GUI without commands

`api.gui.fireGuiScriptEvent(src, name, param)` — distinct from `makeScriptingSendEventCmd`.