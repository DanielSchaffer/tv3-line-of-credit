# Town RCI Display: engine integration

Adds a row of three pills under each town's floating label: residential (green), commercial (blue) and industrial (amber), each showing only its value, in bold white. Package: [`mods/town-rci/`](../../mods/town-rci/), `modId` `danielschaffer_town_rci`. Read-only: it never changes town behaviour. API facts and their evidence tags: [`../api/towns.md`](../api/towns.md).

## How it works

- `town_label.res.lua` registers a `react-replacement-config`. Its `doReplace` replaces `TownHudIcon` with `TownRciHudIcon`.
- `TownRciHudIcon` calls the original recipe with the same arguments, then stacks a container (the tab, a `Component` wrapping a `BoxLayout`) below it in a vertical wrapper. The tab has the label's surface and colour, is centred, and holds the three `TextView` pills. The wrapper's negative `innerSpacing` pulls the tab up under the label's bottom edge, so the surface image's rounded top corners are hidden and only the bottom corners show. `town_label.css.lua` holds the styles and hides the tab at the zoomed-out level. If the capacity calls fail it returns the original unchanged.
- Demand per land use = target capacity minus built capacity, each summed over the four levels (`demand.lua`). A negative value means built above target. It is the gap between allotted and built capacity, not market demand.
- The values are recomputed every `REFRESH_SECONDS` (5) per label, not every frame. The label's own 0.5 s refresh is unchanged.

## Settings (`config.lua`)

| Constant | Default | Meaning |
|----------|---------|---------|
| `TARGET_MODE` | `"weighted"` | `"weighted"` or `"unweighted"` target |
| `DEBUG_COMPARE` | `false` | `true` makes each pill read `<demand>/<demand against the other target>`; only then is the second target computed (`demand.select`) |
| `REFRESH_SECONDS` | `5` | Seconds between recomputations per town label |

## Layout and tests

`content/town_rci/`: `config.lua` and `demand.lua` are pure (no engine globals and no `require`, checked by `purity_spec.lua`, which also checks every module load uses a `.lua`/`.tl` path); `town_label.script.lua` is the only engine-facing script; `town_label.res.lua` is the resource and `town_label.css.lua` the styles. `lua5.2 mods/town-rci/tests/run.lua` (also `lua5.1`, `luajit`).

## Limits

- Only one mod can replace `TownHudIcon`; the last by `order` wins.
- Tested in game: the replacement loads, the tab and pills render and scale with zoom and hide when zoomed out, the capacity calls return values, and weighted and unweighted agreed in three towns.
- Not tested in game: whether the targets ever differ, which target matches built capacity, and the cost with many towns.
