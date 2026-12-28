# Cargo and passengers

## What towns want (files)

`api.engine.system.townBuildingSystem.getCargoSupplyAndLimit(town, landUse)` returns, per cargo type, the supply delivered and the demand ("limit") of one land use, summed over the whole town. The scripts floor the demand and cap supply at it (`town_util.getCargoSupplyDemandsLandUse`). Homes add passengers: demand is the homes' person capacity, supply is that times twice the town's line usage, capped at 1. The size of the demand scales with `economy.townDevelopment.cargoNeedsPerTown`, a difficulty setting.

## Is delivery limited to a catchment? (unsettled)

- Each delivery is credited to the town building that received it (`stockListEntity` of the ticket-price event), so XP and supply come from deliveries to individual buildings (**files**).
- Supply and demand are only read as town-wide sums, so the scripts treat the town as one pool (**files**).
- Which buildings a station can serve is engine code. That only buildings in the station's catchment receive cargo is the normal TF behaviour but was not confirmed here (**inferred**; open question 3 in the [index](README.md)).

## What undelivered demand does (files)

- Shops and industry: their share of new capacity is supply over demand (0 to 1), so a type whose demand is unmet gets a smaller share of the growth than a satisfied one, and a type with no demand gets none ([growth.md](growth.md)).
- The delivery rating is the highest of the three land uses' supply/demand ratios, averaged (in rating steps) with the passenger rating; when nothing at all is delivered the growth level is the lowest and no XP is earned.
- Delivery is also rated by the on-time fraction of deliveries over the last half year ([ratings.md](ratings.md)).

Not found: any growth penalty that acts directly on a building because its own demand is unmet.

## Which cargo a town asks for (files)

- A town's needs are `TOWN.cargoNeeds`: three lists (homes, shops, industry), each of `{cargoTypeId, factor}`. A script can read them and set them with `api.cmd.makeTownUpdateCargoNeedsCmd(town, {{ids}, {ids}, {ids}}, updateTownBuildings)` (`api/tealdef/api/cmd.d.tl`).
- The base script (`game_mechanics/towns/town_growth.script.tl`) adds a need as the town levels up. A candidate must have a non-empty `category` on its `.cargo.lua` that is a key of the economy's `cargoCategories`; that entry gives `tier`, `landUses` and `townConsumptionFactor` (`economy/placementparamsutil.lua`, `getCargoCategories`). Cargo without a known category is never picked, and `fish` is skipped while no fishing grounds exist.
- Industry-district (land use 3) categories: bricks, cement, fuel, planks (tier 0); furniture, machines, tools (tier 1); vehicles (tier 2). Shop-district: fish, meat, vegetables (tier 0); beverages, books, clothes, tinned_food (tier 1). Coal, clay, crude_oil, dyes, chemicals and the like have no `landUses`, so towns never ask for them. Each climate's `.eco.lua` removes some categories (for example `temperate` drops cement, books, paper, rubber, tires). The first lists arrive at town level 0 (tier up to 1), more at levels 5, 7, 9 and 11 (`getDefaultTownLevels2CargoInfos`).
- A building's stocks follow the needs. `townbuildingutil.lua` builds one `INPUT_STOCK` plus one consuming rule per entry of `params.cargoTypes`, so a shop only has a stock for a cargo that is in its town's needs for that land use (**files**). That a cargo outside the needs is refused at a shop's station is **inferred**.
- Everything delivered counts through the needs: supply and demand come from `getCargoSupplyAndLimit` per cargo, and the land-use delivery rating is the sum of supply over the sum of demand across all of that land use's cargo types (`town_util.getRatingDeliveriesCargoLandUse`). Adding a need for a cargo that is never delivered lowers that ratio (**files**).
- XP per delivered item needs the cargo's category: the `OnCalcTicketPrice` handler in `town_growth.script.tl` adds `expPerCargoItemToTown` at the category's `tier` only when `getCategory` finds one. A delivery to a town building also sets the town's `cargoDelivered` flag, which gates new needs. A cargo without a category earns no XP (**files**).
- `OnCalcTicketPrice` (`TransportVehicleSystem`) is a script event with one entry per delivered item: `simEntity` (read `SIM_CARGO.cargoType`) and `stockListEntity`. `TOWN_BUILDING` on that entity gives the town; an `INDUSTRY` component means the receiver is an industry (**files**; the base scripts `towns.script.tl` and `town_growth.script.tl` subscribe to it).
- Per-town reads: `api.engine.util.town.getTownDeliveriesStats(town, intervalMs, perLine, perCargoType)` and `getTownStockCargo(town)` (cargo type to `{stock, capacity}`) (`api/tealdef/api/engine/util.d.tl`). Whether they report only needs or everything delivered is **unclear**.

## How a town's industrial needs are picked (files, simulated)

Source: `addCargo` in `game_mechanics/towns/town_growth.script.tl`. Nothing here was tested in game.

