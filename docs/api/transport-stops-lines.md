# Stops, lines and line health a game script can read

Extends [`transport-signals.md`](transport-signals.md) (which has what was tested in game on 2026-12-27). **Every row below is `files`**: read from the game's API declarations (`api/tealdef/api/` in the install; U = `engine/util.d.tl`, S = `engine/system.d.tl`, E = `engine.d.tl`, T = `type.d.tl`), not run in game. The stop usage probe ([`../town-rci/transport-probe.md`](../town-rci/transport-probe.md)) calls each of them; once Daniel has run it, the rows get a **game** result.

| Question | Call | Evidence and notes |
| --- | --- | --- |
| Lines of a stop | `api.engine.system.lineSystem.getLineStopsForStation(station)` → `{{line, stopIndex}}` (S:32). Also `getLineStopsForTerminal`, `getLinesForStationGroup` | **files**. No result means no line stops there |
| All lines | `api.engine.system.lineSystem.getLines()` (S:14) | **files**; `getEntitiesWithComponent(LINE)` fails (see transport-signals.md) |
| Stops of a line | `LINE` component, `stops` (E:494-556): each `{stationGroup, station, terminal, ...}` | **files**. `#stops < 2` is the base game's "no vehicles and less than 2 stops" case |
| Vehicles of a line | `api.engine.system.transportVehicleSystem.getLineVehicles(line)` (S:378) | **files** |
| Stopped by the player | `TRANSPORT_VEHICLE` component `userStopped` (E:1473) | **files** |
| Vehicles with no path | `transportVehicleSystem.getNoPathVehicles()` (S:380) | **files**. World-wide list; the probe builds a set of it once per check |
| Line problems | `api.engine.util.line.getLineProblems()` → `{{line, problem, location}}` (U:213), `problem` from `api.type["enum"].LineProblem`: `NOTHING`, `ZERO_OR_ONE_STATION`, `DOUBLE_STATIONS`, `INCOMPATIBLE_STATIONS`, `NO_PATH`, `BAD_ALTERNATIVE_TERMINAL` (T:2187). Also `getDetailedLineProblems(line)` (per stop: `empty`, `noPath`, `duplicateStop`, `incompatibleStop`, ...), `getLineStationProblems()`, `lineSystem.getProblemLines(player)` | **files**. The probe treats `NO_PATH`, `ZERO_OR_ONE_STATION` and `INCOMPATIBLE_STATIONS` as broken and the other two as working with a warning; that choice is untested |
| Mode union of a line | `api.engine.util.line.getLineTransportModesUnion(line)` → `{TransportMode : boolean}` (U:232); `LINE.vehicleInfo.transportModes` (T:1594) | **files** |
| Line in a town | `api.engine.util.town.isLineStoppingInTown(line, town)` (U:706): true when the line has at least one stop in the town's area | **files** |
| Vehicle capacity | `api.engine.util.vehicle.getVehicleCapacities(vehicle)` → `{integer}` (U:526); `TRANSPORT_VEHICLE.config.capacities` (E:1423). Whether the index is the cargo type id, and whether it starts at 0 or 1, is not documented | **files** |
| Light rail | The flag `isLightrail` exists only in a GUI record (`base/tealdef/gui/line_vehicle_mgmt/vehicle_store_util.d.tl:29`), computed by the GUI. No script-side field was found. The probe tries `TRANSPORT_VEHICLE.isLightrail`, `.config.isLightrail` and the vehicle model's `metadata.transportVehicle.isLightrail`, and logs `filterTags` and the modes of the model's metadata | **files**; unknown whether any of them is readable |
| Waiting passengers at a stop | `api.engine.util.cargo.getCargoQualityDataAtStation(station, cargoTypeId).countTotal` (U:761); passenger id from `api.res.cargoTypeRep.getPassengerCargoTypeId()` (res.d.tl:94) | **files**. Unknown whether it matches `calculateStationUsage().totalUsed`; the probe logs both |
| Stop passenger or cargo | `api.engine.util.station.isStationOfType(station, cargo : boolean)` (U:572) | **files** |
| Terminal and pool usage | `api.engine.util.station.calculateStationTerminalUsage(station, terminal)` → `{used, capacity}` (terminal -1 is the pool) (U:552); `calculateStationGroupCargo(group, terminal)` (U:566) | **files**, not used by the probe |
| Game day length | `api.util.getDefaultDayDuration()` (util.d.tl:115), already used by the growth script | **files** |
