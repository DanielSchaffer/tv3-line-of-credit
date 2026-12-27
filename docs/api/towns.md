# Towns: capacity targets and the town label

Evidence tags: **files** = read from shipped sources and stubs, not yet run; **game** = tested in a running game.

## Town building capacity (GUI-callable)

| Call | Returns | Evidence |
|------|---------|----------|
| `api.engine.util.town.computeWeightedTargetTownBuildingCapacityPerType(town)` | target capacity, weighted | files (`api/engine/util.d.tl:616`) |
| `api.engine.util.town.computeUnweightedTargetTownBuildingCapacityPerType(town)` | target capacity, unweighted | files (`:620`) |
| `api.engine.util.town.computeActualTownBuildingCapacityPerType(town)` | built capacity | files (`:624`) |
| `api.engine.util.town.getTownCapacityUsage(town)` | capacity usage per land use | files (`:643`) |

- Shape of the three `compute*` results: `{landUse -> {level -> integer}}`, with land use 1..3 = residential, commercial, industrial and level 1..4. **files** (the entity debug panel indexes `[landUseType 1..3][level 1..4]`, `gui/debug_panel/make_entity_debug_panel.tl:522-545`; the stubs declare four entries per row).
- The GUI Lua state can call the three `compute*` functions from a recipe. **game** (2026-12-26: a town label showed values from them; the debug panel also does, **files**)
- Weighted and unweighted demand (target minus built) were identical in every town checked: Bootle (2423 people) 0/2/6, Olney (180) 1/2/0 and Shrewsbury (927) 3/7/3 for R/C/I. Whether they ever differ, for example with custom distribution weights, is **LIVE**. **game** (2026-12-26)
- The gap was small relative to population (0 to 7 against 180 to 2423 people), including in a town the game marks Stagnant. Values are capacity (people or jobs), not building counts. **game**
- Cost per call across many towns is unknown. **LIVE**

## Town label (`TownHudIcon`)

- `TownHudIcon` is a recipe taking `(params : HudIconParam, showGrowth, showCargo)` (`gui/main/town_hud_react_util.tl`). It returns a `BoxLayout` holding one `HudIconChildConfig`. Name, population and growth bar share one box; cargo icons sit on the name's row. **files**
- Callers: `HudIconMasterBase` (`gui/main/hud_icon_toolbox.tl:41`) and the station/terminal icon (`:350`), the entity-window HUDs (`gui/entity_window/entity_window_hud.tl`) and the construction HUD icon master (`gui/construction/constructionHudIconMaster.tl:188`), all as `town_hud_react_util.TownHudIcon(param, true, true)`. The cargo-flow layer calls it as `(param, true, false)`, without the cargo icons (`gui/layers/layer_cargo_flow.tl:137`). The first two place it, together with other hud children, inside a `BoxLayout`, so a nested `HudIconChildConfig` is an existing pattern. **files**
- Wrapping it in a vertical `BoxLayout` with a second `HudIconChildConfig` row below renders: name, population and cargo icons stay as before and the row appears under them. **game**
- It refreshes its own state every 0.5 s via `engine_react_util.useStepStateTimer`. **files**

## Replacing a recipe

- A mod ships a resource `type = "react-replacement-config"`, `data = { filePath = "<modId>::/<script>", doReplaceFn = "<fn>", order = <n> }`. `bootstrap_game.tl` loads every such resource, sorts by `order`, and calls `doReplaceFn(replacementApi)`. **files**
- `replacementApi.ReplaceRecipe(original, replacement)` swaps the recipe globally; it is ignored with a warning once recipe execution has started. **files** (`react.lua` `GloballyReplaceRecipeBeforeInitInternal`)
- `react.CallOriginalRecipe(recipe, ...)` runs the original recipe function with the given arguments. It is variadic at runtime, so it works for three-argument recipes even though the stubs only declare overloads up to two arguments. **game** for `TownHudIcon` with three arguments; the rest **files**. It refuses builtins (such as `BoxLayout`), not ordinary recipes. **files** (`react.lua`, `base/tealdef/scripts/react.d.tl:283-288`)
- It calls the original function directly, so it skips every replacement, including other mods'. Two mods replacing the same recipe: the last in `order` wins and the other's changes vanish. **files**
- The replacement recipe must be registered with `react.RegisterRecipe(uniqueName, fn)` at script load. **files** (same pattern as the earnings plugin)

