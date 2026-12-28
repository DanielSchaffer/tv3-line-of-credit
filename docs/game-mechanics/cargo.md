# Cargo and passengers

## What towns want (files)

`api.engine.system.townBuildingSystem.getCargoSupplyAndLimit(town, landUse)` returns, per cargo type, the supply delivered and the demand ("limit") of one land use, summed over the whole town. The scripts floor the demand and cap supply at it (`town_util.getCargoSupplyDemandsLandUse`). Homes add passengers: demand is the homes' person capacity, supply is that times twice the town's line usage, capped at 1. The size of the demand scales with `economy.townDevelopment.cargoNeedsPerTown`, a difficulty setting.

## Is delivery limited to a catchment? (unsettled)

- Each delivery is credited to the town building that received it (`stockListEntity` of the ticket-price event), so XP and supply come from deliveries to individual buildings (**files**).
- Supply and demand are only read as town-wide sums (**files**). **Demand is the whole town's:** in the 5 towns with three shop needs (107 to 282 shops) the demand summed over cargo was 0.68 to 0.70 times the summed capacity of all the town's shops, while the share of that capacity inside a catchment varied from 55% to 91% (**game**, first reading of the 2026-12-28 run; the factor will depend on the difficulty setting and on the number of needs: it was 0.53 with two needs and 0.32 to 0.37 with one). Whether the supply side counts only reached shops was **not answered**: the supply was far below the demand of the reached shops in every town (for example Bootle 157 against 717 for the whole town and about 527 for the shops in a catchment), so either reading fits.
- The per-shop figure that should show it, `getCargoDeliveredPerYear`, was 0 for every shop in every weekly reading (104 readings over two years, development on then off), including the 739 shops inside station catchments of towns with supply above 0 ([../api/cargo-industry-stocks.md](../api/cargo-industry-stocks.md)). So the run does not show whether shops outside every catchment receive cargo, how deliveries spread over the shops of one catchment, or whether distance to the station matters. No shop outside a catchment ever showed a delivery, but no shop inside one did either, so that is no evidence. Other per-shop readings exist in the files, among them the `OnCalcTicketPrice` event per delivered item and the consumption rate the shop window shows; none has been tried in game yet ([../api/cargo-industry-stocks.md](../api/cargo-industry-stocks.md), "Per-shop delivery readings").
- Coverage (**game**, 10 of 21 towns have a station that catches shops): of 1359 shops in those towns, 739 are inside at least one catchment, 599 are outside every catchment and 21 have no readable stock list. Station catchments are small: Bootle's stations 87933 and 87934 catch 1 and 2 shops, another there catches 93 of its 282 shops. Which buildings a station can serve is engine code; that only buildings in the station's catchment receive cargo is the normal TF behaviour but was not confirmed here (**inferred**).
- Level and catchment (correlation only, no delivery measured): among level-1 shops of the 10 growing towns at 100 to 400 m from the centre, 85 of 284 in a catchment (30%) went up in level in a year, against 21 of 163 outside every catchment (13%). Stations sit where the town is dense and busy, and the upgrade rate also depends on position, so this does not show that receiving cargo causes upgrades. It also shows coverage, not delivery (**game**, correlation only).

## What undelivered demand does (files)

- Shops and industry: their share of new capacity is supply over demand (0 to 1), so a type whose demand is unmet gets a smaller share of the growth than a satisfied one, and a type with no demand gets none ([growth.md](growth.md)).
- The delivery rating is the highest of the three land uses' supply/demand ratios, averaged (in rating steps) with the passenger rating; when nothing at all is delivered the growth level is the lowest and no XP is earned.
- Delivery is also rated by the on-time fraction of deliveries over the last half year ([ratings.md](ratings.md)).

Not found: any growth penalty that acts directly on a building because its own demand is unmet.

## Which cargo a town asks for (files)

