# Towns: capacity targets and the town label

Evidence tags: **files** = read from shipped sources and stubs, not yet run; **game** = tested in a running game. Nothing below is tagged **game** yet.

## Town building capacity (GUI-callable)

| Call | Returns | Evidence |
|------|---------|----------|
| `api.engine.util.town.computeWeightedTargetTownBuildingCapacityPerType(town)` | target capacity, weighted | files (`api/engine/util.d.tl:616`) |
| `api.engine.util.town.computeUnweightedTargetTownBuildingCapacityPerType(town)` | target capacity, unweighted | files (`:620`) |
| `api.engine.util.town.computeActualTownBuildingCapacityPerType(town)` | built capacity | files (`:624`) |
| `api.engine.util.town.getTownCapacityUsage(town)` | capacity usage per land use | files (`:643`) |

- Shape of the three `compute*` results: `{landUse -> {level -> integer}}`, with land use 1..3 = residential, commercial, industrial and level 1..4. **files** (the entity debug panel indexes `[landUseType 1..3][level 1..4]`, `gui/debug_panel/make_entity_debug_panel.tl:522-545`; the stubs declare four entries per row).
- The GUI Lua state can call them. **files** (the debug panel does, in a GUI recipe).
- Which target matches built capacity in a settled town is unknown. **LIVE**
- Cost per call across many towns is unknown. **LIVE**

## Town label (`TownHudIcon`)

- `TownHudIcon` is a recipe taking `(params : HudIconParam, showGrowth, showCargo)` (`gui/main/town_hud_react_util.tl`). It returns a `BoxLayout` holding one `HudIconChildConfig`. Name, population and growth bar share one box; cargo icons sit on the name's row. **files**
- Callers: `HudIconMasterBase` (`gui/main/hud_icon_toolbox.tl`) and the station/terminal icon, both as `town_hud_react_util.TownHudIcon(param, true, true)`. They place it, together with other hud children, inside a `BoxLayout`, so a nested `HudIconChildConfig` is an existing pattern. **files**
- It refreshes its own state every 0.5 s via `engine_react_util.useStepStateTimer`. **files**

## Replacing a recipe

- A mod ships a resource `type = "react-replacement-config"`, `data = { filePath = "<modId>::/<script>", doReplaceFn = "<fn>", order = <n> }`. `bootstrap_game.tl` loads every such resource, sorts by `order`, and calls `doReplaceFn(replacementApi)`. **files**
- `replacementApi.ReplaceRecipe(original, replacement)` swaps the recipe globally; it is ignored with a warning once recipe execution has started. **files** (`react.lua` `GloballyReplaceRecipeBeforeInitInternal`)
- `react.CallOriginalRecipe(recipe, ...)` runs the original recipe function with the given arguments. It is variadic at runtime, so it works for three-argument recipes even though the stubs only declare overloads up to two arguments. It refuses builtins (such as `BoxLayout`), not ordinary recipes. **files** (`react.lua`, `base/tealdef/scripts/react.d.tl:283-288`)
- It calls the original function directly, so it skips every replacement, including other mods'. Two mods replacing the same recipe: the last in `order` wins and the other's changes vanish. **files**
- The replacement recipe must be registered with `react.RegisterRecipe(uniqueName, fn)` at script load. **files** (same pattern as the earnings plugin)

## Loading modules from a mod

- A `react-replacement-config` resource under the mod's `content/` is discovered, and its `doReplaceFn` is called at startup. **game** (2026-12-26 log: the mod's `town_label.script@doReplace` ran)
- `ug_require "<modId>::/path/file.lua"` loads a mod file from a Lua script, and `ug_require "::/gui/main/…"` loads base files. **game** (same run: the script loaded the mod's `config.lua` and `demand.lua` and the base GUI modules)
- `require` and `ug_require` are the same function. It resolves a path only when it ends in `.lua` or `.tl`, relative to the requiring file or as `<modId>::/…`. **files** (`base/init.lua`; `package.searchers` is replaced by this one searcher)
- A dotted name such as `require "town_rci.config"` is not resolved and fails at load with `module '…' not found`. **game** (that crash)
- Shared state between files: use full `.lua` paths; a module should not rely on `package.path`. **files**
- A `*.script.lua` or `*.res.lua` file is a data file: it must define `function data() return {...} end`. The engine calls `data()` and uses the returned table as the module, so `doReplaceFn` is a field of that table. A top-level `return M` fails at startup with `function data() not defined`. **game** (that crash); the base `.script.lua` files all follow this shape (**files**). Top-level `ug_require` calls above `data()` are fine. **files**
- `.script.tl` files differ: they return the module table. **files** (`game_bar_display_earnings.script.tl`)
