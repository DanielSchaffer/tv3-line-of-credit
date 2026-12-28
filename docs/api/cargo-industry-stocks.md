# Cargo types, vehicles, warehouses, industries and stocks

What the shipped files show about adding cargo and about stock-based constructions. Tags: **files** (read from `base/content/*.zip`, `api/tealdef/`), **inferred**, or **game** (run in game; each says so). Town-side behaviour is in [../game-mechanics/cargo.md](../game-mechanics/cargo.md).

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
- Setting a stock's amount from a script exists only as `api.cmd.debug.makeStockSetCargoAmountCmd(entity, stockId, amount, cargoType?)` (stock id from 0, as the debug panel passes `stockId - 1`), declared as a debug command. **files** The test depot uses it to feed a hidden input stock; whether it works in a normal game is logged by `DEPOTTEST FEED ... command done success=` (**not yet tested in game**).
- `makeStockListDiscardCargoCmd(stockList, stockIds, remainingTimeToDelivery)` is what the warehouse window's discard button sends (`remainingTimeToDelivery` 1.0, all of the stock's cargo); it takes stock ids, no amount, so it cannot remove part of a stock. That it works on an industry's output stock is **unknown**; the files only use it for warehouses. **files**
- `makeStockListSetModifiersCmd` sets `productivity` (the only modifier). The wait before the next batch is fixed when a batch is made ([../game-mechanics/industry-output.md](../game-mechanics/industry-output.md)), so productivity 0 freezes a rule for good.
- Stocks: a rule's `input` amounts are listed per input stock; list input stocks before output stocks as the base industries do. `StockList` also has `thrownAwayCargo`, `rules[].booster`, `consumptionFactor`, `priority` (no use found for a depot). **files**
- Workers: omit `industrialCapacity` (and `commercialCapacity`) and the industry has no `PERSON_CAPACITY`; see [../game-mechanics/industry-output.md](../game-mechanics/industry-output.md). **files**
- Reading a stock: `getStockCount(stockList, stockId)` and `getStockCountForCargoType(stockList, stockId, cargoType)` (declared on `SimEntityAtStockSystem` in `engine/system.d.tl`); yearly flows via `api.engine.util.stock.getCargoDeliveredPerYear`, `getCargoProducedPerYear`, `getCargoConsumedPerYear` per cargo type. **files**
- Industry level development is automatic by default (productivity and level follow how well the stocks are served) and is the engine's. Industries in the base game are spawned by `industries.script.tl` through `makeIndustrySpawnCmd(placementTags)`. Whether a player can place a construction that has `isIndustry` from the build menu in a normal game is **unclear**: the field only appears in the declarations and the build-menu code.

## Town building stocks

- Town buildings are `TOWN_BUILDING` entities with `stockList`, `level`, `construction`, `personCapacity` (type 0/1/2 = homes/shops/industry). Their `INPUT_STOCK` and consuming rule per cargo come from the town's needs ([cargo.md](../game-mechanics/cargo.md)). **files**
- Finding buildings near a point: `api.engine.util.octree.findEntitiesInCircle(Vec2f, radius, componentType)` ([towns.md](towns.md)).

## Removing a mod from a save

- `mod.json` has `severityAdd` and `severityRemove` (`None`, `Warning`, `Critical`); when unset, removing defaults to `Warning` ([mod-packaging.md](mod-packaging.md)). **files** (wiki-sourced there).
- Nothing in the shipped scripts handles a cargo type, cargo-bearing stock or construction whose resource is gone. What the engine does with such a save is **unclear**. The placeholder resources in `placeholders.zip` (`missing_road_vehicle.mdl` and the other `missing_*` models, `generic.script.lua`) show the engine substitutes a placeholder for a missing vehicle model, with an empty `cargoClassesIncluded`; nothing similar was found for cargo types or constructions.
