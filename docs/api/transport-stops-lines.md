# Stops, lines and line health a game script can read

Extends [`transport-signals.md`](transport-signals.md), which also has the stop readings and the line mode results. Evidence tags as there: **game** = tested in a running game on 2026-12-27 (a save with 48 lines, 221 stations, a town with 15 lines and 14 working stops; read-only calls from a game script's `update`); **files** = read from the game's API declarations (`api/tealdef/api/` in the install; U = `engine/util.d.tl`, S = `engine/system.d.tl`, E = `engine.d.tl`, T = `type.d.tl`), not run.

| Question | Call | Evidence and notes |
| --- | --- | --- |
| Lines of a stop | `api.engine.system.lineSystem.getLineStopsForStation(station)` → `{{line, stopIndex}}` (S:32). Also `getLineStopsForTerminal`, `getLinesForStationGroup` | **game**: works; an empty result means no line stops there (4 of 10 stops near another town's centre had none; all 14 near the main test town's had 1 to 6). `getLineStopsForTerminal` and `getLinesForStationGroup`: **files** |
| Lines of all stations | `api.engine.system.lineSystem.getStationGroup2LineStopsMap()` | **game**: works, 0.0 to 0.1 ms with 85 station groups having line stops; 0.3 to 0.9 ms with 585 (endgame save, 809 stations) |
| All lines | `api.engine.system.lineSystem.getLines()` (S:14) | **files**; `getEntitiesWithComponent(LINE)` fails (see transport-signals.md) |
| Stops of a line | `LINE` component, `stops` (E:494-556): each `{stationGroup, station, terminal, ...}` | **game**: works (lines of 2 to 10 stops). `#stops < 2` is the base game's "no vehicles and less than 2 stops" case (**files**) |
| Vehicles of a line | `api.engine.system.transportVehicleSystem.getLineVehicles(line)` (S:378) | **game**: works; one line had none |
| Stopped by the player | `TRANSPORT_VEHICLE` component `userStopped` (E:1473) | **game**: readable and `false` for all 38 vehicles; a stopped vehicle was not tried, so `true` was not seen |
| Vehicles with no path | `transportVehicleSystem.getNoPathVehicles()` (S:380) | **game**: works, nothing in it for any line; a vehicle without a path was not tried. World-wide list |
| Line problems | `api.engine.util.line.getLineProblems()` → `{{line, problem, location}}` (U:213), `problem` from `api.type["enum"].LineProblem`: `NOTHING`, `ZERO_OR_ONE_STATION`, `DOUBLE_STATIONS`, `INCOMPATIBLE_STATIONS`, `NO_PATH`, `BAD_ALTERNATIVE_TERMINAL` (T:2187). Also `getDetailedLineProblems(line)`, `getLineStationProblems()`, `lineSystem.getProblemLines(player)` | `getLineProblems`: **game**: works, no problem listed for any of the 15 lines, so no problem value was seen (a line with no vehicles was not listed either). The others: **files**. Which problems make a line unusable is untested |
| Mode of a line | `LINE.vehicleInfo.transportModes` (T:1594), `api.engine.util.line.getLineTransportModesUnion(line)` (U:232) | **game**: see "Telling bus, tram and train lines apart" in transport-signals.md; the vehicle modes separate bus, truck and train lines, the union of the stops does not |
| Line in a town | `api.engine.util.town.isLineStoppingInTown(line, town)` (U:706): true when the line has at least one stop in the town's area | **game**: works |
| Vehicle capacity | `api.engine.util.vehicle.getVehicleCapacities(vehicle)` → `{integer}` (U:526); `TRANSPORT_VEHICLE.config.capacities` (E:1423) | **game**: works. The table is indexed by cargo type id starting at 1; passengers are at 1 for buses (10 to 12 per bus, 72 to 142 per train vehicle), all other entries 0. A truck had 0 at index 1 and 12 at another |
| Light rail | `isLightrail` exists only in a GUI record (`base/tealdef/gui/line_vehicle_mgmt/vehicle_store_util.d.tl:29`) | **game**: not readable from the vehicle, its `config` or its model's `metadata.transportVehicle` (details in transport-signals.md); no tram or light rail vehicle was in the save |
| Waiting passengers at a stop | `api.engine.util.cargo.getCargoQualityDataAtStation(station, cargoTypeId).countTotal` (U:761); passenger id from `api.res.cargoTypeRep.getPassengerCargoTypeId()` (res.d.tl:94) | **game**: works; equals `calculateStationUsage().totalUsed` in 1,572 of 1,572 samples |
| Stop passenger or cargo | `api.engine.util.station.isStationOfType(station, cargo : boolean)` (U:572) | **game**: works (stops read as passenger, cargo, or both) |
| Terminal and pool usage | `api.engine.util.station.calculateStationTerminalUsage(station, terminal)` → `{used, capacity}` (terminal -1 is the pool) (U:552); `calculateStationGroupCargo(group, terminal)` (U:566) | **files**, not run |
| Game day length | `api.util.getDefaultDayDuration()` (util.d.tl:115), already used by the growth script | **game**: 4000 ms |

## Used by the town growth control's site scoring

How [`../town-rci/README.md`](../town-rci/README.md) ("Where it builds") uses the calls above, and what is proven. Tags as at the top.

| Use | Call | Evidence |
| --- | --- | --- |
| Stops near a town centre | `findEntitiesInCircle(centre, 1200, ComponentType.STATION)`, one town per sample | **game**: works for `STATION` at 500 m; 1200 m and the cost are not tested |
| Position of a stop | `entity_util.getPosition(station)` (`base/tealdef/scripts/entity_util.d.tl`, the call the mod already uses for towns and buildings; the base game's `line_util.tl` calls it on stations too) | **game**: returned a value for 141 stops (a save with 21 towns); that the value is the stop's place on the map was not compared with anything |
| Lines of a stop | `lineSystem.getLineStopsForStation(station)` | **game** |
| Does a line run | `LINE.stops` (two or more), `getLineVehicles(line)` with a vehicle whose `TRANSPORT_VEHICLE.userStopped` is false, and no `NO_PATH`, `ZERO_OR_ONE_STATION` or `INCOMPATIBLE_STATIONS` in `getLineProblems()` | stops, vehicles, `userStopped` read: **game**; `getLineProblems` works but returned no problem for any line, so no problem value was seen |
| Local line | `LINE.vehicleInfo.transportModes` has `BUS`, `TRAM` or `ELECTRIC_TRAM` (always local); `TRAIN` or `ELECTRIC_TRAIN` only when `isLineStoppingInTown` is true for exactly one town | modes: **game** (bus, tram and train lines); `isLineStoppingInTown`: **game**; a line with some stops outside every town reads as one town: not tried |
| Room on a line | `getLineCapacityUsages(line, false)[passengerCargoId + 1]` as 1 - used / capacity; a line counts only when that capacity is above 0. Cargo type ids start at 0 (`getPassengerCargoTypeId()`), arrays and this table at 1: the base game adds 1 for capacity arrays (`vehicle.tl`, `tutorial_story.tl`, `clone_vehicle.tl`) | table keyed 1 to 37 with passengers at key 1: **game**. The id being 0 is **files** only (reading it at `[id]` gave nil for every line in the Bootle log) |
| Stop full | `calculateStationUsage(station).overflow > 0`; a stop counts only when `terminalCapacity > 0` | **game** |
| Stop removed | `api.engine.entityExists(station)` false | **files**; the game's `calculateStationUsage` raised an error for a removed stop (**game**), `entityExists` was not tried on one |
