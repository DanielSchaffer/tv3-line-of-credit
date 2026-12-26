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
- Whether a `.res.lua` under a mod's `content/` is discovered, and whether `ug_require` resolves `<modId>::/…` paths from a Lua script, is **LIVE**.
