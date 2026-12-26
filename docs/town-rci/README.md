# Town RCI Display: engine integration

Adds a row such as `R 120  C 45  I -3` under each town's floating label. Package: [`mods/town-rci/`](../../mods/town-rci/), `modId` `danielschaffer_town_rci`. Read-only: it never changes town behaviour. API facts and their evidence tags: [`../api/towns.md`](../api/towns.md).

## How it works

- `town_label.res.lua` registers a `react-replacement-config`. Its `doReplace` replaces `TownHudIcon` with `TownRciHudIcon`.
- `TownRciHudIcon` calls the original recipe with the same arguments, then stacks a `HudIconChildConfig` holding a `TextView` below it in a vertical `BoxLayout`. If the capacity calls fail it returns the original unchanged.
- Demand per land use = target capacity minus built capacity, each summed over the four levels (`demand.lua`). A negative value means built above target. It is the gap between allotted and built capacity, not market demand.
- The values are recomputed every `REFRESH_SECONDS` (5) per label, not every frame. The label's own 0.5 s refresh is unchanged.

## Settings (`config.lua`)

| Constant | Default | Meaning |
|----------|---------|---------|
| `TARGET_MODE` | `"weighted"` | `"weighted"` or `"unweighted"` target |
| `REFRESH_SECONDS` | `5` | Seconds between recomputations per town label |

## Layout and tests

`content/town_rci/`: `config.lua` and `demand.lua` are pure (no engine globals and no `require`, checked by `purity_spec.lua`, which also checks every module load uses a `.lua`/`.tl` path); `town_label.script.lua` is the only engine-facing file; `town_label.res.lua` is the resource. `lua5.2 mods/town-rci/tests/run.lua` (also `lua5.1`, `luajit`).

## Limits

- Only one mod can replace `TownHudIcon`; the last by `order` wins.
- Not tested in game: how the row lays out and scales, which target matches built capacity, and the cost with many towns.
