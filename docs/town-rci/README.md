# Town RCI Display: engine integration

Adds a small bar graph under each town's floating label: three bars side by side, residential (green), commercial (blue) and industrial (orange), growing from a horizontal middle line. A bar goes up when the town's target is above built capacity, down when built is above target, and is empty when demand is met. Exact numbers are in a tooltip on the tab (see Limits). Package: [`mods/town-rci/`](../../mods/town-rci/), `modId` `danielschaffer_town_rci`. The bars are read-only; the town growth control below changes town development when its option is on. API facts and their evidence tags: [`../api/towns.md`](../api/towns.md).

## How it works

- `town_label.res.lua` registers a `react-replacement-config`. Its `doReplace` replaces `TownHudIcon` with `TownRciHudIcon`.
- `TownRciHudIcon` calls the original recipe with the same arguments, then stacks a container (the tab, a `Component` wrapping a `BoxLayout`) below it in a vertical wrapper. The tab has the label's surface and colour, is centred, and holds the three bar columns. The wrapper's negative `innerSpacing` pulls the tab up under the label's bottom edge, so the surface image's rounded top corners are hidden and only the bottom corners show. The label is 3 px shorter when the town's development is off (no growth bar), so the overlap is 6 px with development on and 3 px with it off (`label_layout.tl`, pure and tested; the recipe picks a style class from `town.developmentActive`, read guarded in a 5 s timer state of its own so a change re-renders the tab, and the css sets the matching `innerSpacing` and spacer height). `town_label.css.lua` holds the styles and hides the tab at the zoomed-out level. If the capacity calls fail it returns the original unchanged.
- Bars (`bars.tl`, pure and tested): height = (target - built) / built, full at `FULL_AT_FRACTION` (20 %) either way, in `STEPS` (8) steps of `STEP_PX` (3 px) per direction, `BAR_WIDTH` (20 px) wide. A gap below `MET_BELOW_CAPACITY` (5, an assumed size of one small building, to tune in game) counts as met; with nothing built, any real gap is full height; a real gap shows at least one step. Each column is a vertical box `[gap][fill up] line [fill down][gap]`; heights are `rci-h1..rci-h8` style classes (one set of classes, no per-frame styling), and zero-height parts are left out. The middle line (`AXIS_PX`, 2 px) is drawn per column in the land-use colour, so the three can be told apart when demand is met. Fills are a `Component` with `default_surface.tga` as a nearly flat 9-slice (1 px corners), tinted by the land-use colour. No chart component is used: `Chart` in the game's declarations is a data-series widget with its own tooltips, heavier than a few styled components.
- The target comes from one place: `readDemand` in `town_label.script.tl` (via `demand.select`), which returns the target and built totals; the bars and the tooltip both use them.
- Demand per land use = target capacity minus built capacity, each summed over the four levels (`demand.tl`). A negative value means built above target. It is the gap between allotted and built capacity, not market demand.
- The values are recomputed every `REFRESH_SECONDS` (5) per label, not every frame. The label's own 0.5 s refresh is unchanged.

## Settings (`config.tl`)

| Constant | Default | Meaning |
|----------|---------|---------|
| `TARGET_MODE` | `"weighted"` | `"weighted"` or `"unweighted"` target |
| `DEBUG_COMPARE` | `false` | `true` adds the gap against the other target to each tooltip line; only then is the second target computed (`demand.select`) |
| `REFRESH_SECONDS` | `5` | Seconds between recomputations per town label |

## Layout and tests

`content/town_rci/`: `config.tl`, `demand.tl`, `bars.tl` and `label_layout.tl` are pure (no engine globals and no `require`, checked by `purity_spec.lua`, which also checks that every module load uses a `.lua`/`.tl` path to a file that exists); `town_label.script.tl` is the only engine-facing script. `town_label.res.lua` (the resource) and `town_label.css.lua` (the styles) stay Lua: the game reads those as `data()` files. Types are in `mods/town-rci/tealdef/town_rci_def.d.tl`. `tools/test.sh lua5.2` runs the specs (also `lua5.1`, `luajit`); `tools/typecheck.sh` type-checks. See [../api/teal.md](../api/teal.md).

## Limits