- A town's needs are `TOWN.cargoNeeds`: three lists (homes, shops, industry), each of `{cargoTypeId, factor}`. A script can read them and set them with `api.cmd.makeTownUpdateCargoNeedsCmd(town, {{ids}, {ids}, {ids}}, updateTownBuildings)` (`api/tealdef/api/cmd.d.tl`).
- The base script (`game_mechanics/towns/town_growth.script.tl`) adds a need as the town levels up. A candidate must have a non-empty `category` on its `.cargo.lua` that is a key of the economy's `cargoCategories`; that entry gives `tier`, `landUses` and `townConsumptionFactor` (`economy/placementparamsutil.lua`, `getCargoCategories`). Cargo without a known category is never picked, and `fish` is skipped while no fishing grounds exist.
- The categories in `getCargoCategories` (`economy/placementparamsutil.lua`) are listed below. Tier, land use and consumption factor are as in the file; the highest tier is 2 and only `vehicles` has it (**files**). Each climate's `.eco.lua` starts from this list and removes some entries. `.eco.lua` lines for `paper`, `rubber`, `tires` and `wool` change nothing, because those are not in the list.
- Needs arrive at town level 0 (tiers 0 to 1), then more at levels 5, 7, 9 and 11 (`getDefaultTownLevels2CargoInfos`). Shop needs come at 0, 5 and 9 and industry needs at 0, 7 and 11. The tier range of the level 9 and level 11 entries is 0 to 2, the others 0 to 1.
- The tier is only used by the economy and the town scripts (XP per delivered item, the tier range of a need). The cargo's own `.cargo.lua` has no tier (only `category`), and no UI text or script in the base game's GUI uses a tier (**files**; searched `gui.zip`, `strings` and the cargo files).

| Category | Tier | Land use | Consumption factor | Dropped in |
|---|---|---|---|---|
| fish | 0 | shops | 1 | dry |
| meat | 0 | shops | 1 | – |
| vegetables | 0 | shops | 1 | subarctic |
| beverages | 1 | shops | 0.5 | tropic |
| books | 1 | shops | 0.5 | temperate, dry, tropic |
| clothes | 1 | shops | 0.5 | – |
| tinned_food | 1 | shops | 0.5 | – |
| bricks | 0 | industry | 1 | subarctic, tropic |
| cement | 0 | industry | 1 | temperate, dry, tropic |
| fuel | 0 | industry | 1 | – |
| planks | 0 | industry | 1 | – |
| furniture | 1 | industry | 0.5 | – |
| machines | 1 | industry | 0.5 | – |
| tools | 1 | industry | 0.5 | – |
| vehicles | 2 | industry | 0.25 | – |
| chemicals | 1 | none | 0.5 | – |
| clay, coal, crude_oil, dyes | none | none | none | clay: subarctic, tropic |

Chemicals has a tier and a factor but no `landUses`, so towns never ask for it. The last row has no tier, so a delivery of those cargo to a town building earns no town XP (the XP handler needs a category with a tier); chemicals would earn tier 1 XP.
- A building's stocks follow the needs. `townbuildingutil.lua` builds one `INPUT_STOCK` plus one consuming rule per entry of `params.cargoTypes`, so a shop only has a stock for a cargo that is in its town's needs for that land use (**files**). That a cargo outside the needs is refused at a shop's station is **inferred**.
- Everything delivered counts through the needs: supply and demand come from `getCargoSupplyAndLimit` per cargo, and the land-use delivery rating is the sum of supply over the sum of demand across all of that land use's cargo types (`town_util.getRatingDeliveriesCargoLandUse`). Adding a need for a cargo that is never delivered lowers that ratio (**files**).
- XP per delivered item needs the cargo's category: the `OnCalcTicketPrice` handler in `town_growth.script.tl` adds `expPerCargoItemToTown` at the category's `tier` only when `getCategory` finds one. A delivery to a town building also sets the town's `cargoDelivered` flag, which gates new needs. A cargo without a category earns no XP (**files**).
- `OnCalcTicketPrice` (`TransportVehicleSystem`) is a script event with one entry per delivered item: `simEntity` (read `SIM_CARGO.cargoType`) and `stockListEntity`. `TOWN_BUILDING` on that entity gives the town; an `INDUSTRY` component means the receiver is an industry (**files**; the base scripts `towns.script.tl` and `town_growth.script.tl` subscribe to it).
- Per-town reads: `api.engine.util.town.getTownDeliveriesStats(town, intervalMs, perLine, perCargoType)` and `getTownStockCargo(town)` (cargo type to `{stock, capacity}`) (`api/tealdef/api/engine/util.d.tl`). Whether they report only needs or everything delivered is **unclear**.

## How a town's industrial needs are picked (files, seen in game, simulated)

Source: `addCargo` in `game_mechanics/towns/town_growth.script.tl`, checked against one in-game snapshot (see "Seen in game").

