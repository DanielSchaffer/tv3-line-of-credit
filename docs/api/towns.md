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
- Building type numbering: a town building's capacity type (`personCapacity.type`) and its construction's `landUseType` are 0/1/2 = homes/shops/industry (R/C/I), not 1/2/3. The per-type capacity and target arrays are 1/2/3, so index them with `type + 1` (game code does: `town_util.tl:1097`). **game** (in-game log, 56 of 56 requests). The game's own comment at `engine.d.tl:839` says 1/2/3; that comment is wrong.
- The GUI Lua state can call the three `compute*` functions from a recipe. **game** (2026-12-26: a town label showed values from them; the debug panel also does, **files**)
- Weighted and unweighted demand (target minus built) were identical in every town checked: Bootle (2423 people) 0/2/6, Olney (180) 1/2/0 and Shrewsbury (927) 3/7/3 for R/C/I. Whether they ever differ, for example with custom distribution weights, is **LIVE**. **game** (2026-12-26)
- The gap was small relative to population (0 to 7 against 180 to 2423 people), including in a town the game marks Stagnant. Values are capacity (people or jobs), not building counts. **game**
- Cost per call across many towns is unknown. **LIVE**

## Town label (`TownHudIcon`)

- Label height varies: only when `town.developmentActive` the recipe wraps the title row and a 2 px `ProgressBar` (or, with `showGrowth=false`, an equal-height `fake-space-progressbar` spacer) in a vertical box with `innerSpacing {0,1}`. With development off the title row is the whole label, 3 px shorter, and the text sits at the label's bottom edge (`padding {-2,2,-3,4}`). `showCargo=false` only drops the cargo icons from the title row; the cargo icons only appear for received cargo types, and the label has no stagnant variant in this file. **files** (`town_hud_react_util.tl`, `hud_icon_master.css.lua`); the clip with development off **game** (screenshots, 2026-12-27).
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
- A 9-slice surface (`default_surface.tga`) rounds all four corners. No base image has a flat top with both bottom corners rounded (checked the `tabwidget` indicator and content surfaces, `card_surface` and others: they round one corner or all), and no style property sets corner radii separately, so a flush tab cannot have square top corners. **files**
- A negative `innerSpacing` on a wrapper overlaps two children, and the later child is drawn on top, over the earlier one's text. **game** (2026-12-27). The label's text ends at its bottom edge: padding `{-2,2,-3,4}` lets the content extend 3 px past the background at the bottom, so with development off the lowest ink (descenders, parentheses) sits at the background's bottom edge, and with the growth bar the label is 3 px taller below the text. An overlap of 3 px covered the tail of the `y` in a development-off label (screenshot, 2026-12-27), so the largest overlap that covers no text is 0 px with development off and 3 px with the growth bar (**files** for the heights, **game** for the measurement; the 0 / 3 px values were seen in game on 2026-12-27, build d49cd80: the tab no longer cuts off the town name). Pick the overlap from the label variant (`developmentActive`), never one fixed value. The 3 px for the growth bar is the 1 px spacing plus the 2 px bar, which hang below the background's bottom edge, so the tab also draws over the bar (**files**, derived).
- `HudIconManager::Button!hud-lod-far` marks the zoomed-out level, where base rules hide the town population. **files**

## Town scripts and metadata (read only)

All **files** (the `town.gs` script `towns.script.tl`, `town_growth_metadata.tl`, and the tf3-docs reference for `towns.d.tl`); not tested in game.

- The town script state is `TownsState { townStates, townEntity2index, version }`. Each `TownState` has `authorityScore` (0 to 1, the lowest of six ratings), `deliveryRating` (a `RatingLevel`), `constructionBoni`, `eventFactors` (reputation penalties per reason) and `cachedRatings`.
- `RatingLevel` has six steps in 1/6 intervals: `VeryPoor`, `Poor`, `Mediocre`, `Good`, `VeryGood`, `Excellent`. The in-game growth names are Stagnant to Growing Lightning Fast.
- A construction can give its closest town a bonus through `metadata.town_growth = { xpIncrease, trafficRatingIncrease, reputationRecoveryBoost }`. The town script sums them over the constructions that carry the metadata and refreshes the sums every 20 updates (`towns.script.tl`, `UpdateIntervalCheckConstructionBoni`).
- The base `TownUtil.getTownCapacityUsages` wraps the `getTownCapacityUsage` call (table above) per land use as `residential`, `commercial`, `industrial`.

