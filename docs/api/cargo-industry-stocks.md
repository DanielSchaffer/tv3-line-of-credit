# Cargo types, vehicles, warehouses, industries and stocks

What the shipped files show about adding cargo and about stock-based constructions. Nothing here was run in game. Tags: **files** (read from `base/content/*.zip`, `api/tealdef/`) or **inferred**. Town-side behaviour is in [../game-mechanics/cargo.md](../game-mechanics/cargo.md).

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
- The shop window (`gui/entity_window/town_building/town_building.tl`) reads `STOCK_LIST` and `PERSON_CAPACITY` on the town building entity itself, not on `TOWN_BUILDING.stockList` (**files**). For one shop the building had no `STOCK_LIST`: `api.engine.util.stock.getCargoDeliveredPerYear(entity)` on it threw `std::exception` (assertion `GetComponentDataIndex`, component type index 10 missing; **game**: a level-2 shop of Bedale, entity 80750). The stock calls throw on an entity without the component, so check `getComponent(e, STOCK_LIST) ~= nil` first. In the 2026-12-28 run, 21 of 1359 shops in the ten towns with stations had no `STOCK_LIST` on `TOWN_BUILDING.stockList`. Whether `stockList` and the building are the same entity is **unclear**.
- `getCargoDeliveredPerYear(TOWN_BUILDING.stockList)` and `getCargoTypeDeliveredPerYear` for the town's shop cargo returned 0 for every shop in every reading (78,027 shop readings, 104 weekly readings over two years, 739 to 753 shops inside station catchments), in six towns whose `getCargoSupplyAndLimit` supply for their first shop cargo was above 0 the whole time (**game**). So they show no delivery to a shop. The base game uses `getCargoDeliveredPerYear` only to tell whether an industry is connected (`industry_util.isIndustryConnected`), and `getCargoTypeDeliveredPerYear` for the stock "tendency" of any stock list (`cargo_util.calculateStockConfigs`). Why they stay 0 for shops is **unclear**: the files do not show whether they count only some deliveries, or need the building entity instead of `stockList`.

### Per-shop delivery readings (files, not yet tested in game)

What a script can read for one shop. None of these has been seen to give a non-zero value for a shop.

| Reading | Where the base game uses it | What it should show |
|---|---|---|
| `OnCalcTicketPrice` (`TransportVehicleSystem`), one entry per delivered item, `stockListEntity` = the receiving stock list | `town_growth.script.tl` reads `TOWN_BUILDING` on `stockListEntity` to credit the town | every item delivered to that building, counted by the script itself |
| `STOCK_LIST.stockDatas[i].consumeFrequency` of each `InputStock` | the shop window's "Consumption Rating": the sum for one cargo over `rule.capacity x rule.consumptionFactor x input amount` of the rules that consume it | the building's current consumption rate; a shop can only consume what reached it |
| `api.engine.system.simEntityAtStockSystem.getStockCount(e, stockId)` (and `getStockCountForCargoType`), `stockId` 0-based | the stock card of the entity windows (`cargo_util.calculateStockConfigs`), emissions | items in the stock now |
| `api.engine.util.cargo.getCargoQualityDataForStock(e, stockId).countTotal` | stock cards with quality | items in the stock now |
| `api.engine.util.stock.getCargoConsumedPerYear(e, cargo)`, `getCargoMaxConsumptionPerYear` | input rows of `cargo_react_util.makeCargoInputOutputDataForStocklist` | consumption per year |
| `STOCK_LIST.ruleDatas[i].applyHistory` (`time`, `interval`, `consumedCargo`) | none | when the consuming rule last ran |
| `STOCK_LIST.thrownAwayCargo` | none | items discarded |

Town-wide only: `api.engine.util.town.getTownDeliveriesStats(town, intervalMs, perLine, perCargoType)` gives `{late, total}` deliveries per line and per cargo type, keyed `-1` for "all" (the delivery-time rating reads `[-1][-1]` over half a year), and `getTownStockCargo(town)` gives `{stock, capacity}` per cargo type (the debug panel). Neither names a building. `getCargoSupplyAndLimit` returns a third integer per cargo type besides supply and limit, whose meaning the files do not show.

- Finding buildings near a point: `api.engine.util.octree.findEntitiesInCircle(Vec2f, radius, componentType)` ([towns.md](towns.md)).

## Removing a mod from a save

- `mod.json` has `severityAdd` and `severityRemove` (`None`, `Warning`, `Critical`); when unset, removing defaults to `Warning` ([mod-packaging.md](mod-packaging.md)). **files** (wiki-sourced there).
- Nothing in the shipped scripts handles a cargo type, cargo-bearing stock or construction whose resource is gone. What the engine does with such a save is **unclear**. The placeholder resources in `placeholders.zip` (`missing_road_vehicle.mdl` and the other `missing_*` models, `generic.script.lua`) show the engine substitutes a placeholder for a missing vehicle model, with an empty `cargoClassesIncluded`; nothing similar was found for cargo types or constructions.
