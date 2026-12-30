# Cargo types, vehicles, warehouses, industries and stocks

What the shipped files and test runs show about adding cargo and about stock-based constructions. Tags: **game** (tested in game), **files** (read from `base/content/*.zip`, `api/tealdef/`) or **inferred**. Town-side behaviour is in [../game-mechanics/cargo.md](../game-mechanics/cargo.md).

## Cargo types

- A cargo type is a `*.cargo.lua` resource (`cargos/<name>/<name>.cargo.lua`). Fields: `name`, `weightFactor`, `order`, `icon`, `cargoClasses`, `category`, `categoryList.categories` (the `.eco` economies it exists in), `scriptRef` (price function and parameters from `economy/cargotype.script`), `color`, `loadSpeedFactor`, `timeToDeliverInSeconds`. Example: coal has `cargoClasses = { "UNIVERSAL", "BULK" }`, tools `{ "UNIVERSAL", "GOODS" }`. **files**
- Cargo classes are `*.cargoclass.lua` resources with a `tag`: `UNIVERSAL`, `BULK`, `FLATBED`, `GOODS`, `LIQUID`, `PASSENGERS`. **files**
- Resources are found by file ending, not folder ([mod-packaging.md](mod-packaging.md)), so a mod can ship its own `.cargo.lua`. That the engine loads a mod's cargo types into `api.res.cargoTypeRep` like the base ones is **inferred**: the base game and the mission mods use the same mechanism, and the town script iterates `cargoTypeRep.getAll()` without a base-only filter. No shipped mod adds a cargo type.
- `category` is separate from `cargoClasses`. A cargo with no `category` ("") is not offered to towns and gives no town XP ([cargo.md](../game-mechanics/cargo.md)).

## What decides which vehicles and stores take a cargo

- Vehicles: each cargo slot of a vehicle model carries a `cargoTypeSet` with `cargoClassesIncluded`, `cargoClassesExcluded`, `cargoTypesIncluded`, `cargoTypesExcluded`. Example: a box truck (`ford_aa_box.mdl`) has `cargoClassesIncluded = { "GOODS" }` with empty type lists; the passenger wagon has `{ "PASSENGERS" }`. **files**
- So a new cargo that lists `UNIVERSAL` plus `GOODS` or `BULK` is carried by every existing vehicle whose set includes that class, with no vehicle change. A vehicle that lists classes only matches by class. **inferred** from the sets above; the matching rule itself is engine code.
- Warehouses: `warehouses/warehouse.script.lua` builds `STORAGE_STOCK` entries from classes: one `UNIVERSAL` stock with `cargoTypesExcluded = { passengers }`, plus one stock per specialised module with its own class and `mixedTypes = false`. A warehouse module therefore takes any cargo whose classes include the module's class. **files**
- `api.engine.util.stock.hasAnyCompatibleStock(entities, cargoTypeId, load)` tests whether any of the given entities has a stock that can load or unload the cargo type. How stations pair with stocks is engine code. **files**

## Industries and stock lists

- An industry construction is a `.con.lua` with `isIndustry = true`, a `placementTag`, a `menuCategory` of `industries` and a `stockListConfig`: `stocks` (`INPUT_STOCK` / `OUTPUT_STOCK` with `cargoType` and `capacity`) and `rules` (`input` matrix, `output` map cargo to amount, `capacity` as the cycle size). Example: `steel_mill.con.lua` consumes iron ore and coal and outputs steel and sheet metal. **files**
- The same data feeds `industryutil.lua`, whose `createTemplateFn` builds the stocks and rules and lets construction params override them: `params.stocks`, `params.input`, `params.output`, `params.capacity`, `params.inputEnabled`, `params.ruleCapacityMultiplier`, plus `industrialCapacity` or `commercialCapacity` for workers or customers. **files**
- Runtime components: `INDUSTRY` (`stockList`, `level`, `closureTimeStamp`), `STOCK_LIST` (`stocks`, `rules`, `ruleDatas` with apply history, `modifiers.productivity`). **files**
- What a script can change on a running industry: `api.cmd.makeStockListSetModifiersCmd(industry, {productivity = x})`; `makeStockListSetStocksCargoTypeCmd` (cargo type of given stocks); `makeStockListDiscardCargoCmd`; `makeIndustrySetManualDevelopmentCmd(industry, true)` (stops automatic level development); `makeCreateIndustryExtendProposalCmd`. **files**
- Rule or recipe change after build: params with `postConstructionModifiable = true` (for example `inputEnabled`) are the only ones the GUI offers after placing. For others the base script `industries.script.tl` replaces the construction: a `SimpleProposal` with `constructionsToAdd` (same file name, same `transf`, copied params), `constructionsToRemove` and `old2new`, sent with `makeWorldBuildProposalCmd` (used to change `yearAppearance`). That route changes recipe and stock sizes through params, but rebuilds the construction. **files**
- Setting a stock's amount from a script exists only as `api.cmd.Debug.makeStockSetCargoAmountCmd`, named in the declarations as a debug command; availability in a normal game is **unclear**.
- Reading a stock: `getStockCount(stockList, stockId)` and `getStockCountForCargoType(stockList, stockId, cargoType)` (declared on `SimEntityAtStockSystem` in `engine/system.d.tl`); yearly flows via `api.engine.util.stock.getCargoDeliveredPerYear`, `getCargoProducedPerYear`, `getCargoConsumedPerYear` per cargo type. **files**
- Industry level development is automatic by default (productivity and level follow how well the stocks are served) and is the engine's. Industries in the base game are spawned by `industries.script.tl` through `makeIndustrySpawnCmd(placementTags)`. Whether a player can place a construction that has `isIndustry` from the build menu in a normal game is **unclear**: the field only appears in the declarations and the build-menu code.

