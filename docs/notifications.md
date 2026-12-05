# Notifications

LoC uses notifications for auto-draw alerts and optional click-to-open-window.

## Type registration (mod content)

Pair of files with the **same base name** under mod `content/`:

1. **`.res.lua`** — `type = "notification"`, `data = { guiType, label, initiallyIgnoredType }`.
2. **`.script` or `.script.lua`** — returns `{ useDataState = function(params) → NotificationGuiData end }` (and optional sim `updateData`).

`notification_util` maps `.script` paths to `.res` resources.

Example res shape (paraphrased from NOTES):

```lua
function data()
  return {
    type = "notification",
    data = {
      guiType = "Info",
      label = _("Line of Credit"),
      initiallyIgnoredType = false,
    },
  }
end
```

**LIVE:** whether a `.script.lua` notification type loads (base types are `.tl`; `urbangames_vehicles_no_end_year` proves `.script.lua` mods load for `runFn`).

## `NotificationGuiData` (`notifications.d.tl`)

| Field | Use |
|-------|-----|
| `title`, `description`, `icon` | Primary UI |
| `onClick(stack, dryRun)` | Open LoC window (rank-up opens Company) |
| `soundOnMount`, `progress`, `status`, `hudIcon`, … | Optional |

Icons: path without `@2x` suffix (file may be `name@2x.tga`). Finance-related base icons:

- `::/game_mechanics/finance/icons/symbol_hand_dollar.tga`
- `::/gui/context_helper/icons/menu_loans.tga`
- `::/gui/construction/menu/symbol_coin_stack.tga`
- `::/gui/entity_window/icons/symbol_dollar_arrow.tga`

## Sending: `Notifications` / `add`

```text
api.cmd.sendCommand(
  api.cmd.makeScriptingSendEventCmd("", "Notifications", "add", notification))
```

`notification` matches `Notification` record:

| Field | Notes |
|-------|-------|
| `type` | Resource name string, e.g. `<modId>::/content/loc_auto_draw_notification.script` |
| `params` | Plain table passed to `useDataState` |
| `autoDismissDuration` | Game-time ms; default constant `notification_util.defaultAutoDismissDurationMs` |
| `notificationId`, `simParams` | Usually filled by system |

Handler (`notifications.script.tl:720–728`): requires `id == "Notifications"`, `name == "add"`. **Dropped when `notificationsState.paused`** (missions start paused until mission script resumes).

Other subscribed names: `dismiss`, `enlist`, `updatePersistent`, `removePersistent`, `updateIgnoredTypes`, `pause`, `initialSound`.

## Mission pause

`initMission` sets `notificationsState.paused = true` (`notifications.script.tl:700–704`). LoC alerts won't show until unpaused; mission LoC is disabled anyway by design.

## Ignored types

Players can ignore notification types in the log UI (`updateIgnoredTypes`). Use a distinct `label` / type string so LoC isn't bundled into ignored groups unintentionally.