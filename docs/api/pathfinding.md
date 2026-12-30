# Truck routes, route times and the fastest truck

Evidence tags: **files** = read from shipped sources and declarations, not yet run; **game** = tested in a running game; **inferred**.

**game** here means logging-only test builds run on 2026-12-29 in one save (year 2193, 16 towns, light rail mods active). The whole map has 37,583 `BASE_NODE` and street segment entities with about 68,270 truck lanes.

## Route calls

All in `api.engine.util.pathfinding`:

- `findPathNodeToNode(starts : {NodeId}, ends : {NodeId}, modes : {TransportMode})` returns one route as `{{EdgeId, boolean}}` (lane, direction) (**game**, from a game script with `TransportMode.TRUCK`). Many starts and ends still give one route, to one of the destinations (**game**). An empty list means no route (**game**). Every direction flag was `true` in the run.
- It goes by time, not length (**game**): between two towns it took a highway route of 3711 m over a 3154 m one that was 58 s slower by the lane sum. Its routes were 4% and 8% slower by that sum than the quickest route of our own search, so it may weigh more than lane time (**inferred**).
- It returns no time or cost, and takes no vehicle or speed (**files**). Against the route a truck on a line was driving (`MOVE_PATH.path`), between the same two terminals, it used all of the truck's segments on 3 of 5 lines, 26 of 31 on one and 31 of 72 on one; where they differed the truck's route was 3% and 5% longer (**game**).
- It is slow (**game**): 8 to 185 ms a call, growing with distance (about 10 ms within a town, 185 ms for 23.6 km), and 168 ms for a call that found nothing. Too slow for a call per site.
- A step of `MOVE_PATH.path.edges` is not the same shape: `step[1]` was nil and `step.edgeId` holds the `EdgeId` (**game**, five vehicles), though `type.d.tl` declares the same pair as the call's result.
- Nodes near a place: `util.octree.findTransportNetworkNodesInCircle(at, radius)`; calls from the nodes it gave for a town centre worked (**game**). A station terminal: `STATION.terminals[t].vehicleNodeId`; a line stop's `station` and `terminal` are zero-based (**files**). `EdgeId.index` is zero-based too.
- A street segment is a poor start by its own nodes (**game**): calls from `api.type.NodeId.new(segment, i - 1)`, one per entry of the segment's `TRANSPORT_NETWORK.nodes`, found nothing for 35 of 36 segments beside industry, while calls from whole towns worked. Probably because a lane's ends (`lane.conns`) are mostly nodes of the junction entities, not of the segment (**inferred**). Use the segment's `lane.conns`: every segment with a truck lane (233 beside industry in three towns) had a route both ways to every town tried, and no segment without one had any (**game**).
- A call given no start nodes returns an empty list at once (**game**).
- A failed or short call still costs: six calls from one segment took 0.4 to 0.6 s together (**game**).

## A search of your own

Reading every street's truck lanes into a graph and searching it (Dijkstra) took about 500 ms to build for 13,900 lanes and about 45 ms per search over it, in Lua (**game**). One search from a destination, or towards it over the reversed graph, gives a time to every place at once. Every truck lane in that save was `forwardOnly`. These times are from `os.clock`, which counts the whole process's CPU time, so they may be high; plain Lua 5.2 outside the game takes about 60 ms for a search over a made-up graph of 13,900 lanes, so not by much (**inferred**). At 68,273 lanes a search takes about 0.4 s outside the game.

Work in a game script gets little time. A copy of a script doing work only it holds gets about one `update` call in 10 ([game-script-lifecycle.md](game-script-lifecycle.md)): at 30 ms of work per call, 32 searches had not finished in 590 s of game time, and at 150 ms per call the whole map's graph, 25 searches and the reports took 60 calls, 121 s of game time, with no update over 0.17 s (**game**). Work per call, not the graph, is what to size. With 50 ms of work per call (by `os.clock`), the graph of about 68,000 truck lanes and two searches for each of 16 towns took 305 calls and 491 s of game time, the longest 137 ms (**game**).

From the far ends of a segment's lanes to a town 6 km away, the quickest time of such a search and the lane sum of the game's route were within 2.5% of each other (**game**, three segments).

## Adding up a time

Per lane: `geometry.length / min(speedLimit, curveSpeedLimit, truck top speed)`, speeds in m/s (**files**). A junction is a `BASE_NODE` entity with three or more `streetSystem.getNodeStreetSegments`; one with lights has `BASE_NODE_TRAFFIC_LIGHT` (**files**).

Real driving takes longer (**game**, 15 sections of 5 lines, trucks of 90 to 120 km/h): the measured time was 1.11 to 2.08 times the lane sum, 1.45 times in total. Multiplying by 1.43 fits best (median error 6%, worst 31%); adding about 4 s per junction instead fits less well (median 11%); delays per junction and light added nothing on top of the factor. Few of the sections had lights, so their delay is unknown.

Measured times: `transportVehicleSystem.getLineCargoInfo(line, cargo)` has `sectionTimes` (with waiting) and `driveRealSectionTimes` (driving only), in seconds (**game**); it gave the same values for every cargo type id. `TRANSPORT_VEHICLE.sectionTimes` is per vehicle, also in seconds.

## The fastest truck on sale

(**files**; `forEachModelWithMetadata`, `find` and `get` ran from a game script and gave a truck, picked by the cargo types of its compartments, **game**)

- `api.res.modelRep.forEachModelWithMetadata("transportVehicle", fn(name))`, then `modelRep.get(modelRep.find(name)).metadata`: `transportVehicle.carrier` (`ROAD`), `landVehicle.topSpeed` (m/s), `availability.yearFrom` / `yearTo` (0 or less: no limit).
- Road freight vehicle: `transportVehicle.transportModes` holds `TransportMode.TRUCK` (a bus has `BUS`). The files set it by name (`base/model_metadata_util.lua`) and the game's scripts read it back as enum values (**files**, not tested).
- Cargo: `cargoTypeRep.hasCargoType(loadConfig.cargoEntry.cargoTypeSet, cargo)` over `transportVehicle.compartments[].loadConfigs[]`.
- The vehicle store hides a model before `yearFrom` and from `yearTo` on (GUI code, so a game script needs its own test).

### Ignoring availability years

The built-in mod **No End Year** (`urbangames_vehicles_no_end_year`, in the game's `mods/release/`) does this with a `loadModel` modifier that sets `metadata.availability.yearTo = 0` on transport vehicles (**files**). A script that reads `availability` at run time therefore follows it with no extra work. It removes only the end year: `yearFrom` still applies. No other setting that changes availability was found in the game's files or the installed mods.
