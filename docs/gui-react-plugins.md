# GUI: React plugins, tools, and extension points

LoC UI: game-bar credit indicator, mod menu / radial entry, dedicated tool window. Implemented with React recipes (`ug_require "/gui/main/react.lua"`) and extension-point resources.

## Extension point pattern

1. **Resource** — `.res.lua` with `type = "react-plugin ::ExtensionName"` and `data.filePath = "<modId>::/path/script@RecipeName"`.
2. **Script** — `react.RegisterPluginRecipe(extensionPoint, "UniqueName", function() → TreeNodeId end)`.
3. **Sort order** — `react.lua` `getPlugins` sorts by **`order`**, optional `condition` filePath. The earnings plugin sets `priority = -2` in res, but **`priority` is not read**; set `order` instead (`game_bar_display_earnings_plugin/game_bar_display_earnings.res.lua` vs `gui_react_util` / react plugin loader).

### Extension points relevant to LoC

| Point | Registered in | LoC use |
|-------|---------------|---------|
| `GameBarInfoDisplayExtension` | `gui/game_bar/game_bar_widgets.tl:70` | Compact LoC credit / availability widget. Template: `gui/game_bar/game_bar_display_earnings_plugin/`. |
| `MainModButtonAreaExtension` | `gui/main/main_mod_button_area.tl` | Button to open LoC window; enables radial "Mods" submenu when any plugin exists. |
| `RadialMenuExtension` | `gui/main/radial_menu_extension.tl` | Wrapper for `builtin.RadialMenuChild`; direct radial entry. |
| `ModEntryPointExtension` | `gui/main/mod_entry_point.tl`, mounted `game.tl:84` | Invisible root mount for mod tools, windows, listeners. |

Mod extension points call `react.RegisterExtensionPoint0(getOwningModId(), "Name")` in **mod** GUI scripts; base registers the anchor. Mod plugins reference **`getCurrentModId()`** at load in `filePath` (see NOTES — capture mod id early; `getOwningModId` unavailable from arbitrary helper files).

## Tools and windows

`tool_react_util.registerToolWithWindow(toolName, windowId, windowRecipe)` (`gui/main/tool_react_util.tl`) registers a React tool plus window (same pattern as Finances / Company / Calendar editor).

Open from GUI:

```text
tool_react_util.firePushToolEvent({ ... })  -- see tool_react_util.d.tl
```

Rank-up notifications open Company window via `onClick` + push-tool pattern; LoC can open its window the same way ([notifications.md](notifications.md)).

## What cannot be extended (LoC implications)

| UI | Reason |
|----|--------|
| Company window tabs | `CompanyWindow` / content recipes are **local**; only `CompanyTool` exported (`company.tl`). No extension point. |
| Finances tabs | Same: local `FinanceAccount` / `FinancesWindow`; only `FinanceTool` exported. |
| Game bar money display alone | `MoneyDisplay` local (`game_bar.tl:209`). Changing balance display requires replacing exported `game_bar.GameBar` and `react.CallOriginalRecipe` — conflicts if multiple mods replace it. |

LoC uses its own window + optional game-bar **info** plugin, not a Finances tab.

## `ReplaceRecipe` / `CallOriginalRecipe`

- Replacements only during `react-replacement-config` phase (`bootstrap_game.tl`).
- Replacement must stay API-compatible with original recipe.
- `CallOriginalRecipe` does not chain through other mods' replacements.

## Map editor

Plugins often no-op in editor, e.g. earnings plugin checks `api.gui.game.isMapEditor()` (`game_bar_display_earnings.script.tl:8–17`).

## Engine data in GUI

`engine_react_util.useStepState` / `useStepStateTimer` poll engine values on GUI steps (balance, earnings). LoC indicator should read LoC state via game-script bridge or events, not mutate ledger from GUI recipes.