## Loading modules from a mod

- A `react-replacement-config` resource under the mod's `content/` is discovered, and its `doReplaceFn` is called at startup. **game** (2026-12-26 log: the mod's `town_label.script@doReplace` ran)
- `ug_require "<modId>::/path/file.tl"` loads a mod file, and `ug_require "::/gui/main/…"` loads base files. **game** (2026-12-27: `town_label.script.tl` loaded the mod's `config.tl` and `demand.tl` and the base GUI modules; earlier runs loaded `.lua` files the same way)
- `require` and `ug_require` are the same function. It resolves a path only when it ends in `.lua` or `.tl`, relative to the requiring file or as `<modId>::/…`. **files** (`base/init.lua`; `package.searchers` is replaced by this one searcher)
- A dotted name such as `require "town_rci.config"` is not resolved and fails at load with `module '…' not found`. **game** (that crash)
- Shared state between files: use full `.lua` or `.tl` paths; a module should not rely on `package.path`. **files**
- A `*.script.lua` or `*.res.lua` file is a data file: it must define `function data() return {...} end`. The engine calls `data()` and uses the returned table as the module, so `doReplaceFn` is a field of that table. A top-level `return M` fails at startup with `function data() not defined`. **game** (that crash); the base `.script.lua` files all follow this shape (**files**). Top-level `ug_require` calls above `data()` are fine. **files**
- `.script.tl` files differ: they return the module table. **game** (`town_label.script.tl` returns `{ doReplace = … }`); **files** (`game_bar_display_earnings.script.tl`). See [teal.md](teal.md).

## Styling a mod's recipe

- A `*.css.lua` file is a data file like `*.res.lua`: `function data()` builds a rule list with `ssu = require "::/gui/main/stylesheetutil.lua"` and `ssu.makeAdder(result)`. Rules select a recipe as `R::<RecipeName>`, a class as `!<class>` and a child as `<Element>`. **files** (`hud_icon_master.css.lua`, `game_bar_display_earnings.css.lua`)
- Whether a mod's `.css.lua` is loaded without a registering resource (the base earnings plugin keeps one beside its `.res.lua`) is **LIVE**.
- Properties used by base rules: `color` (text), `backgroundColor1`, `backgroundImage1 = {fileName, horizontal, vertical}` (9-slice, tinted by `backgroundColor1`), `padding`, `innerSpacing`, `gravity`, `fontWeight` (`"Regular"`, `"Medium"`, `"Bold"`, `"MonoRegular"`), `visibility = "none"`. Colours are `{r, g, b, a}` floats in 0..1. **files**
- Spacing properties: `padding` (inside the element; the town label itself uses negative values), `margin` (used by base table rules), `outerSpacing`, `innerSpacing` (gap between a layout's children, `{x, y}`) and `size = {w, h}` (`-1` = fill). Base rules such as `{8, 12, 8, 12}` suggest the order top, right, bottom, left. **files**
- `textAlignment = {x, y}` (0..1) centres text inside a fixed `size`. **files**
- Base style rules are keyed on the recipe name (`R::TownHudIcon …`). The original runs inside the replacement recipe, so its content rules do not match unless repeated under the replacement's name. The label padding set in `town_label.css.lua` renders as intended in game. **game** (2026-12-27)
- A 9-slice surface (`default_surface.tga`) rounds all four corners; there is no bottom-only variant among the base images found. **files**
- A negative `innerSpacing` on a wrapper overlaps two children as intended in the layout `town_label` uses (tab pulled under the label). **game** (2026-12-27) Other uses of it are untested.
- `HudIconManager::Button!hud-lod-far` marks the zoomed-out level, where base rules hide the town population. **files**

## Town scripts and metadata (read only)

All **files** (the `town.gs` script `towns.script.tl`, `town_growth_metadata.tl`, and the tf3-docs reference for `towns.d.tl`); not tested in game.

- The town script state is `TownsState { townStates, townEntity2index, version }`. Each `TownState` has `authorityScore` (0 to 1, the lowest of six ratings), `deliveryRating` (a `RatingLevel`), `constructionBoni`, `eventFactors` (reputation penalties per reason) and `cachedRatings`.
- `RatingLevel` has six steps in 1/6 intervals: `VeryPoor`, `Poor`, `Mediocre`, `Good`, `VeryGood`, `Excellent`. The in-game growth names are Stagnant to Growing Lightning Fast.
- A construction can give its closest town a bonus through `metadata.town_growth = { xpIncrease, trafficRatingIncrease, reputationRecoveryBoost }`. The town script sums them over the constructions that carry the metadata and refreshes the sums every 20 updates (`towns.script.tl`, `UpdateIntervalCheckConstructionBoni`).
- The base `TownUtil.getTownCapacityUsages` wraps the `getTownCapacityUsage` call (table above) per land use as `residential`, `commercial`, `industrial`.

## Town development and growth commands

All **files** (`api/cmd.d.tl`, `api/engine.d.tl`, `game_mechanics/towns/town_growth.script.tl`); not tested in game. The experiment that tests them is in [`../town-rci/growth-test.md`](../town-rci/growth-test.md).

- `api.cmd.makeTownSetDevelopmentActiveCmd(townEntity, active)` sets `TOWN.developmentActive`.
- `api.cmd.makeTownDevelopAtCmd(position : Vec2f, developStreets, upgradeBuildings)` triggers development at a world position. Its radius, and whether it does anything while `developmentActive` is false, are unknown (**LIVE**).
- `api.cmd.makeTownUpdateSizeCmd(townEntity, sizeFactors, updateAllBuildings)` sets `TOWN.sizeFactors`. The target capacity is `initialLandUseCapacities * sizeFactors`. Whether the command also runs the town developer (and so can add streets) is unknown (**LIVE**). The base script's own comment says it calls the town developer even when the sizes are unchanged.
- What the base growth script (`town_growth.script.tl`) does for a town whose `developmentActive` is false: `addExperience` returns at once, so no XP accumulates; the town is left out of the periodic list, so `makeTownUpdateSizeCmd` is never sent and the target capacity stays where it was. With development on, each town is processed about every 120 updates: sizes rise when `floor(initial total * XP factor)` exceeds the current total (split over R, C and I by usage), and otherwise the same sizes are sent again.
- Listing street edges: `api.engine.getEntitiesWithComponent(BASE_EDGE_STREET)` from a game script's `update` fails with `Cannot loop over this component type`, so `BASE_EDGE` and `BASE_EDGE_STREET` entities cannot be polled this way. **game** (2026-12-27, town-growth-test). Use `api.engine.util.octree.findEntitiesInCircle(Vec2f, radius, ComponentType.BASE_EDGE)`, which the base tutorial script calls (`mission/tutorial/tutorial_story_util.tl`; **files**, not yet run from a mod). Keep the entities that have a `BASE_EDGE_STREET` component to drop track edges.
- No component maps a town to its street segments: the script API has no `PARCEL` component type (a parcel's `streetSegment` field is not reachable) and `BaseEdge` carries no town. A town's streets can be found as the edges near its buildings (`townBuildingSystem.getTown2BuildingMap()[town]`, building position from `entity_util.getPosition`), or near the town centre (the town's `BOUNDING_VOLUME`, as `town_util.getTownsToPositions` does). **files**
- `api.engine.system.townBuildingSystem.getTown2BuildingMap()[town]` lists a town's building entities.
