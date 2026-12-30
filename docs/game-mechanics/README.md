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
| [visitors.md](visitors.md) | What people travel for, and how landmarks and other attractions get visitors |
| [ratings.md](ratings.md) | Noise, pollution, traffic, happiness, delivery and reputation ratings |

Source paths below are inside the game's `base/content/` zips; `game_mechanics.zip` holds `game_mechanics/towns/` (`town_growth.script.tl`, `town_util.tl`, `town_cargo_util.tl`, `towns.script.tl`) and `game_mechanics/emission/`.

## Open questions and the smallest test for each

Industry facts (which buildings receive cargo) are in [cargo.md](cargo.md); noise facts in [ratings.md](ratings.md).

1. **What makes the engine upgrade, downgrade or remove a building?** Measured where, not why: with development on it happens almost only in towns whose target grows (and removal where built capacity is above target), none with development off ([buildings.md](buildings.md)). Open: why 11 small towns never grew, what triggers the 141 level downs, and whether a steady-state year looks like the later quarters of the first year. Test: log weekly again for a second year with development on and no catch-up, with each town's experience and level.
2. **Do custom distribution weights move the level mix?** Level falls with distance from the centre in all 17 towns with 100 or more buildings ([buildings.md](buildings.md)). Test: set weights favouring level 3 or 4 (`makeTownCustomDistributionWeightsCmd`) in one growing town and compare new buildings and upgrades by distance with a control town. No level 4 has appeared yet.
3. **Why do some shops in a station's catchment get no cargo?** In one town 28 of 79 shops in a catchment got none, and distance to the station did not decide it ([cargo.md](cargo.md)). Test: log, for each station, the lines that unload there and the shops it catches, in a town with one delivering line, and compare the shops caught by served and unserved stations.
4. **Does noise or pollution near a plot change what is built there?** Build a loud road beside a district edge and compare building types and levels there against a quiet edge.
5. **What does the traffic rating measure on empty roads?** Log `computeTownsTrafficSpeedMap` for a free-flowing and a jammed town with the traffic overlay open.
6. **Do attractions add trips or take them from shops, and what does `destinationWeight` do?** ([visitors.md](visitors.md)). Test: the `attraction-test` mod.
