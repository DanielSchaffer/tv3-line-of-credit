# Notifications

Evidence: read from the installed game's files (`notifications.script.tl`, `notification_util.tl`, `notifications.d.tl`) and the tf3-docs reference. Not tested in game unless marked.

## Mod notification type

Same base name, two files under mod `content/`:

1. **`.res.lua`** — `type = "notification"`, `data = { guiType, label, initiallyIgnoredType, simUpdateScript? }`. `guiType` is `Info`, `Caution`, `Problem`, `Opportunity` or `Achievement`; it picks the colour and the filter group in the notification log.
2. **`.script` / `.script.lua`** — `{ useDataState = function(params, simParams) → NotificationGuiData end }`. It runs in the GUI.
3. Optional **sim update script** — `simUpdateScript = resolve("<name>.sim.script@updateData")` in the `.res.lua`. `updateData(params, oldSimParams) → simParams` runs on the simulation side when the notification is added and then about every 30th tick. Use it to copy data the GUI cannot read later, such as the name of an entity that may be removed. Base types such as `overcrowding` use it.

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

**LIVE:** whether `.script.lua` notification types load (base uses `.tl`, and a `.script.tl` loads in a mod: [teal.md](teal.md)).

## `NotificationGuiData` (`notifications.d.tl`)

`title`, `description`, `icon`, optional `onClick(stack, dryRun)`, `soundOnMount`, `progress`, `status`, `hudIcon`, …

Icons: paths omit `@2x` (file may be `name@2x.tga`). Finance-related base icons include `::/game_mechanics/finance/icons/symbol_hand_dollar.tga`, `::/gui/context_helper/icons/menu_loans.tga`.

## Send `add`

```text
api.cmd.sendCommand(
  api.cmd.makeScriptingSendEventCmd("", "Notifications", "add", notification))
```

`Notification`: `type` (resource name string), `params`, `autoDismissDuration` (game-time ms), …

Handler (`notifications.script.tl:727–735`): `id == "Notifications"`, `name == "add"`. Dropped when `notificationsState.paused`.

A notification expires (is hidden from pop-ups) when `autoDismissDuration` has passed, or when `params.entities` is a non-empty list of `EntityUtil.EntityAndRevision` and every one of those entities has changed or is gone.

Other names: `dismiss`, `enlist`, `updatePersistent`, `removePersistent`, `updateIgnoredTypes`, `pause`, `initialSound`.

## Mission pause

`initMission` sets `notificationsState.paused = true` until the mission script unpauses it (`notifications.script.tl:707–711`). While paused, the script's `update` does nothing, so stored notifications are not refreshed either.

## Ignored types

Players filter types via log UI (`updateIgnoredTypes`, param `{ ignoredTypes = {[type] = true}, ignoredGuiTypes = {…}, ignoreFully = boolean }`). Types with `initiallyIgnoredType = true` start ignored.

An ignored type is still **stored**, but marked dismissed and untracked, so it shows in the log and not as a pop-up (`notification_util.tl:144–145`). Only when `ignoreFully` is true is an `add` for an ignored type dropped (`notification_util.tl:137`). The history keeps 100 entries; persistent notifications stay.