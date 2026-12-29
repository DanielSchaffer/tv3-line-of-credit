# Truck routes, route times and the fastest truck

Evidence tags: **files** = read from shipped sources and declarations, not yet run; **game** = tested in a running game; **inferred**.

**game** here means two runs of test builds on branch `route-times-test` (2026-12-29, one save in year 2193 with 16 towns). The first read only the streets around two towns (about 13,900 truck lanes); the second read the whole map: 37,583 `BASE_NODE` and street segment entities with 68,273 truck lanes. The second run's searches did not finish, so it gave no route times.

## Route calls

All in `api.engine.util.pathfinding`:

- `findPathNodeToNode(starts : {NodeId}, ends : {NodeId}, modes : {TransportMode})` returns one route as `{{EdgeId, boolean}}` (lane, direction) (**game**, from a game script with `TransportMode.TRUCK`). Many starts and ends still give one route, to one of the destinations (**game**). An empty list means no route (**game**). Every direction flag was `true` in the run.
- It goes by time, not length (**game**): between two towns it took a highway route of 3711 m over a 3154 m one that was 58 s slower by the lane sum. Its routes were 4% and 8% slower by that sum than the quickest route of our own search, so it may weigh more than lane time (**inferred**).
- It returns no time or cost, and takes no vehicle or speed (**files**). Whether it matches the route a truck on a line takes (`MOVE_PATH.path`): open.
- It is slow (**game**): 8 to 185 ms a call, growing with distance (about 10 ms within a town, 185 ms for 23.6 km), and 168 ms for a call that found nothing. Too slow for a call per site.
- A step of `MOVE_PATH.path.edges` is not the same shape: `step[1]` was nil in all five vehicles read (**game**), though `type.d.tl` declares the same pair. It is probably a record with `edgeId` and `dir` (**inferred**).
- Nodes near a place: `util.octree.findTransportNetworkNodesInCircle(at, radius)`; calls from the nodes it gave for a town centre worked (**game**). A station terminal: `STATION.terminals[t].vehicleNodeId`; a line stop's `station` and `terminal` are zero-based (**files**). `EdgeId.index` is zero-based too.
- A street segment is a poor start by its own nodes (**game**): calls from `api.type.NodeId.new(segment, i - 1)`, one per entry of the segment's `TRANSPORT_NETWORK.nodes`, found nothing for 35 of 36 segments beside industry, while calls from whole towns worked. Probably because a lane's ends (`lane.conns`) are mostly nodes of the junction entities, not of the segment (**inferred**). Use the segment's `lane.conns`.
- A failed or short call still costs: six calls from one segment took 0.4 to 0.6 s together (**game**).

## A search of your own

Reading every street's truck lanes into a graph and searching it (Dijkstra) took about 500 ms to build for 13,900 lanes and about 45 ms per search over it, in Lua (**game**). One search from a destination, or towards it over the reversed graph, gives a time to every place at once. Every truck lane in that save was `forwardOnly`. These times are from `os.clock`, which counts the whole process's CPU time, so they may be high; plain Lua 5.2 outside the game takes about 60 ms for a search over a made-up graph of 13,900 lanes, so not by much (**inferred**). At 68,273 lanes a search takes about 0.4 s outside the game.

Work in a game script gets little time. The copy of the script doing the work got 283 `update` calls in 590 s of game time, one in about 10 ([game-script-lifecycle.md](game-script-lifecycle.md)), so at 30 ms of work per call its 32 searches had not finished when it stopped (**game**). Reading the whole map's lanes was done within 47 calls at that budget (**game**). Work per call, not the graph, is what to size.

## Adding up a time

Per lane: `geometry.length / min(speedLimit, curveSpeedLimit, truck top speed)`, speeds in m/s (**files**). A junction is a `BASE_NODE` entity with three or more `streetSystem.getNodeStreetSegments`; one with lights has `BASE_NODE_TRAFFIC_LIGHT` (**files**).

Real driving takes longer (**game**, 15 sections of 5 lines, trucks of 90 to 120 km/h): the measured time was 1.11 to 2.08 times the lane sum, 1.45 times in total. Multiplying by 1.43 fits best (median error 6%, worst 31%); adding about 4 s per junction instead fits less well (median 11%); delays per junction and light added nothing on top of the factor. Few of the sections had lights, so their delay is unknown.

Measured times: `transportVehicleSystem.getLineCargoInfo(line, cargo)` has `sectionTimes` (with waiting) and `driveRealSectionTimes` (driving only), in seconds (**game**); it gave the same values for every cargo type id. `TRANSPORT_VEHICLE.sectionTimes` is per vehicle, also in seconds.

## The fastest truck on sale

(**files**; the calls ran and found a truck in the run, **game**)

- `api.res.modelRep.forEachModelWithMetadata("transportVehicle", fn(name))`, then `modelRep.get(modelRep.find(name)).metadata`: `transportVehicle.carrier` (`ROAD`), `landVehicle.topSpeed` (m/s), `availability.yearFrom` / `yearTo` (0 or less: no limit).
- Cargo: `cargoTypeRep.hasCargoType(loadConfig.cargoEntry.cargoTypeSet, cargo)` over `transportVehicle.compartments[].loadConfigs[]`.
- The vehicle store hides a model before `yearFrom` and from `yearTo` on (GUI code, so a game script needs its own test).

### Ignoring availability years

The built-in mod **No End Year** (`urbangames_vehicles_no_end_year`, in the game's `mods/release/`) does this with a `loadModel` modifier that sets `metadata.availability.yearTo = 0` on transport vehicles (**files**). A script that reads `availability` at run time therefore follows it with no extra work. It removes only the end year: `yearFrom` still applies. No other setting that changes availability was found in the game's files or the installed mods.
