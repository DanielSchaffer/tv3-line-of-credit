# Truck routes, route times and the fastest truck

Evidence tags: **files** = read from shipped sources and declarations, not yet run; **game** = tested in a running game; **inferred**.

No path-finding call has been run in game yet. Branch `route-times-test` holds a logging-only build that measures what is marked open below.

## Route calls

All in `api.engine.util.pathfinding` (**files**):

- `findPathNodeToNode(starts : {NodeId}, ends : {NodeId}, modes : {TransportMode})` returns one route as `{{EdgeId, boolean}}` (lane, direction). Many starts and ends still give one route. An empty list means no route. Base mission scripts call it, one with `TransportMode.TRUCK`, so a game script can.
- It returns no time or cost, and takes no vehicle or speed. Whether it minimises time or length, and whether it matches the route a truck on a line takes (`MOVE_PATH.path`): open.
- Nodes for a segment: `api.type.NodeId.new(segment, i - 1)` for each entry of its `TRANSPORT_NETWORK.nodes`. Nodes near a place: `util.octree.findTransportNetworkNodesInCircle(at, radius)`. A station terminal: `STATION.terminals[t].vehicleNodeId`; a line stop's `station` and `terminal` are zero-based. `EdgeId.index` is zero-based too.

## Adding up a time

Per lane: `geometry.length / min(speedLimit, curveSpeedLimit, truck top speed)`, speeds in m/s (**files**; the sum ignores acceleration, queues and junction delay, **inferred**). A junction is a `BASE_NODE` entity with three or more `streetSystem.getNodeStreetSegments`; one with lights has `BASE_NODE_TRAFFIC_LIGHT` (**files**). Measured times to compare with: `TRANSPORT_VEHICLE.sectionTimes`, and `transportVehicleSystem.getLineCargoInfo(line, cargo)` (`sectionTimes`, `driveRealSectionTimes`); units not stated (**files**).

## The fastest truck on sale

(**files**)

- `api.res.modelRep.forEachModelWithMetadata("transportVehicle", fn(name))`, then `modelRep.get(modelRep.find(name)).metadata`: `transportVehicle.carrier` (`ROAD`), `landVehicle.topSpeed` (m/s), `availability.yearFrom` / `yearTo` (0 or less: no limit).
- Cargo: `cargoTypeRep.hasCargoType(loadConfig.cargoEntry.cargoTypeSet, cargo)` over `transportVehicle.compartments[].loadConfigs[]`.
- The vehicle store hides a model before `yearFrom` and from `yearTo` on (GUI code, so a game script needs its own test).

### Ignoring availability years

The built-in mod **No End Year** (`urbangames_vehicles_no_end_year`, in the game's `mods/release/`) does this with a `loadModel` modifier that sets `metadata.availability.yearTo = 0` on transport vehicles (**files**). A script that reads `availability` at run time therefore follows it with no extra work. It removes only the end year: `yearFrom` still applies. No other setting that changes availability was found in the game's files or the installed mods.