## Town building stocks

- Town buildings are `TOWN_BUILDING` entities with `stockList`, `level`, `construction`, `personCapacity` (type 0/1/2 = homes/shops/industry). Their `INPUT_STOCK` and consuming rule per cargo come from the town's needs ([cargo.md](../game-mechanics/cargo.md)). **files**
- `TOWN_BUILDING.stockList` is the town building entity itself, and it is the `stockListEntity` of `OnCalcTicketPrice` (that entity carries `TOWN_BUILDING`). `construction` is a separate entity. **game**: for all 26 shops of Bedale logged in full, `stockList` equalled the building id; another mod in the same run saw a different `construction` id for every one of its 110 deliveries to town buildings.
- Some town buildings have no stock list: `stockList` is `-1` and the building has no `STOCK_LIST`. The stock calls throw `std::exception` on such an entity (assertion `GetComponentDataIndex`, component type index 10 missing; **game**: a level-2 shop of Bedale, entity 80750), so check `getComponent(e, STOCK_LIST) ~= nil` first. **game**: 21 of 1359 shops in ten towns, 3 of 222 in Bedale.
- Each rule takes one cargo. Its stock holds `ceil(capacity / 4) × need factor`, rounded up, and its yearly maximum is `1.2 × ceil(capacity / 4) × need factor`, where `capacity` is the building's person capacity and the need factor is the second value of the cargo's entry in the construction's `cargoTypes` parameter, 1 if absent (`buildings/townbuildingutil.lua`). **files**; that this is the factor of the town's need (`TOWN.cargoNeeds`) is **inferred**: no base script sets the parameter.
- The town building window's "Consumption Rating" is, per input cargo, the sum of `consumeFrequency` over that cargo's input stocks divided by the sum of `rule.capacity × rule.consumptionFactor × input` over the rules, shown as a whole percent with no thresholds or clamping (`gui/entity_window/town_building/town_building.tl`, `InputCargoRatingWidget`). In the base scripts `consumeFrequency` is read only under `gui/`. One mission task (`mission/tasks/transport_cargo/empty_stocks.tl`) calls a helper there that reads it, and uses only the stored count. **files**

### Per-shop delivery readings (game: one town, 16 weekly readings)

What a script can read for one shop, read on the building entity in Bedale over 16 readings 7 game days apart: 222 shops, 79 inside the cargo catchment of a station, one shop cargo delivered (vegetables, one line). Figures are for the last reading unless a range is given.

