# Base game mechanics (towns)

How Transport Fever 3's own town mechanics work, as far as known. [`../api/`](../api/README.md) documents the calls; these pages document the behaviour behind them.

Every fact carries one tag:

- **game**: tested in a running game, with the limits of the test given.
- **files**: read from the shipped scripts and stubs (`base/content/*.zip`, `api/tealdef/api/`). The town developer itself (building choice, streets, upgrades) is compiled engine code, so the files can only show what the scripts feed it.
- **inferred**: a conclusion from the above, not seen directly.

| Page | Mechanic |
|------|----------|
| [growth.md](growth.md) | Experience, level, target capacity, how a target is split over homes, shops and industry |
| [buildings.md](buildings.md) | Building type and placement, upgrades, removal, historic preservation |
| [roads.md](roads.md) | Street growth and locking |
| [cargo.md](cargo.md) | Cargo and passengers delivered to a town, and what undelivered demand does |
| [../api/cargo-industry-stocks.md](../api/cargo-industry-stocks.md) | Adding cargo types, which vehicles and warehouses take a cargo, industry stock lists and recipes |
| [industry-output.md](industry-output.md) | Industry rules: the wait between batches, what a batch needs, workers |
| [ratings.md](ratings.md) | Noise, pollution, traffic, happiness, delivery and reputation ratings |

Source paths below are inside the game's `base/content/` zips; `game_mechanics.zip` holds `game_mechanics/towns/` (`town_growth.script.tl`, `town_util.tl`, `town_cargo_util.tl`, `towns.script.tl`) and `game_mechanics/emission/`.

## Open questions and the smallest test for each

1. **What triggers an upgrade or removal, and where?** Pause on a save with town development on, no scripts, and log each town building's id, level and position every in-game week for a year. Does upgrading happen away from where the player or a script acts, and does it stop with development off?
2. **What sets the target level (density), and does location matter?** Log level against distance from the town centre for all buildings of one town; then set level weights to favour level 4 (`makeTownCustomDistributionWeightsCmd`) and see whether new buildings and upgrades change.
3. **Is delivery limited to a station's catchment?** Serve exactly one shop with a station that reaches no other, deliver goods, and compare that shop's stock and the town's supply figure (`getCargoSupplyAndLimit`) before and after.
4. **Does noise or pollution near a plot change what is built there?** Build a loud road beside a district edge and compare building types and levels there against a quiet edge.
5. **What does the traffic rating measure on empty roads?** Log `computeTownsTrafficSpeedMap` for a free-flowing and a jammed town with the traffic overlay open.
