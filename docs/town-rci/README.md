# Town RCI Display: engine integration

Adds a small bar graph under each town's floating label: three bars side by side, residential (green), commercial (blue) and industrial (orange), growing from a horizontal middle line. A bar goes up when the town's target is above built capacity, down when built is above target, and is empty when demand is met. Exact numbers are in a tooltip on the tab (see Limits). Package: [`mods/town-rci/`](../../mods/town-rci/), `modId` `danielschaffer_town_rci`. Read-only: it never changes town behaviour. API facts and their evidence tags: [`../api/towns.md`](../api/towns.md).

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