| Reading | Shops non-zero, inside / outside catchment | What it shows |
|---|---|---|
| `STOCK_LIST.stockDatas[i].consumeFrequency`, summed over the input stocks | 50 to 51 of 79 / 0 of 140 | The shop's consumption rate in items per year: summed over the town's shops it equals the town's supply from `getCargoSupplyAndLimit` in every reading, and `getCargoConsumedPerYear` gives about the same figure. It stayed on for 15 weeks at shops that got no delivery in that time and the town total did not rise when 16 items arrived between two readings (one more shop started consuming at the 15th reading), so it shows that a shop is being supplied, not when its last item came. No shop went from non-zero to 0 during the run, so how long it lasts after deliveries stop is **not measured**. The shop window's "Consumption Rating" is this figure over the rules' maximum (above). |
| `api.engine.util.stock.getCargoConsumedPerYear(e, cargo)`, summed over input cargo | 50 to 51 of 79 / 0 of 140 | Items consumed per year; the same shops as `consumeFrequency`, the town sum within 9 items of it (132 to 147). |
| `STOCK_LIST.ruleDatas[i].applyHistory`, entries summed | 50 to 51 of 79 / 0 of 140 | The same shops; the count follows `consumeFrequency` (for example 8 entries at 7.2 a year, 2 at 1.2). |
| `OnCalcTicketPrice`, items counted per `stockListEntity` by a mod game script | 35 of 79 / 0 of 143 (37 items in 15 weeks) | Every item delivered to that building, as it happens. A mod script that subscribes from `update` receives it, and each item once: Bedale's items rose by 16 between two readings, as did the town's `getTownDeliveriesStats` total. Deliveries come in bursts (three in 15 weeks here), and a shop that consumes a few items a year may get none for months, so a count over a short window misses supplied shops. Needs the script's own saved count. |
| `api.engine.system.simEntityAtStockSystem.getStockCount(e, stockId)`, `stockId` 0-based, summed | 32 to 37 of 79 / 0 of 140 | Items in the stock now. Summed over the shops it equals the town's `getTownStockCargo` stock for that cargo in every reading. Many supplied shops stand at 0 between deliveries. |
| `getCargoDeliveredPerYear(e)`, `getCargoTypeDeliveredPerYear(e, cargo)` | 0 / 0 | Always 0 for shops, here and in an earlier two-year run of six towns (78,027 shop readings). The base game uses the first only to tell whether an industry is connected (`industry_util.isIndustryConnected`, **files**). |
| `api.engine.util.cargo.getCargoQualityDataForStock(e, stockId).countTotal` | 0 / 0 | Always 0 for shops. |
| `STOCK_LIST.thrownAwayCargo` | – | Not readable on a shop. |

The 3 shops without a stock list are counted in the event row only, hence 143 outside.

Town-wide: `api.engine.util.town.getTownDeliveriesStats(town, intervalMs, perLine, perCargoType)` gives `{late, total}` deliveries per line and per cargo type, keyed `-1` for "all" (the delivery-time rating reads `[-1][-1]` over half a year, **files**); `total` counts delivered items (**game**, above). `getTownStockCargo(town)` gives `{stock, capacity}` per cargo type of every land use; its stock is the sum of the buildings' stock counts (**game**, above). `getCargoSupplyAndLimit` returns a third integer per cargo type besides supply and limit: in Bedale it was 219 for every shop cargo in every reading, the number of its shops that have a stock list (**game**, one town; that it means this in general is **inferred**).

- Finding buildings near a point: `api.engine.util.octree.findEntitiesInCircle(Vec2f, radius, componentType)` ([towns.md](towns.md)).

### Industry readings (game: one town, one cargo, 8 weekly readings over 7 weeks)

Read in Bootle (230 industry buildings, bricks the only industry cargo, a rail station and a truck station with working freight lines, bus stops). Limits: one town, one cargo, 7 weeks. What this means for supply: [cargo.md](../game-mechanics/cargo.md) ("Which industry gets cargo").

- `api.engine.system.catchmentAreaSystem.getStationCatchables(station, true)` gives what is in a station's **cargo** catchment, `(station, false)` the **passenger** catchment. A building is "in a freight catchment" when a station with a working freight line lists it under `true`. **game**
- The same readings as for shops work on industry buildings: `STOCK_LIST.stockDatas[i].consumeFrequency` (above 0 for 126 of the 128 buildings in a served catchment, and it stays above 0 for at least 7 weeks without a delivery), `getStockCount` (held stock, 99 to 108 buildings) and the `OnCalcTicketPrice` event counted per `stockListEntity` (26 buildings received an item). **game**
- `getStationCatchables` for a bus stop lists industry too, but none of that industry (0 of 73) consumed or received anything. Being in a cargo catchment is not enough; the station needs a working line that carries the cargo. **game**
- Cost per call (**game**): stock, catchments and lines for 512 industry buildings and shops 59.9 ms the first time and 7.5 to 22.1 ms after; 27 stations with lines and catchments 56 to 69 ms; all 6398 buildings on the map 41.5 to 66.1 ms. Keep and refresh such reads rarely (about once a game week per town).

## Removing a mod from a save

- `mod.json` has `severityAdd` and `severityRemove` (`None`, `Warning`, `Critical`); when unset, removing defaults to `Warning` ([mod-packaging.md](mod-packaging.md)). **files** (wiki-sourced there).
- Nothing in the shipped scripts handles a cargo type, cargo-bearing stock or construction whose resource is gone. What the engine does with such a save is **unclear**. The placeholder resources in `placeholders.zip` (`missing_road_vehicle.mdl` and the other `missing_*` models, `generic.script.lua`) show the engine substitutes a placeholder for a missing vehicle model, with an empty `cargoClassesIncluded`; nothing similar was found for cargo types or constructions.
