# Delivery-probe test build (branch `delivery-reading`, not for merging as is)

Finds which reading, if any, shows cargo delivered to one shop. It logs every candidate from [`../api/cargo-industry-stocks.md`](../api/cargo-industry-stocks.md) ("Per-shop delivery readings") side by side, with the prefix `TDLV`.

**Read only.** The script sends no command. `town_growth.gs.lua` is not in this build, so the growth control does not run, whatever its option says; its modules and specs stay. The bars on the town labels work as usual. Files: `delivery_probe.gs.lua`, `delivery_probe.script.tl` (engine, run against a fake API by `delivery_probe_wiring_spec.lua`) and `delivery_probe.tl` (pure, `delivery_probe_spec.lua`).

**What it does.**
- At its first step it picks one town: the highest summed commercial supply (`getCargoSupplyAndLimit`) among towns with a station within 1500 m of the centre whose cargo catchment (`getStationCatchables(station, true)`) holds one of its shops, matched by the building or its `TOWN_BUILDING.stockList`.
- It subscribes to `OnCalcTicketPrice` and counts every delivered item by `stockListEntity`, for all towns.
- It takes 16 readings, one every 7 game days (about 16 weeks of game time), the first at once. Then it logs `RESULT` and `DONE` and stops.
- State (start, next reading, event counts) is saved with the game, and the copy of the script that finds a reading due marks it first, so each reading is logged once.

**Candidates per shop.** Each stock-list reading is taken on the building entity when it has `STOCK_LIST`. When `TOWN_BUILDING.stockList` is a different entity that also has one, the same readings are taken there too, under the same name plus `@list`.

| Key | Reading |
|---|---|
| `events` | items counted from `OnCalcTicketPrice` since the start, on the building or its stock list |
| `stored` | `getStockCount` summed over the input stocks |
| `consumeFreq` | `stockDatas[i].consumeFrequency` summed over the input stocks |
| `consumeRating` | `consumeFreq` over the rules' maximum, as the shop window works out its "Consumption Rating" (all cargo together) |
| `consumedPerYear` | `getCargoConsumedPerYear` summed over the input cargo |
| `deliveredPerYear` | `getCargoDeliveredPerYear` |
| `typeDeliveredPerYear` | `getCargoTypeDeliveredPerYear` summed over the input cargo |
| `qualityCount` | `getCargoQualityDataForStock(e, stock).countTotal` summed over the input stocks |
| `ruleApplies` | entries in `ruleDatas[i].applyHistory`, summed |
| `thrownAway` | `thrownAwayCargo` |

**Log lines.**
- `TDLV START`, then `TDLV TOWN picked town= name= commercialSupply= stations=`.
- Per reading: `TDLV READING n/16`; `TOWNSUPPLY` (supply, limit and the third value of `getCargoSupplyAndLimit` per shop cargo); `TOWNDELIVERIES` (`getTownDeliveriesStats` over half a year, per cargo, `{late, total}`); `TOWNSTOCK` (`getTownStockCargo`).
- `TDLV SHOP town= id= list=<stockList>(building:yes|no,list:same|yes|no) at= level= capacity= inCatchment= stationDist= <key>=<value> ...`: the 6 in-catchment shops nearest a station, the 3 farthest, the 4 outside shops nearest a station, then every shop with `events` above 0, at most 20. `stationDist` is the distance to the nearest station that catches the shop, or for a shop outside, to the nearest station that catches shops of the town. `-` means not readable.
- `TDLV CANDIDATE town= key= nonzero: in catchment a/b (sum), outside c/d (sum)`: over every shop of the town.
- `TDLV DISTANCE town= key=events|consumeFreq|stored`: the same counts in 100 m bands of `stationDist` (the last band is 500 m and farther).
- `TDLV EVENTS since start: batches= items= toTownBuildings= toIndustries= toOther= noStockList=`, and `TDLV EVENTTOWN town= name= items=` for every town with deliveries to its buildings.
- `TDLV READERRORS since load`: per candidate, how many reads threw. Each candidate is read on its own, so one that throws shows as `-` and the others still count.
- `TDLV READ town= n shops read, n failed, in ms`; `TDLV ERROR ...` for a shop or reading that threw (at most three shop errors per reading).
- At the last reading: `TDLV RESULT town= non-zero: <key>(<shops>) ...; always zero: ...; never readable: ...`, then `TDLV DONE`.

**Not covered.** Whether `handleEvent` runs in more than one copy of the script, which would count each item more than once (compare `items` with the town's deliveries in `TOWNDELIVERIES`). Homes and industry buildings are not read.