**The rule (files).**
- The script adds a need when the town levels up (`OnLevelUp`), and only if the town has had a cargo delivery to one of its buildings (`cargoDelivered`, set by the `OnCalcTicketPrice` handler for any delivered item whose stock entity is a town building). Passengers arriving, the `AddExperiencePercentage` event and the (zero) per-tick growth all give town XP and levels but never set that flag. A town can therefore reach any level without getting a need from the script. Towns start at level 1, or 2 to 4 when their initial home capacity is over 100, 150 or 200.
- At each level-up it walks `townLevels2CargoInfos` from level 0 up to the town's level. For every entry it counts how many needs of that land use are required so far, and if the town has fewer it adds one. A town that was not eligible earlier (no delivery yet) catches up at its next level-up.
- Industry entries: one at level 0 (tiers 0 to 1), one at level 7 (tiers 0 to 1), one at level 11 (tiers 0 to 2). So a town has 1 industrial need, then 2 from level 7, then 3 from level 11, and no more after that. (The shop entries are at 0, 5 and 9.)
- Candidates are every cargo whose category is in the climate's `cargoCategories`, serves the land use and is not already a need of the town. Each gets `weight = tierWeight * (M + 1 - n)`. `tierWeight` is 1 inside the entry's tier range and 0.01 outside it. `n` is the number of towns that already ask for that cargo (this land use) and `M` is the largest such number for any cargo. The script takes the candidate with the highest weight (`pickBiggest`). The commented-out weighted random pick is not used.
- There is no random draw and the map seed is not read. The pick depends on what the other towns have and on the order in which towns level up. The counts are taken once at the start of the script's update, so towns that level up in the same update see the same counts.
- Ties are broken by `table.sort` over the candidates in `pairs` order of `cargoTypeRep.getAll()`, which the files do not show (**unsettled**).
- A cargo held by fewer towns weighs more, so the picks spread evenly: each town takes one of the cargo least held by other towns so far.
- Out-of-range tiers are only picked when no in-range candidate is left, so vehicles (tier 2) can only be a third industrial need.

