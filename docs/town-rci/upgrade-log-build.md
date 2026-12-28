# Upgrade-log test build (branch `upgrade-log`, never merged)

Answers two questions with logs only. Base: `growth-measure` (c9a2ff0) with `origin/main` (9f2f6bd) merged in. The town growth control is **not registered** in this build (`town_growth.gs.lua` is removed; its modules and specs stay); `upgrade_log.gs.lua` + `upgrade_log.script.tl` (pure part `upgrade_log.tl`) are the only game script, and the older measuring, stop sampling and TGMEAS/TGROW logging are off. The mod option `upgrade_log_phase` picks the phases.

State is shared by the copies of the script, so every line is gated by saved state (`startMs`, `phase`, `nextLogMs`): the copy that finds a thing due marks it first and is the only one that logs it.

## Test 1: upgrades and density

Phase A: towns grow on their own. Phase B: `makeTownSetDevelopmentActiveCmd(town, false)` for every town and nothing else sent. Automatic mode: a game year (`getDefaultYearDuration`) each, then development is given back (`PHASE B -> DONE`). Types are the engine's 0/1/2 (homes/shops/industry).

- `TUPG PHASE <from> -> <to> ... build=upgrade-log commit=<sha>`: each phase change; also logged at the start.
- `TUPG BUILDING town id type level capacity dist at`: every building, at the start and at each phase change.
- `TUPG CHANGE town id <new|removed|level|capacity|type|a+b> ... dist at`: weekly (7 game days) changes.
- `TUPG TOWN`: development flag, target (initial x sizeFactors), engine target and built capacity per type, weekly.
- `TUPG LEVELS`: per 100 m distance band, buildings per level and the average level, weekly.
- `TUPG WEEK`: one per reading, with the time it took.

## Test 2: freight coverage

For each town with a station whose cargo catchment (`catchmentAreaSystem.getStationCatchables(station, true)`) holds one of its shops, matched by the building or by `TOWN_BUILDING.stockList`:

- `TUPG FREIGHT`, `TUPG CATCHMENT station at cargoCatchables shopsOfTown`, `TUPG TOWNSUPPLY` (`getCargoSupplyAndLimit` via `town_util`, commercial, per cargo).
- `TUPG SHOP id at level capacity inCatchment by deliveredPerYear byCargo distanceToStations`: each shop in a catchment or with deliveries. `deliveredPerYear` is `api.engine.util.stock.getCargoDeliveredPerYear` (per year, a rolling figure). A shop's current stock is not readable: `StockList` has no stock levels (files).
- `TUPG CATCHABLES`: a station with cargo catchables of which none is a shop of the town; shows what they are.
- `TUPG SHOPS`: how many shops are outside every catchment and have no deliveries.