## Player settings for impact on towns

Evidence tags as above. All **files** (`base/mod.json`, `base/difficulty_util.tl`, `game_mechanics/towns/town_util.tl`, and the declarations in `base/tealdef/game_mechanics/towns/town_util.d.tl`) except where a bullet says **game**.

- Noise, Pollution, Traffic, Happiness and Delivery Sensitivity each have seven steps, Off, Very Low, Low, Normal, High, Very High, Extreme, which act as multipliers. Off is 0, which the game treats as no penalty. Traffic: 0, 0.5, 0.75, 1, 1.5, 2, 3. Noise: 0, 1/4, 1/2, 1, 1.4, 1.8, 3.5. Pollution: 0, 1/4, 1/2, 1, 1.7, 3, 5.
- A town can override the map-wide choice. `town_util.getRatingSensitivity(townState, ratingName)` gives the value in effect for that town (`townState` from `town_util.externalGetTownState(town)`; `ratingName` a `TownRatingKey`: `"urban_care"`, `"traffic_congestion"`, `"people_happiness"`, `"cargo_delivery"`, `"noise"`, `"pollution"`). **game** (one town, Very Low noise sensitivity): it returns the multiplier (0.25), and the save keeps the setting. Other sensitivity values were not seen, nor whether changing the setting in a running save takes effect at once.
- The separate Traffic Congestion slider (0 to 200 %) appears to do nothing at present.

## Town growth, experience and development commands

Evidence tags as above. The base script is `game_mechanics/towns/town_growth.script.tl` (game script `town_cargo.gs`), read from the installed `game_mechanics.zip`.

**Base growth (files)**
- Target: each growth step takes `initialSum x growthFactor(level)` as the town's new total, where `growthFactor` is a cubic in the level worked out from the town's experience (`town_cargo_util.getGrowthFactor`, `scripts/util/town_growth_function.tl`). If its whole part is above the current total (`initialLandUseCapacities[i] x sizeFactors[i]`, summed), the extra is split over R/C/I by usage (line usage and cargo supply over demand, `town_growth.script.tl:377-413`), kept between `townGrowthMinDistrictFraction` and the per-town (0.4 to 0.5) and per-map (0.32 to 0.4) caps, and written back with `makeTownUpdateSizeCmd`. If nothing grows it still sends `makeTownUpdateSizeCmd(town, town.sizeFactors)` (`:557`), "in case initialLandUseCapacities changed".
- Towns with `developmentActive == false` are skipped by that step (`:345`), and `addExperience` returns at once for them (`:28`), so their experience stops. Level-ups and new cargo needs still run, on the frozen experience.
- Experience comes from passenger arrivals (`OnToArriveAtDestination`, tier 0 same town, 1 neighbour, 2 other), delivered cargo (`OnCalcTicketPrice`, tier from the cargo category), the Towns event `addExperiencePercentage`, and `growthPerTick` (0). Each is `amount x round(2^tier) x xpFactor`, where `town_util.getXpFactor` is the authority rating factor times the construction bonus.
- The Towns event `_debugAddExperience {entity, amount}` adds to a town's experience without the development check (`handleEvent`), and indexes `townState[entity].experience` without a nil check, so it throws for a town the base script has no record for yet (`town_growth.script.tl:577-586`). **files** only, not tested in game.
- `town_cargo_util.getTownCargoState(town)` reads a town's experience record from the `town_cargo.gs` script state through `gameScriptSystem.getEntityForGameScript("::/game_mechanics/towns/town_cargo.gs")` and `state_native:findPath`. A game script can use it; whether another script's state is readable from a mod's script is **LIVE**.

