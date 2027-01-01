# GUI: React plugins, tools, and extension points

React recipes: `ug_require "/gui/main/react.lua"`. Extension points use resources + plugin scripts.

## Extension point pattern

1. **`.res.lua`** — `type = "react-plugin ::ExtensionName"`, `data.filePath = "<modId>::/path/script@RecipeName"`.
2. **Script** — `react.RegisterPluginRecipe(extensionPoint, "UniqueName", function() → TreeNodeId end)`.
3. **Sort** — plugins sort by **`order`** (optional `condition` filePath). `priority` in earnings plugin res is **ignored**; use `order` (`game_bar_display_earnings_plugin/game_bar_display_earnings.res.lua`).

## What a recipe may return

A recipe made with `RegisterRecipe` or `RegisterPluginRecipe` must return a **layout** (`BoxLayout`, `FloatingLayout`, `TableLayout`, ...), never a widget such as `Button` or `TextView`. Put a single widget in `builtin.BoxLayout{ children = { widget } }`.

- **Seen in game** (2026-12-30): a `MainModButtonAreaExtension` plugin that returned a `Button` failed with `Recipe child must be a layout`, and the whole game UI did not load ("Failed during startup"). The type check does not catch it, because every node is a `TreeNodeId`.
- `react.CallOriginalRecipe` gives a recipe node, not a layout (**files**: `react.lua`), so wrap it: `builtin.BoxLayout{ child = react.CallOriginalRecipe(...) }`, as the base `TownLevelPlugin` wraps its `ContentCard`. That the game rejects the bare node is inferred from the rule above.
- `nil` (draws nothing) is also accepted: base plugins do that in the map editor (**files**).
- A `RegisterWrapperRecipe` recipe returns the thing it wraps, e.g. `builtin.Window` (**files**: `react.lua`).
- Children of a layout, and the `content` of `Window`, `Button`, `ComboBoxItem` and `ScrollArea`, may be widgets or recipes; `Component` takes a layout in `layout` (**files**: how the base GUI uses them).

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

To open a window without a tool, from any GUI script: `getDefaultWindowApi()` in `::/gui/main/game_react_globals.tl` has `addSingletonWindow(recipe, { onClose = ... })` and `removeAllWindows(recipe)`. The recipe is made with `react.RegisterWrapperRecipe(name, builtin.Window, fn)`, and `onClose` must remove the window (**files**: `gui/main/game.tl`, `builtin.d.tl`; example `held_places_window.script.tl`; a window opened from a mod's button this way was **tested in game**, 2027-01-01). The `invisible` class sets `visibility = "none"` (`gui/main/default.css.lua`) and the `ModEntryPointExtension` root carries it, so a panel drawn directly there may not show (inferred from **files**).

## Camera

- `api.gui.camera.setManualCamera(api.type.Vec2f.new(x, y), distance)` moves the camera to a map position. **Tested in game** from the console (2026-12-30, distance 300) and from a button in a mod's window (2027-01-01).
- `getCenter()` and `focusPosition(Vec3f, distance)` also exist (**files** only).
- The in-game console can reach `api.gui` (**tested in game**, 2026-12-30).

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