# Transport data a game script can read

Evidence tags: **game** = tested in a running game (2026-12-27, a save with 48 lines, 187 player vehicles, town of 990 buildings; read-only calls from a game script's `update`); **files** = read from the game's API declarations (`api/tealdef/api/` in the install: U = `engine/util.d.tl`, S = `engine/system.d.tl`, T = `type.d.tl`, E = `engine.d.tl`) and base scripts, not run. "Unused" means no base script calls it.

| Signal | Calls | Evidence and notes |
| --- | --- | --- |
| Stops that reach a street | `api.engine.system.catchmentAreaSystem.getStation2edgesMap()` → `{station : {{EdgeId, number}}}` (S:447, unused). Also `getEdge2stationsMap` (the reverse) | **game**: works. 221 stations, about 63,100 entries, 17 to 38 ms per call, so cache it; counting the entries is 0.1 to 0.3 ms. One station had 244 entries, others 3. The second value is a float, not an integer: 0 for many entries, 0.257 for the 244. What it means is not known. The reverse map: **files** |
| Room at a stop | `api.engine.util.station.calculateStationUsage(station)` → `{totalUsed, overflow, poolCapacity, terminalCapacity}` (U:546) | **game**: works, 0.00 to 0.02 ms per call. Of 8 stops, 6 had `terminalCapacity` 50 and one 144; `poolCapacity` was 0 for all. `totalUsed` was 0 to 50 and changed between reads 10 minutes apart. A full stop read `totalUsed` above `terminalCapacity` with `overflow` = the excess (51/1, 52/2, 51/1), so `overflow > 0` marks a stop over capacity. One unnamed entity read all zeros (`terminalCapacity` 0) |
| Stops near a point | `api.engine.util.octree.findEntitiesInCircle(Vec2f, radius, ComponentType.STATION)` (U:343) | **game**: works for `STATION` (14 stops within 500 m of a town centre) and for `BASE_EDGE` (88 street segments with vehicle lanes within 300 m) |
| Lines | `api.engine.system.lineSystem.getLines()` (S:14), `getLinesForPlayer(player)` (S:18) | **files**, not run. `api.engine.getEntitiesWithComponent(ComponentType.LINE)` does not work: see below |
| Room on a line | `api.engine.util.line.getLineCapacityUsages(line, allCapacities)` → `{cargoType : {used, capacity}}` (U:198); `getMaxFrequency(line)` → number (U:206) | **files**. Base uses them only in the GUI. Not run in game: the call that lists the lines failed first, so neither was reached |
| Road speed | `TRANSPORT_NETWORK` component of a segment: `edges[]` each with `speedLimit` (T:1159), `curveSpeedLimit`, `curSpeed` ("for statistics", T:1163, unused) and `transportModes` | **game**: works and is cheap (below) |
| Dead end or connected | `api.engine.system.streetSystem.getNode2StreetEdgeMap()` (S:308) | **files**; used by the town growth control; one street at a node means a dead end (inferred) |
| Lanes | `BASE_EDGE.laneConfigs` (E:106): `speed`, `width`, `forward`, `transportModes`, `offset` (T:5457) | **files** |
| Town-wide | `api.engine.util.town.getTownLineUsage(town)` (U:710), `api.engine.util.computeTownsTrafficSpeedMap(samplesCoefficient)` (U:684) | **files**. Per town only, so no help choosing a street |
| Player vehicles | `api.engine.util.vehicle.getVehicles()` (U:474), `getPosition(vehicle)` (U:459), `getSpeed(vehicle)` (U:455) | **game**: works (187 vehicles). They are not the traffic on town streets: segments whose lane read `curSpeed` at 6 to 10 % of the limit had 0 or 1 player vehicle near them |

## Enumerating entities

- `api.engine.getEntitiesWithComponent(ComponentType.LINE)` raises `Cannot loop over this component type` (a C function error, raised inside `getEntitiesWithComponent`). It blocks only the line list; lines have to come from `lineSystem`. **game**
- Whether `getEntitiesWithComponent` works for `STATION` is not known (the stop search above used `findEntitiesInCircle`).

## Road speed readings

- **Layout** (**game**): a street segment is a `BASE_EDGE` entity with a `TRANSPORT_NETWORK`. Its `edges` holds one record per lane, pedestrian lanes included, so car lanes do not start at index 0: a two-lane street had car lanes at zero-based indices 1 and 2, a four-lane one at 2 to 5. A lane's table position is `index + 1`; `EdgeId.index` is zero-based ("the zero-based index within the `edges` field", T:1201-1212): `getComponent(id.entity, TRANSPORT_NETWORK).edges[id.index + 1]` returns the lane and `edges[id.index]` is `nil` for index 0.
- **Units** (**game**): `speedLimit` 8.33 and 13.89 on the town streets that are signposted 30 and 50 km/h, so metres per second. `curveSpeedLimit` was 160.01 on straight segments and as low as 42 on bends.
- **Free flow** (**game**): lanes with no queue read `curSpeed` of 66 to 67 % of the limit (5.5 of 8.33, 9.2 of 13.89), never near 100 %. One lane in another town read 78 to 83 %. So `curSpeed / min(speedLimit, curveSpeedLimit)` tops out near 0.67 on an empty street.
- **Jams** (**game**): the two directions of a street read separately. On two-lane streets one lane commonly read 0.04 to 0.2 and the other 0.55 to 0.67. On a four-lane street the lanes read 0.61, 0.36, 0.18 and 0.10, falling from one side to the other. Of 14 records of 50 km/h streets near the town centre, 11 had a lowest lane ratio of 0.22 or less.
- **Paused** (**game**): `update` is called with `dt == 0` while the game is paused (several times per 20 s) and every read of the same segment returned identical lane values: 10 reads at one pause and 14 at another, all identical for every segment. The values are frozen while paused and change after unpausing. Between two pauses 55 s of game time apart, the lowest lane ratio of a segment moved by 0.02 at the median and 0.20 at most (the segment at the town centre, 0.37 to 0.17), over the 15 segments read at both.
- **Cost** (**game**): reading 240 `TRANSPORT_NETWORK` components with every lane record (88 segments, 1,020 lane records) took 0.4 to 18 ms in 33 runs: median 1.0 ms, all but two under 9 ms.
- **Not readable** (**game**): `BASE_EDGE.distance` was 0 on every street segment read, so it is no usable length. Street segments have no `NAME` (the name read as nothing for all of them). No vehicle counter on an edge was found.

## Shapes

- `EdgeId` has `entity` (the `TRANSPORT_NETWORK` entity) and `index`. **game** (see above)
- `NAME` component: `Engine.Component.Name.name` (E:797). **game**: absent on streets; stations have names.

## The traffic flow overlay

- The overlay's script (`gui/layers/layer_traffic.tl:18-25`) passes only three colours (jammed, intermediate, fluid) and five levels; the game's compiled code decides the level. No call was found that returns a road's rating or the thresholds. **files**
- Legend, good to bad: dark green, light green, yellow, orange, red. Most roads draw in teal, which is not on the legend; what teal means is not known (it looks like roads without traffic). **game** (seen in the screenshot of the overlay).
- **Whether the lowest lane ratio matches the colours is not established.** A screenshot taken while the game was paused was compared with the lane readings of the town at the two pauses. Nothing in it can be tied to a logged road: the readings carry only a world position, the screenshot's compass direction is unknown, and the best fit of positions to colours (north up, about 2.6 pixels per metre) matches only 8 of 14 roads and is no better than chance for that many roads and settings. What does agree, without being a match: the roads that read below 0.22 are the majority of the logged 50 km/h streets, and the picture shows mostly red and orange streets among its coloured roads, with some yellow and green, and many teal roads.
- **No thresholds can be given.** The only bound is the free-flow ceiling of about 0.67.
- **One test settles it:** pause with the overlay on, click six roads in game (one each of dark green, light green, yellow, orange, red, teal), note each entity id from the debug panel, and log those ids' lane readings at the same pause. Colour against reading per road then gives the thresholds, and whether the minimum, the mean or one direction is used.
- No call was found that returns the player's selection to a game script (searched `engine/system.d.tl`, `engine/util.d.tl`, `engine.d.tl` for "select"), so a script cannot log "the selected road". **files**

Avoid path-finding per street and loops over residents; both are likely too slow (not measured).
