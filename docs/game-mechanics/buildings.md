# Building type, placement, upgrades and removal

## What is a town building

A building's construction file fixes its land use type (homes, shops, industry), level (1 to 4), plot size and era; building definitions hold no weights and no conditions on street, location, noise or pollution (**files**). `PERSON_CAPACITY.type` is 0/1/2 for homes/shops/industry; the stubs' 1/2/3 is wrong ([`../api/towns.md`](../api/towns.md), **game**). Upgrades and downgrades keep the entity id and type and change level and capacity in place (**game**; sections below).

## Type and placement

Who decides the type of a new building: the place, not the shortage (**game**, one town, two scripted test runs; see [`../api/towns.md`](../api/towns.md) for the call).

- Every one of 55 requested buildings had the type of the building nearest to the requested point, whatever type was short. At the single spot where "nearest" and "most common within 100 m" disagreed, the nearest won. Follow-up requests at a spot gave the same type in 44 of 44 cases.
- With no building within 150 m of the spot, the new building still landed 130 to 258 m away, among existing buildings, and never started a new district.
- Buildings landed 90 to 164 m from the requested point in those runs, and upgrades 11 to 39 m. Some later requests, made with a town building nearby, landed closer or farther: 8 to 172 m (**game**).
- A player-placed depot or market (industry constructions) does not count as the nearest building: 12 of 12 requests at one built homes, the type of the nearest town building, not anything of the depot's or market's (**game**).
- A building swapped to another type by script does count: requests next to a swapped shop built shops (4 of 4) and next to a swapped industry building built industry (4 of 4). After saving and loading, one more request at each gave the same type (1 of 1 each), but the nearest building to each request was then another building of the same type (11 m away for the shop, 9 m for industry), so these two requests do not show that the swapped buildings themselves are still copied after loading (**game**; [below](#placing-a-building-by-script)).
- Limits: one town, up to 250 m from the nearest building, scripted requests, targets forced by script. Whether the engine's own growth picks types the same way is **inferred**, not seen. In the untouched 21-town run, 33 of 55 new buildings were not typed, so that run does not show it either.
- The base game keeps a district centre per type (`getTownDistrictCenter`), which fits clustering by type (**inferred**). Players report same-type neighbours in TF2 (unconfirmed).

Whether noise, pollution or street type steers what is built where is not shown anywhere in the files; the help text says noise barriers prevent buildings on those road edges (unconfirmed).

## Upgrades, downgrades and growth by the engine

Measured in one 21-town run (2026-12-28, one year of the game's own growth with development on, then one year with development off, weekly readings of every building; **game**). Scripts only read; a test depot and market were placed and the player kept playing, so Bootle (62712) was touched.

- The scripts never upgrade a building: vanilla growth sends only `makeTownUpdateSizeCmd`, and no shipped script calls `makeTownDevelopAtCmd`, so upgrading and building are engine work (**files**).
- `makeTownDevelopAtCmd(position, developStreets, upgradeBuildings)` is the only call that names upgrades. With `upgradeBuildings` true, a request in the full middle of a homes district upgraded a building (12 of 12 requests, 32 capacity) and built nothing, while requests at the edge of a district built new buildings (**game**, one town, scripted test). 4 of the 5 requests with no effect were at a building already at level 3.
- **With development on** (year A, 21 towns, 6398 buildings at the start): 1353 changes: 466 new buildings, 88 removed, 491 level ups, 141 level downs and 167 capacity-only drops (166 of them halved at the same level). 6398 buildings became 6776. Levels move in place (same entity id, same type); level ups were 1 to 2 (418), 2 to 3 (57), 1 to 3 (16), level downs 3 to 2 (116), 2 to 1 (22), 3 to 1 (3). Three buildings changed level twice, each up and back down or down and back up.
- **With development off** (year B, 21 towns, 6776 buildings): no building was added, removed, upgraded or downgraded and no capacity changed in 51 weekly readings (the log's last week, 7 days before the end of the year, was not read). Targets and built capacity did not change either. The 14 changes in the reading at the switch happened in the last five days before it, with development still on.
- **Where change happened:** only where the town's target grew. 10 of the 21 towns had a growing target in year A and had 1326 of the 1353 changes. The other 11 (target unchanged all year, development on) had 0 level ups, 2 new buildings, 15 removals and 10 level downs. They are the 11 smallest towns (44 to 127 buildings; the growing ones have 162 to 1177); why they did not grow is not shown.
- **Catching up:** development was off in every town before the run. In the first 13 weeks there were 46 of the year's 88 removals and 210 of its 632 level changes (ups and downs), against 12 to 17 removals per later quarter; 6, 12 and 11 towns started with built capacity above target for homes, shops and industry, and by the end only one town (shops) still was. So year A overstates a steady rate; the later quarters are lower (new buildings 138, 119, 113 and 96 per quarter; level changes 210, 176, 139 and 107). A year later a steady rate may be lower still.
- **Downgrades:** 141 level changes down, 7% of the buildings at level 2 or 3 per year, in every distance band out to 600 m; 131 of them in the 10 growing towns. What triggers them is not shown. They look like the engine trading capacity between buildings while the town's target is met, which is **inferred**.
- **Removal** is by the engine, with no script involved: 88 buildings in year A (36 shops, 33 homes, 19 industry); 75 at level 1, 10 at level 2, 3 at level 3. It is mostly where a town starts above its target (previous bullet), and then closes the gap.
- **Replacement on the plot:** for 37 of the 88 removed buildings a new building appeared within 10 m in the same town (an upgraded building had one in 12 of 491 cases, about 2 per 88), 15 of them within 4 weeks, and 13 of those 15 of the same type. Entity ids are reused: 8 ids were removed and later given to a new building, 2 of them in another town. So a building replaced on its plot looks like a removal plus a new building with the same or a nearby position, not like a level or type change. The pairing is by position and time only (**inferred**).
- The engine still obeys develop calls with development off (**game**, earlier test).

## Does a building change type in place?

No change of type was seen in 1353 changes (**game**): the log would have listed it, and 6317 of the 6318 buildings present at both ends of year A kept their type; the exception is an id that was removed and re-issued in another town. A type change can still come with a replacement (the new building near a removed one had a different type in 13 of 52 pairs within 20 m; **inferred**).

## Target level (density)

Target capacities are tables `[type 1..3][level 1..4]`, and the level mix is steered by custom distribution weights per type (`makeTownCustomDistributionWeightsCmd`, **files**). Whether those weights move the mix in game was not tested.

**Level follows distance from the town centre (game, 21 towns, 6398 buildings at the start of year A, distance as the log's `dist`).**

| Distance | Buildings | Level 1 | Level 2 | Level 3 | Average level |
|---|---|---|---|---|---|
| 0-100 m | 587 | 50% | 40% | 10% | 1.61 |
| 100-200 m | 1382 | 51% | 40% | 9% | 1.58 |
| 200-300 m | 1468 | 62% | 34% | 5% | 1.43 |
| 300-400 m | 1063 | 73% | 24% | 3% | 1.30 |
| 400-500 m | 908 | 93% | 7% | 0% | 1.07 |
| 500-600 m | 641 | 99% | 1% | 0% | 1.01 |
| 600 m and more | 349 | 100% | 0% | 0% | 1.00 |

- No level 4 building exists in any of the 21 towns, and the 11 non-growing towns have no level 3.
- Within a town the rank correlation of distance and level is negative in all 17 towns with 100 or more buildings: -0.13 to -0.73, and -0.55 or lower in 9 of the 10 largest. Homes, shops and industry all show it; the homes share rises from 45% at 0-100 m to 71% beyond 600 m.
- A building's capacity at level 1 does not depend on distance (homes about 2.5, shops 4.3 to 5.2, industry 4 to 5); at level 2 it does: homes 8.7 inside 100 m and 5.1 at 400-500 m, shops 16.4 inside 100 m and 9 to 10 beyond 200 m, industry 12.8 and 8.0. The level alone does not fix the capacity.
- **Outer areas as the centre grows** (year A, growing towns): the share of level-1 buildings that went up in level was 12.7% at 0-100 m, 17% at 100-200 m, 23.3% at 200-300 m, 16.8% at 300-400 m, 9.1% at 400-500 m, 1.3% at 500-600 m and 0 of 349 beyond 600 m. The level 2 share rose from 24% to 35% at 300-400 m and from 7% to 13% at 400-500 m. So the dense zone moved outward by about one band in a year (**inferred** from two snapshots), and areas more than 500 m out stayed level 1. How far out depends on the town's size, and one year of 10 growing towns cannot show a limit.
- New buildings: 466 in year A (the log's `new`, all level 1), 407 of them more than 300 m out (0-100 m 6, 100-200 m 7, 200-300 m 46, 300-400 m 85, 400-500 m 118, 500-600 m 109, 600 m and more 95). By type: homes 47%, shops 32%, industry 21%.

## Holding upgrades back in one place

`makeTownDevelopAtCmd`'s third argument, `upgradeBuildings`, controls level and capacity per request, so one district can be kept low while another gets denser. Tested with 26 spots in full district middles (homes 10, shops 10, industry 6) of one town of 988 buildings, development off, each spot requested once with `true` and once with `false`, with each type's target 600 above what was built at the start (**game**, one town, one run).

| 26 requests each | Building raised a level or capacity | New building | Nothing |
|---|---|---|---|
| `upgradeBuildings` true | 16 | 10 | 0 |
| `upgradeBuildings` false | 0 | 10 | 16 |

The bullets below are also **game**, one town, one run, unless marked.

- With `false`, no building gained a level or capacity. While one half of the town had only `false` requests and the other only `true`, the `false` half kept its building count, capacity and level counts.
- Upgrades land next to the requested point: 0 to 25 m away, median 2 m, none in the other half of the town. So density can be controlled almost per building.
- A raise is a level up or more capacity at the same level (level 3 buildings doubled theirs). A level up does not always add capacity: it stayed the same or, once, halved (36 to 18).
- New buildings cannot be placed that precisely, with either setting: 65 to 269 m away (median 129 m with `true`, 143 m with `false`), 3 of 20 in the other half. All were level 1.
- The wanted target held while the script re-sent it just before and after each request. Whether the game keeps it without that was not tested.
- Not tested: requests at sparse district edges, and level 4 (the town had none).
- The development switch and the custom distribution weights (`makeTownCustomDistributionWeightsCmd`) are per town, so neither can tell two districts of a town apart (**files**). Blocking a building does not stop it levelling up, according to its help text (next section, **files**).

## Historic preservation and blocking

`TOWN_BUILDING.blockedDevelopment` is set with `makeTownBuildingSetBlockedDevelopmentCmd` (the "Historic Preservation" checkbox in the building window: "Preserves the appearance of the building but it can still level up"). Whether it blocks removal is not stated (**files**).

## Removal

See the upgrades section above: 88 engine removals in a year with development on, none with it off. The trigger is engine code; built capacity above target is the one condition seen (**game**, **inferred** as the cause).

## Placing a building by script

No command creates a town building with a town and parcels (**files**), but the file of an existing one can be swapped, including for another type's. Calls and their pitfalls: [`../api/builder-proposals.md`](../api/builder-proposals.md#swapping-a-constructions-file-by-script).

After `refreshConstruction` turned one home into a shop and another into an industry building (**game**):

- Both kept a town and parcels, were in the town's building list with the new capacity type, and had no owner.
- Both were still standing, with their new type, after 30 days of the town developing by itself followed by saving and loading, and were the same after loading as before saving.
- Their cargo list was empty (`paramCargo=[]`) and they had no stocks, so they probably ask for no cargo (**inferred**). Sending the town its own cargo needs again gives them some (below). Whether a later upgrade changes a swapped building is not known.

The construction file sets a town building's type; its capacity and cargo needs come from the construction's params (`capacity`, `cargoTypes`; `townbuildingutil.lua`, **files**). The construction reports a cost of 1000 and a bulldoze cost of 100 (same file, **files**). Not known: whether the town rebuilds the lost home elsewhere.

Four level 1 homes swapped by script, two into industry and two into shops (**game**, 2026-12-30, by Daniel):

- Each kept its construction and building entity ids and stayed level 1. The new file had the home's plot size, and the capacity (3 or 4) moved unchanged from homes to the new type.
- In a save with limited money the two swaps there, sent with `ignoreErrors` true and `playerInitiated` false, left the balance unchanged. A seed is free for both a depot and a market (**game**, 2026-12-30, by Daniel).
- After `makeTownUpdateCargoNeedsCmd(town, needs, true)` with the town's own unchanged needs, each had the cargo list of its type and an empty input stock for each cargo ([`../api/builder-proposals.md`](../api/builder-proposals.md#swapping-a-constructions-file-by-script)). The ones followed longest still had them 93 days later.
- The town's own nearest building of each seed's type had the same cargo list and stocks after the needs were sent as before the swap (**game**, 2026-12-30, by Daniel).
- No cargo was seen to arrive at a swapped building: every stock read was empty.
