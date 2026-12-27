# GUI: React plugins, tools, and extension points

React recipes: `ug_require "/gui/main/react.lua"`. Extension points use resources + plugin scripts.

## Extension point pattern

1. **`.res.lua`** — `type = "react-plugin ::ExtensionName"`, `data.filePath = "<modId>::/path/script@RecipeName"`.
2. **Script** — `react.RegisterPluginRecipe(extensionPoint, "UniqueName", function() → TreeNodeId end)`.
3. **Sort** — plugins sort by **`order`** (optional `condition` filePath). `priority` in earnings plugin res is **ignored**; use `order` (`game_bar_display_earnings_plugin/game_bar_display_earnings.res.lua`).

## Extension points (base-registered)

| Point | Where registered |
|-------|------------------|
| `GameBarInfoDisplayExtension` | `gui/game_bar/game_bar_widgets.tl:70` — template: `game_bar_display_earnings_plugin/` |
| `MainModButtonAreaExtension` | `gui/main/main_mod_button_area.tl` — adds radial "Mods" entry when any plugin exists |
| `RadialMenuExtension` | `gui/main/radial_menu_extension.tl` — wrapper for `builtin.RadialMenuChild` |
| `ModEntryPointExtension` | `gui/main/mod_entry_point.tl`, used in `game.tl:84` — root mount for mod UI. Each plugin recipe is added to the game UI root as a `FloatingLayoutChild` with `h = 0, v = 0` |

Mods call `react.RegisterExtensionPoint0(getOwningModId(), "Name")` in their GUI scripts. Plugin `filePath` uses **`getCurrentModId()`** at load; `getOwningModId` may be unavailable in arbitrary helper files.

## Tools and windows

`tool_react_util.registerToolWithWindow(toolName, windowId, windowRecipe)` (`gui/main/tool_react_util.tl`). Open via `tool_react_util.firePushToolEvent({ ... })`.

## Non-extensible built-in windows

| UI | Limitation |
|----|------------|
| Company window | `CompanyWindow` recipes local; only `CompanyTool` exported — no extension point |
| Finances window | Same for `FinanceAccount` / `FinancesWindow` |
| Game bar money | `MoneyDisplay` local (`game_bar.tl:209`); changing it requires replacing exported `game_bar.GameBar` + `CallOriginalRecipe` (mod conflict risk) |

## `ReplaceRecipe` / `CallOriginalRecipe`

Replacements only during `react-replacement-config` (`bootstrap_game.tl`). Must stay compatible. `CallOriginalRecipe` does not chain other mods' replacements. Resource format and runtime behaviour: [towns.md](towns.md#replacing-a-recipe).

## Map editor

Plugins may no-op: `api.gui.game.isMapEditor()` (`game_bar_display_earnings.script.tl:8–17`).

## Polling engine from GUI

`engine_react_util.useStepState` / `useStepStateTimer` refresh values each GUI step. Mutating simulation state belongs in game script + commands, not in recipes.