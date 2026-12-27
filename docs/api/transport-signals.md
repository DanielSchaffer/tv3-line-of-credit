# Transport data a game script can read

Evidence tags: **files** = read from the game's API declarations (`api/tealdef/api/` in the install: U = `engine/util.d.tl`, S = `engine/system.d.tl`, T = `type.d.tl`, E = `engine.d.tl`) and base scripts, not run; **game** = tested in a running game. Nothing on this page is tested in game yet (read 2026-12-27); the probe in the `transport-probe` branch of this repo is meant to settle the open points. "Unused" means no base script calls it.

| Signal | Calls | Evidence and notes |
| --- | --- | --- |
| Stops that reach a street | `api.engine.system.catchmentAreaSystem.getStation2edgesMap()` → `{station : {{EdgeId, integer}}}` (S:447, unused). Also `getEdge2stationsMap` (the reverse) | **files**. Whole world at once, so cache it. The integer is probably a distance. Size, time and whether `EdgeId` keys can be looked up: open |
| Room at a stop | `api.engine.util.station.calculateStationUsage(station)` → `{totalUsed, overflow, poolCapacity, terminalCapacity}` (U:546) | **files**; base game scripts call it |
| Room on a line | `api.engine.util.line.getLineCapacityUsages(line, allCapacities)` → `{cargoType : {used, capacity}}` (U:198); `getMaxFrequency(line)` → number (U:206) | **files**. Base uses them only in the GUI; expected to work in a game script, not tried |
| Road speed | `TRANSPORT_NETWORK` component of a segment: `edges[]` each with `speedLimit` (T:1159), `curveSpeedLimit`, `curSpeed` ("for statistics", T:1163, unused) and `transportModes` | **files**. Cheap. Units, smoothing, and what an empty road reads: open. No vehicle counter on an edge was found |
| Dead end or connected | `api.engine.system.streetSystem.getNode2StreetEdgeMap()` (S:308) | **files**; used by the town growth control; one street at a node means a dead end (inferred) |
| Lanes | `BASE_EDGE.laneConfigs` (E:106): `speed`, `width`, `forward`, `transportModes`, `offset` (T:5457) | **files** |
| Town-wide | `api.engine.util.town.getTownLineUsage(town)` (U:710), `api.engine.util.computeTownsTrafficSpeedMap(samplesCoefficient)` (U:684) | **files**. Per town only, so no help choosing a street |
| Vehicles | `api.engine.util.vehicle.getVehicles()` (U:474), `getPosition(vehicle)` (U:459), `getSpeed(vehicle)` (U:455) | **files**. Player vehicles; town traffic is not in this list (inferred from the name) |

## Shapes

- A `BASE_EDGE` entity (a street or track segment) usually also has `BASE_EDGE_STREET` and a `TRANSPORT_NETWORK` (E:98). The component's `edges` holds one `Edge` per lane or direction, including pedestrian lanes, told apart by `transportModes` (keys are `api.type.enum.TransportMode` values: `CAR`, `BUS`, `TRUCK`, `TRAM`, `PERSON`, ...). **files**
- `EdgeId` has `entity` (the `TRANSPORT_NETWORK` entity) and `index`, "the zero-based index within the `edges` field" (T:1201-1212). A Lua table index is `index + 1` (inferred). **files**
- `findEntitiesInCircle(Vec2f, radius, componentType)` (U:343) finds entities by position for a component type; it is used with `BASE_EDGE` by the growth control. Whether it also works for `STATION` or `LINE` is open.
- `NAME` component: `Engine.Component.Name.name` (E:797). Whether streets have one is open.

## The traffic flow overlay

- The game's compiled code colours the roads (inferred). The script (`gui/layers/layer_traffic.tl:18-25`) passes only three colours (jammed, intermediate, fluid) and five levels; no call was found that returns a road's rating or the thresholds. **files**
- Closest readable value: the lowest `curSpeed / min(speedLimit, curveSpeedLimit)` over a road's vehicle lanes. That the overlay uses it is a guess.
- How an empty road reads is unknown. If it reads 0 with no vehicles on it, treat it as free-flowing, as the overlay appears to.
- One check in game settles it: pause with the overlay on, log `curSpeed`, both limits and the vehicle count for an empty, a flowing and a jammed road, and compare with the colours (the probe does this).
- No call was found that returns the player's selection to a game script (searched `engine/system.d.tl`, `engine/util.d.tl`, `engine.d.tl` for "select"), so a probe cannot log "the selected road". **files**

Avoid path-finding per street and loops over residents; both are likely too slow (not measured).
