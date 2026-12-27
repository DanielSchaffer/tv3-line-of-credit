# Transport data a game script can read

Evidence tags: **game** = tested in a running game (2026-12-27, a save with 48 lines, 191 player vehicles, 221 stations, a town of 988 buildings with 14 working stops and 15 lines; read-only calls from a game script's `update`, about 35 minutes of game time, 11 copies of the script running); **files** = read from the game's API declarations (`api/tealdef/api/` in the install: U = `engine/util.d.tl`, S = `engine/system.d.tl`, T = `type.d.tl`, E = `engine.d.tl`) and base scripts, not run. "Unused" means no base script calls it.

| Signal | Calls | Evidence and notes |
| --- | --- | --- |
| Stops that reach a street | `api.engine.system.catchmentAreaSystem.getStation2edgesMap()` → `{station : {{EdgeId, number}}}` (S:447, unused; the declaration types the second value as `integer`, the game returns a float). Also `getEdge2stationsMap` (the reverse) | **game**: works. 221 stations, about 63,100 entries, 18 to 42 ms per call, so cache it; counting the entries is 0.1 to 0.3 ms. One station had 244 entries, others 3 or 6. The second value: 0 for many entries, 0.257 for the 244. What it means is not known. The reverse map: **files** |
| Room at a stop | `api.engine.util.station.calculateStationUsage(station)` → `{totalUsed, overflow, poolCapacity, terminalCapacity}` (U:546) | **game**: works, about 0.045 ms per call (14 stops in 0.6 to 0.7 ms). Details under "Stop readings" below |
| Stops near a point | `api.engine.util.octree.findEntitiesInCircle(Vec2f, radius, ComponentType.STATION)` (U:343) | **game**: works for `STATION` (14 stops within 500 m of a town centre) and for `BASE_EDGE` (88 street segments with vehicle lanes within 300 m) |
| Lines | `api.engine.system.lineSystem.getLines()` (S:14), `getLinesForPlayer(player)` (S:18) | **files**, not run (the stops-and-lines calls in [`transport-stops-lines.md`](transport-stops-lines.md) found the town's 15 lines from the stops instead). `api.engine.getEntitiesWithComponent(ComponentType.LINE)` does not work: see below |
| Room on a line | `api.engine.util.line.getLineCapacityUsages(line, allCapacities)` → `{cargoType : {used, capacity}}` (U:198); `getMaxFrequency(line)` → number (U:206) | **game**: both work, 0.1 to 0.6 ms for the two together per line. `getLineCapacityUsages(line, false)` returned an entry for every cargo type id 1 to 37; passengers were under key 1 on the bus lines (`60/60`, `72/72`, `33/96`, `65/96`, `3/10`; `105/418` on a train line), freight lines read `0/0` for passengers. It is what the line's vehicles carry at that moment, not per stop. `getMaxFrequency` returned 0.0016 to 0.025 for lines with vehicles and 0 for a line with none; the unit is not known, and it did not follow the vehicle count (2 trucks 0.0076, 8 buses 0.0036), so it also depends on the route |
| Road speed | `TRANSPORT_NETWORK` component of a segment: `edges[]` each with `speedLimit` (T:1159), `curveSpeedLimit`, `curSpeed` ("for statistics", T:1163, unused) and `transportModes` | **game**: works and is cheap (below) |
| Dead end or connected | `api.engine.system.streetSystem.getNode2StreetEdgeMap()` (S:308) | **files**; used by the town growth control; one street at a node means a dead end (inferred) |
| Lanes | `BASE_EDGE.laneConfigs` (E:106): `speed`, `width`, `forward`, `transportModes`, `offset` (T:5457) | **files** |
| Town-wide | `api.engine.util.town.getTownLineUsage(town)` (U:710), `api.engine.util.computeTownsTrafficSpeedMap(samplesCoefficient)` (U:684) | **files**. Per town only, so no help choosing a street |
| Player vehicles | `api.engine.util.vehicle.getVehicles()` (U:474), `getPosition(vehicle)` (U:459), `getSpeed(vehicle)` (U:455) | **game**: works (187 vehicles). They are not the traffic on town streets: segments whose lane read `curSpeed` at 6 to 10 % of the limit had 0 or 1 player vehicle near them |

## Stop readings

All **game**, from `calculateStationUsage` read every 2 s of game time at the 14 stops with a working line within 500 m of the town centre, 35 minutes of game time (about 2,100 s), in 5-minute windows.

- **What is full:** only `overflow > 0` flags a stop; see the row above. One stop (2 lines) was over for about 0.4 of the session (0.19 to 0.88 per 5-minute window) and for up to 193 s at a time. A second stop (6 lines) had spikes of 42 to 49 s and was over 2 to 3 % of the time. The other 12 never were. Their 5-minute mean of waiting passengers was 0 to 0.2 of `terminalCapacity` in nearly every window (up to 0.68 at the 6-line stop and 0.49 at one other, both in the first window after loading).
- **A single reading is a poor judge for a stop that spikes.** For the stop with 6 lines the last reading of a 5-minute window differed from the window mean by 0.25 of capacity on average and 0.6 at most. Over 9 copies (762 stop-windows with a capacity), the last reading differed from the window mean by 0.15 of capacity or more in 57 (7 %): 25 at that spiky stop, 11 at the chronically full one, 21 at four other stops. At the chronically full stop the last reading's full flag disagreed with whether the stop was over for at least a quarter of the window in 2 to 3 of every 7 windows.
- **Right after loading,** `terminalCapacity` read 50 at road stops for about 20 to 30 s and then 100 (150 at the rebuilt stops later), while the waiting passengers already read 49 to 51, so those stops read as over for that time. Stops of one station pair read the same capacity.
- **Sampling interval:** the samples came every 3 to 3.5 s of game time (79 to 90 per 300 s window, not the 150 of a 2 s cadence; each stood for up to 6 s), because `update` is not called every 2 s. Keeping every 3rd, 5th, 10th or 15th sample of one-minute blocks (about every 10, 17, 33 or 50 s) changed the block's mean fill by 0.005, 0.010, 0.027 or 0.047 of capacity at the median and 0.016, 0.036, 0.078 or 0.152 at the 90th percentile (worst 0.07, 0.10, 0.19, 0.43), from 43 blocks.
- **A removed or rebuilt stop:** stops 87923 and 87924 were replaced during play by two new stops with new entity ids (55014, 247704), capacity 150, which started with no history. `calculateStationUsage` on a removed station raised `std::exception` (a C++ error, catchable with `pcall`). The line-health recheck (every 10 s of game time) of each copy reported them gone between game seconds 89866 and 89881.
- **A cargo-only stop** (2 working lines) read capacity 0 and 0 usage throughout; it has no passenger room to judge.
- **Cost** (per copy, `os.clock`): one `calculateStationUsage` plus passenger read per stop 0.045 ms; a pass over 14 stops 0.6 to 0.7 ms (19 to 21 ms per game minute at one pass per 2 s); checking the health of the 15 lines 2.7 to 3.7 ms on average, up to 7.6 ms. Scaled to the 85 station groups that have line stops in the whole save: 3.7 to 4.2 ms per pass, 110 to 127 ms per game minute per copy at one pass per 2 s; 221 stations would be about 10 ms per pass. `getStationGroup2LineStopsMap()` took 0.0 to 0.1 ms.

## Enumerating entities

- `api.engine.getEntitiesWithComponent(ComponentType.LINE)` raises `Cannot loop over this component type` (a C function error, raised inside `getEntitiesWithComponent`). It blocks only the line list; lines have to come from `lineSystem`. **game**
- Whether `getEntitiesWithComponent` works for `STATION` is not known (the stop search above used `findEntitiesInCircle`).

## Road speed readings

- **Layout** (**game**): a street segment is a `BASE_EDGE` entity with a `TRANSPORT_NETWORK`. Its `edges` holds one record per lane, pedestrian lanes included, so car lanes do not start at index 0: a two-lane street had car lanes at zero-based indices 1 and 2, a four-lane one at 2 to 5. A lane's table position is `index + 1`; `EdgeId.index` is zero-based ("the zero-based index within the `edges` field", T:1201-1212): `getComponent(id.entity, TRANSPORT_NETWORK).edges[id.index + 1]` returns the lane and `edges[id.index]` is `nil` for index 0.
- **Units** (**game**): `speedLimit` 8.33 and 13.89 on the town streets that are signposted 30 and 50 km/h, so metres per second. `curveSpeedLimit` was 160.01 on straight segments and as low as 42 on bends.
- **Free flow** (**game**): lanes with no queue read `curSpeed` of 66 to 67 % of the limit (5.5 of 8.33, 9.2 of 13.89), never near 100 %. One lane in another town read 78 to 83 %. So `curSpeed / min(speedLimit, curveSpeedLimit)` tops out near 0.67 on an empty street.
- **Jams** (**game**): the two directions of a street read separately. On two-lane streets one lane commonly read 0.04 to 0.2 and the other 0.55 to 0.67. On a four-lane street the lanes read 0.61, 0.36, 0.18 and 0.10, falling from one side to the other. Of 14 records of 50 km/h streets near the town centre, 11 had a lowest lane ratio of 0.22 or less.
- **Paused** (**game**): `update` is called with `dt == 0` while the game is paused (several times per 20 s) and every read of the same segment returned identical lane values: 10 reads at one pause and 14 at another, all identical for every segment. The values are frozen while paused and change after unpausing. Between two pauses 55 s of game time apart, the lowest lane ratio of a segment moved by 0.02 at the median and 0.20 at most (the segment at the town centre, 0.37 to 0.17), over the 15 segments read at both.
- **Cost** (**game**): reading 240 `TRANSPORT_NETWORK` components with every lane record (88 segments, 1,020 lane records) took 0.4 to 18 ms in 33 runs: median 1.2 ms, all but one under 9 ms.
- **Not readable** (**game**): `BASE_EDGE.distance` was 0 on every street segment read, so it is no usable length. Street segments have no `NAME` (the name read as nothing for all of them). No vehicle counter on an edge was found.

## Shapes

- `EdgeId` has `entity` (the `TRANSPORT_NETWORK` entity) and `index`. **game** (see above)
- `NAME` component: `Engine.Component.Name.name` (E:801). **game**: absent on streets; stations have names.

## The traffic flow overlay

- The overlay's script (`gui/layers/layer_traffic.tl:18-25`) passes only three colours (jammed, intermediate, fluid) and five levels; the game's compiled code decides the level. No call was found that returns a road's rating or the thresholds. **files**
- Legend, good to bad: dark green, light green, yellow, orange, red. Most roads draw in teal, which is not on the legend; what teal means is not known (it looks like roads without traffic). **game**
- **Not known:** whether the lowest lane ratio matches the colours, and the thresholds. The only bound is the free-flow ceiling of about 0.67. The roads that read below 0.22 are the majority of the logged 50 km/h streets and the overlay showed mostly red and orange streets, which agrees but is no match per road.
- No call was found that returns the player's selection to a game script (searched `engine/system.d.tl`, `engine/util.d.tl`, `engine.d.tl` for "select"). **files**

## Telling bus, tram and train lines apart

- **game**: `api.engine.util.line.getLineTransportModesUnion(line)` → `{TransportMode : boolean}` (U:232), the modes the line's *stops* offer, does not tell a bus line from a truck line: bus lines read `CAR+BUS+TRUCK` or `BUS+TRUCK`, and so did truck lines (`BUS+TRUCK`). Train lines read `TRAIN+ELECTRIC_TRAIN+TRAM_TRACK+ELECTRIC_TRAM_TRACK`, so a rail stop offers tram modes as well and the union does not separate a train line from a tram line either.
- **game**: the vehicles' modes do. `LINE.vehicleInfo.transportModes` read `BUS` for the bus lines, `TRUCK` for the freight road lines and `TRAIN+ELECTRIC_TRAIN` for the train lines (a line with no vehicles reads nothing). `TRANSPORT_VEHICLE.config.transportModes` of the vehicles gave the same (`BUS`, `TRUCK`, `ELECTRIC_TRAIN`, `TRAIN+ELECTRIC_TRAIN`), and `TRANSPORT_VEHICLE.carrier` was 0 for road and 1 for rail vehicles. The save has no tram or light rail line, so the value for trams (`TRAM`, `ELECTRIC_TRAM` by the `TransportMode` names, T:2260) was not seen. A line named "Train Shuttle" ran buses, so the name says nothing.
- **game**: `isLightrail` could not be read from `TRANSPORT_VEHICLE`, from its `config`, or from the vehicle model's `metadata.transportVehicle` (the table exists, the field does not) for 38 vehicles of 5 models. It is only a field of the GUI's vehicle-store record `VehicleData` (`base/tealdef/gui/line_vehicle_mgmt/vehicle_store_util.d.tl`). The model's `metadata.transportModes` read `CARGO` or `CARGO+CAR` for buses, trucks and trains alike, and `filterTags` was `[default]` for all five models, so neither separates them.
- **game**: `api.engine.util.town.isLineStoppingInTown(line, town)` → boolean (U:706) works; the 15 lines each served 1 to 4 towns.

Avoid path-finding per street and loops over residents; both are likely too slow (not measured).
