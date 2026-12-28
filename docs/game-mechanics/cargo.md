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
