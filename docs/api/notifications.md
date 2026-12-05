# Notifications

## Mod notification type

Same base name, two files under mod `content/`:

1. **`.res.lua`** — `type = "notification"`, `data = { guiType, label, initiallyIgnoredType }`.
2. **`.script` / `.script.lua`** — `{ useDataState = function(params) → NotificationGuiData end }`.

`notification_util` maps `.script` → `.res`.

Example res:

```lua
function data()
  return {
    type = "notification",
    data = {
      guiType = "Info",
      label = _("My mod alert"),
      initiallyIgnoredType = false,
    },
  }
end
```

**LIVE:** whether `.script.lua` notification types load (base uses `.tl`; mods load `.script.lua` for other hooks).

## `NotificationGuiData` (`notifications.d.tl`)

`title`, `description`, `icon`, optional `onClick(stack, dryRun)`, `soundOnMount`, `progress`, `status`, `hudIcon`, …

Icons: paths omit `@2x` (file may be `name@2x.tga`). Finance-related base icons include `::/game_mechanics/finance/icons/symbol_hand_dollar.tga`, `::/gui/context_helper/icons/menu_loans.tga`.

## Send `add`

```text
api.cmd.sendCommand(
  api.cmd.makeScriptingSendEventCmd("", "Notifications", "add", notification))
```

`Notification`: `type` (resource name string), `params`, `autoDismissDuration` (game-time ms), …

Handler (`notifications.script.tl:720–728`): `id == "Notifications"`, `name == "add"`. Dropped when `notificationsState.paused`.

Other names: `dismiss`, `enlist`, `updatePersistent`, `removePersistent`, `updateIgnoredTypes`, `pause`, `initialSound`.

## Mission pause

`initMission` sets `notificationsState.paused = true` until mission script unpauses (`notifications.script.tl:700–704`).

## Ignored types

Players filter types via log UI (`updateIgnoredTypes`).