**Seen in game (one temperate save, 16 towns, a snapshot of the needs; town levels were not logged).**
- Every town has exactly one tier 0 industrial need, and it is listed first (bricks 6, planks 5, fuel 5 towns). The 6 towns with a single need all have a tier 0 one.
- 10 towns have three needs, 6 have one, none has two. The other two needs are tier 1 or vehicles (vehicles 6, machines 5, furniture 5, tools 4), and vehicles only appear as the third. No town lacks an industrial need.
- Of the 120 town pairs, 5 share all their industrial needs, 57 some and 58 none.
- Shop needs show the same shape: the first need is always a tier 0 cargo.
- Levels were logged in a second pass. The 10 towns with three industrial needs are at levels 15 to 20. The 6 towns with only the tier 0 need are at levels 4, 5, 6, 14, 15 and 16, and no town is at 7 to 10. The towns at 14, 15 and 16 also have a single shop need, so they received nothing at any later step. The towns at 5 and 6 have two shop needs, as the level-5 shop entry gives.
- This fits the script: every town has one tier 0 need per land use from the start, and further needs only come on a level-up after a cargo delivery. The three high-level towns with nothing more were never delivered cargo to (**seen in game**, the player's own account for the same save; the log itself does not show deliveries), so they levelled on other XP such as passengers (**inferred**). Towns at 4 to 6 with one industrial need are as the rule says (the second comes at 7).
- What this does not show: other climates, other maps, how towns got there over time, and whether the first needs exist from map creation. It is one snapshot.

**The first need is tier 0: the files do not explain it.** The rule above, read as written, lets a first need be tier 1 as well as tier 0 (the level-0 entry allows tiers 0 to 1, and a cargo held by no town weighs most). With 3 of 6 candidates in tier 0 and 16 of 16 towns tier 0, that is not chance. Neither the scripts nor the type declarations show how: no code gives a town needs at map creation, and `minTier` and `maxTier` are plain integers. The likeliest reading (**inferred**) is that the engine gives every town a tier 0 need per land use when it is created, which also means the level-0 entry finds its need already there. Other possibilities (**unsettled**): the engine gives new towns a first tier 0 need itself, or the engine applies the level-0 entry's tier range differently from the script's reading. The levels (above) show the first need exists before any level-up with a delivery, as it does at level 4. The second and third needs match the rule: all tier 1 or vehicles, balanced between the cargo, and vehicles only as a third. Because the tier 0 cargo are already held by about a third of the towns each, the tier 1 cargo weigh more at the second pick, which also explains why the second need is tier 1.

**Removal, swaps, settings (files).** The script only ever adds. `makeTownUpdateCargoNeedsCmd` is used nowhere else in the base scripts (a mission task patches needs in missions), so the base game removes or swaps no need. The picking code reads no difficulty or player setting. `cargoNeedsPerTown` scales demand, not the choice of cargo.

**Industrial categories left per climate (files).** Taken from the `cargoCategories` each `.eco.lua` leaves in place; each has a base cargo with that `category`.

| Climate | Tier 0 | Tier 1 | Tier 2 | Count |
|---|---|---|---|---|
| temperate | bricks, fuel, planks | furniture, machines, tools | vehicles | 7 |
| dry | bricks, fuel, planks | furniture, machines, tools | vehicles | 7 |
| subarctic | cement, fuel, planks | furniture, machines, tools | vehicles | 7 |
| tropic | fuel, planks | furniture, machines, tools | vehicles | 6 |

Temperate and dry drop cement; subarctic drops bricks; tropic drops both. (`subarctic.eco.lua` has the typo `cargoCategories.vegetables = nin`, which still gives nil, so vegetables are removed there.)

**How alike towns are (simulated, inferred).** The picking rule was run outside the game, with the first need limited to tier 0 as seen in game: 30 towns, levelling in random order, ties broken at random, counts updated after each pick. A fixed tie order and a different number of towns change the figures by a few points. As a check, 16 towns with 10 at three needs and 6 at one give about 5 pairs sharing all, 60 some and 55 none, close to the 5 / 57 / 58 seen. Temperate, dry and subarctic come out the same (3 tier 0, 3 tier 1, vehicles).

These odds hold only for towns that receive cargo: a town that is never delivered cargo keeps its first tier 0 need per land use at any level. Chance a town asks for a given category:

| Climate | Level 2 to 6 (1 need) | Level 7 to 10 (2 needs) | Level 11+ (3 needs) |
|---|---|---|---|
| temperate, dry, subarctic | 0.33 each tier 0 cargo | 0.33 each of the 6 cargo of tiers 0 and 1 | 0.43 each of 7 |
| tropic | 0.50 each tier 0 cargo | 0.50 each tier 0 cargo, 0.33 each tier 1 cargo | 0.50 each of 6 |

(Level 7 to 10 in tropic: tier 0 is 0.50 from the first need; tier 1 cargo come with the second need.)

Chance two towns on one map share all, some or none of their industrial needs:

| Climate | Level | all | some | none |
|---|---|---|---|---|
| temperate, dry, subarctic | 2 to 6 | 0.31 | – | 0.69 |
| | 7 to 10 | 0.10 | 0.43 | 0.48 |
| | 11+ | 0.03 | 0.83 | 0.14 |
| tropic | 2 to 6 | 0.48 | – | 0.52 |
| | 7 to 10 | 0.15 | 0.49 | 0.36 |
| | 11+ | 0.07 | 0.83 | 0.09 |

Towns differ in what they ask for, and the differences are small at the lowest level (one of three tier 0 cargo). At the highest level most pairs share some but not all needs. Each cargo ends up wanted by about the same share of towns.

**Not settled by the files.**
- Why the first need is tier 0, and where it comes from (the files show no code that gives it; in game every town has one).
- The tie-break order, so which of equal cargo a given town gets is unknown.
- Stale reads: inside one level-up, `town.cargoNeeds` is read once and each command is sent without being applied between entries. When several entries fire at once, every command is built from the same snapshot, so a later one may overwrite an earlier one (**inferred**, depends on when the engine applies commands).
- `minTier` is missing in the level-0 commercial entry; the script compares against it, so the engine must default it to 0 (**inferred**).

**Smallest in-game test.** Log each town's level together with its `cargoNeeds` (read via `api.engine.getComponent(town, api.type.ComponentType.TOWN).cargoNeeds`) on a new map: once right after it loads, once after each town's first cargo delivery and again after each of its level-ups. That confirms the needs exist from the start, shows the first pick, and shows what happens at levels 7 and 11, including whether a town without cargo deliveries gets nothing.