- Only one mod can replace `TownHudIcon`; the last by `order` wins.
- Tested in game (2026-12-27): the game loads `config.tl`, `demand.tl` and `town_label.script.tl` directly. Not covered: type-error behaviour in game.
- Tooltip: set as `meta.tooltip` on the tab (`Meta.tooltip` exists in the game's declarations). Seen in game (2026-12-27): the tooltip shows when hovering over the bars, although the label recipe calls `setMouseTransparent(true)`.
- Bars seen in game (2026-12-27): they draw on the label and the heights are right. The first size (10 px wide, 2 px steps, thin white line) was too small and the met-demand line looked broken, so now: 20 px wide, up to 24 px up and 24 px down, a 2 px line coloured per land use (constants in `bars.tl`; the new look is not yet seen). A zero-height `Component` is avoided by leaving those parts out (not tested whether it would work).
- Tested in game: the replacement loads, the tab renders and scale with zoom and hide when zoomed out, the capacity calls return values, and weighted and unweighted agreed in three towns.
- Not tested in game: whether the targets ever differ, which target matches built capacity, and the cost with many towns.

# Town growth control

Towns keep growing as in the normal game but never add or change roads: the player plans the roads, towns fill them. Files in `mods/town-rci/danielschaffer_town_rci/content/town_rci/`; evidence tags (**game**, **files**, **LIVE**) as in [`../api/towns.md`](../api/towns.md), which holds the API facts.

## Switch

Mod option "Control town growth", key `town_growth_control` (`mod.json` `params`, `ComboBox` Off/On, default Off), chosen when starting or loading a save and stored with it. It applies to all towns. Turn it off, and load and save once, before removing the mod: towns the mod controls have their own development switched off, and removing the mod while it is on leaves them frozen. The mod description says so. Whether the options screen shows the option and the script reads 0 or 1 is **LIVE** (see [`../api/mod-packaging.md`](../api/mod-packaging.md)); the script logs `TGROW option town_growth_control = <value>` once and treats a missing value as off.

- On: each town whose development is on gets it switched off by `makeTownSetDevelopmentActiveCmd`, and the mod builds for it. Towns whose development was already off and that are not in the mod's list are never touched. If someone else turns a controlled town's development back on, the mod switches it off again at its next step (the option controls all towns).
- Off, or any engine error (logged once as `TGROW PROBLEM ...`): every town the mod changed gets development back and the script stops until the save is reloaded. Towns added later are taken over at the next step; removed towns are forgotten.
- The list of towns the mod switched off lives only in the script state (`growth_state.tl`). A newer or older state version is migrated with the list kept, never reset. If the state is lost altogether (the save loaded without the mod's script state, or the mod removed while on and added again later), those towns cannot be told apart from towns someone else switched off: the mod leaves them off, with the option on or off, and they need `makeTownSetDevelopmentActiveCmd(town, true)` by hand or another mod. Turn the option off and load and save once before removing the mod.

## How it works

| File | Role |
|------|------|
| `growth_config.tl` | Pure settings. `SPEED_MULTIPLIER` (default 1) scales the cap on calls per visit |
| `growth_option.tl` | Pure: option key and `isOn` |
| `town_target.tl` | Pure: the size the base growth step would aim for (a port of the base script's weighting step) |
| `xp.tl` | Pure: the experience the base script drops while development is off |
| `pace.tl`, `roads.tl` | Pure: calls per visit, the books on calls that added nothing, which towns are due, which segments to try |
| `growth_log.tl` | Pure: log lines (prefix `TGROW`) |
| `town_growth.gs.lua`, `town_growth.script.tl` | The game script: the only engine-facing part |

**Keeping the engine's values right.** For a controlled town the mod sets `initialLandUseCapacities` to `round(mod target / sizeFactors)` per land use (`growth_state.tl` `initialFor`) at the start of every visit and queues the same command after each `makeTownDevelopAtCmd` of the visit, because each call resets the initial to what is built (**seen in game**, [`../api/towns.md`](../api/towns.md)). The `sizeFactors` stay frozen while development is off, so the division is stable. The goal is that the next call and the town label see the mod's target instead of built x `sizeFactors`. **Untested in game:** that the command works with development off; that it runs after the call queued before it; and whether it stops the wrong-type overshoot. **No calls once total built reaches total target** (`pace.callsNeeded` works on totals), even when one type is short, so a wrong type choice cannot run away; vanilla ends within about 5 % below target. Roads are left alone.

**Pace.** Vanilla growth aims at `initialSum x growthFactor(level)`, split over R/C/I by usage, where the level comes from the town's experience. The aim of each step is `sum(initial) x growthFactor(level)`, with `initial` captured when the mod took the town over and kept in the saved state: the engine resets the live `initialLandUseCapacities` to about what is built, which made the target run away (**game**, docs/api/towns.md). Entries saved without it use an estimate, live initial / `sizeFactors`, stored on the first visit (**files-only** guess: close, not exact). On give-back the mod sends `makeTownSetDevelopmentActiveCmd(true)`, then `makeTownSetInitialLandUseCapacitiesCmd` with `round(built / sizeFactors)` per land use, so vanilla aims near what stands. The order is chosen from the API files and untested: if switching on resets the initial, the set command overwrites it; if the set command is ignored while development is on, the town keeps the reset initial and vanilla aims far above its size (**LIVE**). The mod keeps its own target per land use for each controlled town, starting at `initialLandUseCapacities x sizeFactors` when it takes the town over, and advances it with the base script's own step (`town_target.tl`; the usage inputs are worked out the same way as the base script, using `town_util.getCargoSupplyDemands`, `getTownLineUsage` and `LineUsageRatingMultiplier` directly). The base script drops all experience for a town with development off, so the target would freeze. The mod therefore subscribes to the same events, works out the experience the base script would have added (the copied accrual is in `xp.tl`, the factor comes from `town_util.getXpFactor`, the amounts from the base growth config) and passes it on with the Towns event `_debugAddExperience`, so the base experience, levels and cargo needs keep moving and good transport still drives growth. It reads the experience back to check it arrived; after `TOP_UP_MISS_LIMIT` misses it logs once, stops passing experience on and keeps growing toward the last target. The mod does not count experience twice: it counts only for a town it controls whose development flag is off, which is exactly when the base script ignores the event. It sends what it holds before it gives a town back.

A town is visited at most every `VISIT_DAYS` (a step every `STEP_DAYS` visits at most `MAX_TOWNS_PER_STEP` of the longest waiting). At a visit it settles the last calls, passes on experience, advances the target, and while built capacity is below the target (summed gap over land uses, in average buildings, rounded) makes up to `MAX_CALLS_PER_VISIT x SPEED_MULTIPLIER` calls `makeTownDevelopAtCmd(position, false, true)`. The game chooses the building type, so a type can overshoot its own target while another catches up. Nothing is built above the target.

**Roads.** Targets are street segments within `NEAR_BUILDING_RADIUS` of a sample of the town's buildings (`SEED_BUILDINGS` per visit, in turn) and within `CENTRE_RADIUS` of its centre, then segments connected to those up to `MAX_HOPS` steps (so a new empty road the player connects is found), at most `MAX_CANDIDATES`, in order, taken in turn. Roads with `roadDevelopmentLocked` are walked through but never targets. Country roads count.

**Calls that add nothing.** Per town, in the script state (`TownControlEntry`): `calls`, `added` (buildings those calls added, from the building count at the next visit), `empty` (calls that added none), `streak` (visits in a row that made calls or found no road and added nothing; reset by a building) and `noRoad` (visits that wanted a building and found no road). A later "needs more road" alert can read `streak`.

**Log.** Every `LOG_DAYS` per town: date, name, experience, level, growth factor, the mod's target, built, the engine's own target (for comparison with the bars), buildings, calls, added, empty, streak, speed. `just log` shows warnings and errors only; the lines are in the game's log file.

## Limits

- Experience that is held but not yet passed on is sent when a town is given back only if the base script has a record for the town; the town gets its development back either way. The fraction below one experience point is dropped on give-back. A pass-on failure (`topUpBroken`) lasts for the session and is not saved, so the next load checks again.
- Every counted event reads the script state (`state:get()`); the cargo tier lookup is cached per cargo type. The cost with many towns is **LIVE**.
- Never tested in game: everything above except what the experiment showed (see [`../api/towns.md`](../api/towns.md)). The event subscription, the experience pass-on, the option, the units of built capacity against the target, and the cost with many towns are **LIVE**.
- The copied constants and lines are checked against the installed base files by `tests/vanilla_match_spec.lua` (skipped in CI and without the game).
- When the player turns the option off, towns resume vanilla growth from their stored size: the first base step catches up all the growth the mod's target had made, and sends size updates (which add streets). The mod never writes the size itself.
- Building type, zoning and the bars are untouched; a controlled town's bars compare built capacity with the engine's own target, which follows what is built.

## Growth measuring (TGMEAS)

The growth script also measures, with the option on or off (it only reads): `growth_measure.tl` (pure) and the measuring section of `town_growth.script.tl`. Per town it logs a `TGMEAS` baseline, then one line every `MEASURE_DAYS` (10) game days with state, building changes (added, removed, replaced on the same plot, fresh), capacity gained, distances from the town centre and street segments near it. The state is in memory only, so a reload starts new baselines. Settings: `growth_config.tl` (`MEASURE_*`, `PLOT_TOLERANCE`, `STREET_RADIUS_*`). Read the lines with `grep TGMEAS` in the game log. Fields are `key=value`; `base=1` marks a baseline.

With the option on, each line also has `ctl=1 mod-target(RCI)= taken-initial(RCI)=` (the mod's own target and the initial capacities it captured; `ctl=0` otherwise), so `built` can be compared with the target as in `docs/vanilla-growth-measured.md` (project store). A later line has `recap=N recap-cap(RCI)=`: buildings whose capacity could not be read when first seen (`nocap`) and were read at this sample.

`TGMEAS <date> TRACE <label> ...` lines (read only) give `dev`, `initial`, `sizes`, `live-target` (initial x sizes), `engine-target`, `built`, `buildings` and, for a controlled town, `mod-target` and `taken-initial`, at: `takeover-before` (just before development is switched off), `dev-off-seen` (the first step that sees it off), `after-first-developat` (the visit that settles the town's first DevelopAt calls), and on give-back `giveback-before`, `giveback-after` (0.02 days later) and `giveback-after-5d`. They show what resets the live initial capacities and whether give-back holds. **Files-only:** that the commands have applied by 0.02 days, and that `takeover-before` shows the pre-takeover values, are assumptions until a run shows them (**LIVE**). Traces due later live in the Lua copy that scheduled them and are lost on a reload. Every Lua copy of the script still measures on its own, so a town has several lines per sample (not de-duplicated: that needs shared saved state).
