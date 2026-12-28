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