**Commands**
- `makeTownSetDevelopmentActiveCmd(town, false)` turns a town's own growth off. **game** (growth experiment, 2026-12-27)
- With development off, `makeTownDevelopAtCmd(position, false, true)` adds one building per call along existing streets and adds no streets, including along roads the player built afterwards. Buildings filled a road built about 5 weeks earlier. **game** (Fordbridge, 55 calls: 83 to 134 buildings, same street count)
- With development off, calls still add buildings while free plots remain; the rate fell to 3 or 4 buildings per 5 calls as plots ran out. **game**
- `makeTownUpdateSizeCmd` is the likely cause of new streets: they appeared only in cycles with size updates. **game** (observed, cause not isolated)
- `computeWeightedTargetTownBuildingCapacityPerType` is not a usable goal: with `sizeFactors` fixed at 1.104 and development off, it rose with the built capacity (target stayed about 1.104 x built: 230 to 305 while built went 208 to 277). What it is based on is unknown. **game**
- Whether `computeActualTownBuildingCapacityPerType` and `initialLandUseCapacities x sizeFactors` are in the same units is **LIVE** (at the start of the experiment, size 1.0, built 284/268/253 and the engine target 286/272/256 agreed).
- `initialLandUseCapacities` is small and stays so in vanilla; in a town the mod builds it is reset. Vanilla Plainfield (development on, level 8, factor 5.28, measured on branch growth-measure): initial 58/69/87, `sizeFactors` 5.218/6.594/4.269, engine target 303/455/371, built 302/461/369, so built tracks `initial x sizeFactors` (the same units) and `sum(initial) x factor` = 214 x 5.28 = 1130. **game**
- With the mod (development off, built by `makeTownDevelopAtCmd`), same save: built 329/515/468 against engine target 1718/3396/1998, which is built x `sizeFactors`. So `initialLandUseCapacities` was reset to about what is built while `sizeFactors` stayed; reading the live initial and applying the level factor again runs away (about 20 times vanilla growth). The Champlin and Plainfield logs show `initialSum` following built (366 to 1481; 1281 to 2517). **game** (tgrow-plainfield.log). Not known: whether switching development off or each `DevelopAt` call causes the reset; if it is the calls, the live initial keeps following built the whole time. **LIVE**
- Consequence: the engine's target is not a usable goal while we build, and no vanilla ratchet is shown: vanilla's initial stayed small and built tracked the target. An earlier reading here (vanilla ratchets on built) was drawn from the mod-built towns and is withdrawn. The mod captures `initialLandUseCapacities` when it takes a town over and uses only that. **game** for the numbers, **files-only** for the cause
- Units: with the reset initial the engine target was 7112 against built 1312 (ratio 5.4 = the growth factor). That is the reset initial times `sizeFactors`, not a different unit: in vanilla Plainfield built and `initial x sizeFactors` agree. **game**
- `makeTownSetInitialLandUseCapacitiesCmd(town, {r, c, i})` sets the initial capacities (integers); the base town editor sets them to `round(wantedCapacity / sizeFactors[i])` (`gui.zip`, town editor `makeCmdSize`). With no list the engine updates them itself (`api/tealdef/api/cmd.d.tl`). **files-only**; what the engine does to them when development is switched on or off is **LIVE**.
- The reset is caused by the first `makeTownDevelopAtCmd`, not by switching development off: Golden Glades at take-over and after development off had initial 203/126/218; after the first call 430/171/261 (= built), and the engine target became built x `sizeFactors` (902/238/320). Each further call resets it again. **game** (tgmeas-fixed-on-off.log; vanilla for the same save in tgmeas-vanilla.log, summary in `vanilla-growth-measured.md`)
- `makeTownSetInitialLandUseCapacitiesCmd(town)` without the capacities argument "automatically updates" them (the game's declaration says so), which is probably what a DevelopAt does to reset the initial to what is built. **files-only** (`api/cmd.d.tl`); the game's Lua files do not contain the engine side. When the reset happens is not known: at the command, or when the building appears. Sending the wanted capacities right behind each DevelopAt kept the wanted target in effect until the building appeared (**game**, building-type test, below).
- `makeTownSetInitialLandUseCapacitiesCmd` works: at give-back Plainfield went from 312/476/377 to 60/72/88 and stayed there, and the engine target fitted what was built. **game** That was sent after development ON. With development off the restore also works, and the game's target stays equal to the mod's (**game**, `vanilla-growth-measured.md`, 2026-12-27). A command queued right after a `makeTownDevelopAtCmd` runs after it (the mod relies on queue order): **game**, see "What `makeTownDevelopAtCmd` builds".
- With the mod, towns still overshoot: Golden Glades, mod target 451/191/274, built 503/190/335. Only commercial was short, but the engine chose the type of each new building and kept adding homes and industry until commercial caught up. All towns: 164 buildings added against 36 in vanilla. **game** The cause (the reset values skewing the choice of type) is a guess. **LIVE**
- `makeTownDevelopAtCmd` returns nothing to the script: whether a call added a building is known only from the town's building count later. Whether a building appears within one game day is **LIVE**.

**What `makeTownDevelopAtCmd` builds (building-type test in Bootle, 2026-12-28; all **game** unless marked)**
- One call has one effect: a new building, an upgrade of one existing building, or nothing. Built capacity moved for no other reason, so an effect can be credited to the call that was waiting. A new building lands 90 to 164 m from the requested position; an upgrade is of a building 11 to 39 m from it.
- An upgrade is an in-place change: the building keeps its id and its `TOWN_BUILDING.level` and `PERSON_CAPACITY.capacity` rise. Upgrades are not limited to the type that is short: in the test, 14 of 22 upgrades at mixed spots and all upgrades in a homes area (with only shops short) were of other types. A building at level 3 often could not be upgraded again (4 of the 5 calls without effect).
- In an area where the neighbours are all one type, a new building is of that type whatever is short: 12 of 12 shops in a shops area, 12 of 12 industry in an industry area, and no new building of another type in a homes area (12 calls, all upgraded homes). With only shops short, 20 calls in a homes area or at mixed spots gave no new shop.
- At mixed spots (at least 8 buildings within 100 m, no type above about half) 3 of 12 spots built a new building, the same 3 every round and the same type each time; there the new type matched the most common type within 100 m of where it landed (one shops/industry tie). The other spots only upgraded or built nothing.
- Capacity targets queued right behind each call (`makeTownSetInitialLandUseCapacitiesCmd`) were in effect in all 178 samples taken while waiting, so the queue order holds: a command queued right after a `makeTownDevelopAtCmd` runs after it, and the wanted weighted target stayed until the building appeared.
- **The nearest building decides the type** (edge test, same town, 11 spots, 55 requests in 127.8 game days, all of them built; **game**, one town only): every new building had the type of the building nearest to the requested point, whatever type was short (+200 for one type per request; the wanted targets were in effect in all 55 wait samples). At the one spot where "nearest building" and "most common type within 100 m" disagree (industry at 231-244 m, homes at 254 m), four buildings landed among mostly homes and were still industry. Follow-up requests at a spot gave the type of its first building in all 44 cases, also with another type short.
- **With nothing near the request** (no building within 150 m of the spot), the building still landed 130-258 m away among existing buildings: each had at least 3 within 100 m, at least one of its own type. No new district was started. **game**, one town.
- **Edge spots gave new buildings, full district middles gave upgrades**: all 55 requests at the edge (none to four buildings within 100 m) were new buildings; requests inside the full homes area in the earlier run gave only upgrades. The comparison is across the two runs, not one controlled test. **game**, one town.
- `TOWN_BUILDING.blockedDevelopment` (boolean) is readable from a script; the call returns no reason for doing nothing. **files only** (`api/tealdef/api/engine.d.tl:1327`), not tested in game.

**Reading buildings (files-only unless noted)**
- `TOWN_BUILDING` component: `level` (1-4), `parcels` (the plot), `depth`, `town`, `timeBuilt`, `personCapacity` (an entity), `blockedDevelopment`. **files-only** (`api/tealdef/api/engine.d.tl:1308`)
- `PERSON_CAPACITY` component on that entity: `type` (0 = homes, 1 = shops, 2 = industry; the declaration's 1/2/3 is wrong, see above) and `capacity` (tenants or workers). **game** for the numbering (`engine.d.tl:829`)
- An upgraded building keeps its id (level and capacity change in place; **game**, see "What `makeTownDevelopAtCmd` builds"). Whether a building is ever replaced by a new id on its plot is **LIVE**.
- Cost of reading these components for about 500 buildings per town is unknown; the town growth control reads each building's position and type once and keeps them (`docs/town-rci/README.md`). **LIVE**

**Finding a town's streets (files unless noted)**
- Buildings: `api.engine.system.townBuildingSystem.getTown2BuildingMap()[town]`. **game** (growth experiment)
- Street segments near a point: `api.engine.util.octree.findEntitiesInCircle(Vec2f, radius, BASE_EDGE)`, filtered to those with a `BASE_EDGE_STREET` component. **game**
- Connected segments: `api.engine.system.streetSystem.getNode2StreetEdgeMap()` maps a node to its street segments; a segment's nodes are `BASE_EDGE.node0` and `node1`. The map covers the whole world and is rebuilt on each call. Not tested in game.
- Locked: `BASE_EDGE.roadDevelopmentLocked`. Whether the lock set with the Locking Tool is readable this way is **LIVE**.
- A `R::Component` with a `size` and a plain `backgroundColor` draws a flat rectangle; the base game uses it for a 1 px separator (`content_card.css.lua`, `card-children-separator`). **files**; used as flat, fixed-size cells in the bar graph, they stayed put when zooming (**game**, 2026-12-27).
- Centring with `gravity = {0.5, 0}` a 20 px cell inside a 24 px column came out uneven at a UI scale of about 1.6 (about 4 screen px on the left, 2 on the right, instead of 3 and 3): sizes scale to whole screen pixels, so the centring offset rounds differently from the sizes. **game** (screenshot, 2026-12-27; the rounding rule itself is a guess). Build symmetric overhangs from two equal pieces instead of centring: with two 3 px pieces the middle line sticks out equally on both sides (**game**, 2026-12-27, build d49cd80; other UI scales are **LIVE**).
- Do not build a bar from parts of different sizes with a 9-slice `backgroundImage1`: in game (2026-12-27) the middle line moved with the bar's end and changed with zoom. Cause not isolated in game; inferred from files only (**files only**): the image sets a minimum size and rounded corners, and small sizes round per part when scaled. Use the same cells for every value and change only colour.
- While the traffic overlay is open, the game shows its own town label without the bars; the bars return when the overlay closes. **game** (2026-12-27, build d49cd80)

## Calls behind the town ratings and growth (files)

Behaviour is in [`../game-mechanics/`](../game-mechanics/README.md); not tested in game.

- `api.engine.system.townBuildingSystem.getCargoSupplyAndLimit(town, landUse)` returns `{cargoTypeId: {supply, limit, ...}}` summed over the whole town (`town_util.tl:93-110`); `getLandUsePersonCapacities(town)` gives the person capacity per land use.
- `api.engine.util.town.getTownLineUsage(town)`, `getTownEmissionDB(town)` (`{noise, pollution}`; only `noise` is in dB, see "Emission readings" below), `computeTownsTrafficSpeedMap(scale)` (per town, first value is the raw traffic rating, negative when unknown), `getTownHappinessStats(town, 0)` and `getTownDeliveriesStats(town, duration, false, false)` feed the ratings.
- `api.cmd.makeTownBuildingSetBlockedDevelopmentCmd(building, bool)` sets `TOWN_BUILDING.blockedDevelopment` (the "Historic Preservation" checkbox, `gui/entity_window/town_building/town_building.tl`).

## Emission readings

Evidence: **game** unless tagged. One town (Bootle, 1177 buildings, 129 sample points beside its streets), 8 weekly readings over 7 weeks, noise sensitivity 0.25, growth control off. Limits: one town and one save.

- `api.engine.util.town.getInterpolatedEmission` works at any point, built or not, at 2 to 6 µs per value. It gives an average and a current value. The **average is stable** (a point moved 0.4 to 1.2 dB in 7 weeks); the **current value is not** (the median over the points fell 6.9 dB in the same weeks). Over the points the average spanned about 18 dB between the quietest and loudest 10 % and 66 to 85 dB at the 10 % ends, so it separates quiet from loud sites. The noise overlay, terrain tooltip and building window use the average (**files**).
- `getTownEmissionDB(town).noise` is close to the mean at the town's buildings (75.0 dB against 75.3) and is **not shifted by the sensitivity**: a rating computed from it with the -6 dB shift of 0.25 gave 0.735 against the game's 0.734. The shift is applied only when the rating is computed (**files**), so a mod that wants the player's setting must apply it itself.
- `getTownEmissionDB(town).pollution` is **not in dB**: it is a raw sum (about 33,000 in that town). The rating divides it by the number of grid cells before converting to dB (**files**).
- Scales (**files**): noise rates from 65 dB (best) to 80 dB (worst) and its overlay spans 63 to 85 dB in 12 steps; pollution rates from 60 to 74 dB and its overlay spans 57 to 80 dB.
- Cost per call (**game**, first / last reading): noise and pollution at 1177 buildings 11.0 / 27.5 ms, at 129 points 1.6 / 4.8 ms, settings and ratings 0.6 / 0.8 ms.