**The rule (files).**
- Each need is added when the town levels up (`OnLevelUp`), never at map creation by this script, and only if the town has had a delivery to one of its buildings (`cargoDelivered`). Towns start at level 1, or 2 to 4 when their initial home capacity is over 100, 150 or 200. The level-0 needs therefore arrive at the first level-up, not at the start.
- At each level-up the script walks `townLevels2CargoInfos` from level 0 up to the town's level. For every entry it counts how many needs of that land use are required so far, and if the town has fewer it adds one. A town that was not eligible earlier (no delivery yet) catches up at its next level-up.
- Industry entries: one at level 0 (tiers 0 to 1), one at level 7 (tiers 0 to 1), one at level 11 (tiers 0 to 2). So a town has 1 industrial need from its first level-up, 2 from level 7, 3 from level 11, and no more after that. It can have none only while it has had no delivery or has not levelled up yet. (The shop entries are at 0, 5 and 9.)
- Candidates are every cargo whose category is in the climate's `cargoCategories`, serves the land use and is not already a need of the town. Each gets `weight = tierWeight * (M + 1 - n)`. `tierWeight` is 1 inside the entry's tier range and 0.01 outside it. `n` is the number of towns that already ask for that cargo (this land use) and `M` is the largest such number for any cargo. The script takes the candidate with the highest weight (`pickBiggest`). The commented-out weighted random pick is not used.
- Nothing is random. The map seed is not read. The pick depends on what the other towns have and on the order in which towns level up. The counts are taken once at the start of the script's update, so towns that level up in the same update see the same counts.
- Ties are broken by `table.sort` over the candidates in `pairs` order of `cargoTypeRep.getAll()`, which the files do not show (**unsettled**). Ties are the normal case: for the first town on a map every in-range candidate has the same weight.
- Out-of-range tiers are only picked when no in-range candidate is left. Because tier 2 (vehicles) is out of range for the first two picks, vehicles can only be a town's third industrial need, unless the town has run out of tier 0 to 1 cargo (it cannot: at most 2 are taken of at least 6).
- Because a cargo held by fewer towns weighs more, the picks spread evenly: each town takes one of the cargo least held by other towns so far.

**Removal, swaps, settings (files).** The script only ever adds. `makeTownUpdateCargoNeedsCmd` is used nowhere else in the base scripts, so no need is removed or swapped. The picking code reads no difficulty or player setting. `cargoNeedsPerTown` scales demand, not the choice of cargo.

**Industrial categories left per climate (files).** Taken from the `cargoCategories` each `.eco.lua` leaves in place; each of these has a base cargo with that `category`.

| Climate | Tier 0 | Tier 1 | Tier 2 | Count |
|---|---|---|---|---|
| temperate | bricks, fuel, planks | furniture, machines, tools | vehicles | 7 |
| dry | bricks, fuel, planks | furniture, machines, tools | vehicles | 7 |
| subarctic | cement, fuel, planks | furniture, machines, tools | vehicles | 7 |
| tropic | fuel, planks | furniture, machines, tools | vehicles | 6 |

(temperate and dry drop cement; subarctic drops bricks; tropic drops both. `subarctic.eco.lua` has the typo `cargoCategories.vegetables = nin`, which still gives nil, so vegetables are removed there.)

**How alike towns are (simulated, inferred).** The rule above was run outside the game: towns reach each level-up in random order, ties are broken at random, and counts are updated after every pick. Other tie rules, 10 instead of 30 towns, and towns levelling at different times gave the same picture to within a few points; a fixed tie order tilts the first pick toward the first cargo in the list (up to 0.22 against 0.12 for 10 towns).

- Chance a town asks for a given category: stages 1 and 2 (levels 2 to 6 and 7 to 10) choose from the tier 0 to 1 cargo, stage 3 (level 11 and up) from all of them. The values are even across categories.

| Climate | Level 2 to 6 (1 need) | Level 7 to 10 (2 needs) | Level 11+ (3 needs) |
|---|---|---|---|
| temperate, dry, subarctic | 0.17 each of 6; vehicles 0 | 0.33 each of 6; vehicles 0 | 0.43 each of 7 |
| tropic | 0.20 each of 5; vehicles 0 | 0.40 each of 5; vehicles 0 | 0.50 each of 6 |

- Chance two towns on one map share all, some or none of their industrial needs (30 towns; with 10 towns "all" is a little lower and "none" a little higher at level 2 to 6, for example 0.09 and 0.91 for temperate):

| Climate | Level | all | some | none |
|---|---|---|---|---|
| temperate, dry, subarctic | 2 to 6 | 0.14 | – | 0.86 |
| | 7 to 10 | 0.06 | 0.51 | 0.43 |
| | 11+ | 0.02 | 0.85 | 0.13 |
| tropic | 2 to 6 | 0.17 | – | 0.83 |
| | 7 to 10 | 0.09 | 0.59 | 0.33 |
| | 11+ | 0.04 | 0.90 | 0.06 |

So towns on one map differ a lot at low level (most pairs share nothing) and overlap on at least one cargo at the highest level. The spread keeps each cargo wanted by about the same share of towns.

**Not settled by the files.**
- The tie-break order (above), so which of the equal cargo a given town gets is unknown.
- Whether the engine already gives towns needs when a map is generated or a town is founded (`cargoNeeds` of a new town).
- Stale reads: inside one level-up, `town.cargoNeeds` is read once and the commands are sent without being applied between entries. At the first level-up the commercial and industrial entries both fire from the same snapshot, so the second command may overwrite the first (**inferred**, depends on when the engine applies commands). The lost need would then arrive at the next level-up, through the catch-up count.
- `minTier` is missing in the level-0 commercial entry; the script compares against it, so the engine must default it to 0 (**inferred**).
- Whether the game builds `townLevels2CargoInfos` as in the `.eco.lua` files for every economy (a mod could replace it).

**Smallest in-game test.** Start a temperate map with several towns, deliver any cargo to a few of them, and read each town's `cargoNeeds` (from a script, via `api.engine.getComponent(town, api.type.ComponentType.TOWN).cargoNeeds`) before and after each town's first level-up. That shows the initial needs, the stale-snapshot question and the tie-break. Repeat on a copy of the same map to confirm the picks repeat.
