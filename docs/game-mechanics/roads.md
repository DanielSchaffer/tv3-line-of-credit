# Roads

- Town street layout is native (`UrbanSim/TownDeveloper.cpp`); no block size, spacing, segment length or intersection setting is in the files. `townDevelopInterval` (60) and the street angle ranges (0) are set in `base/mod.script.tl` (**files**).
- Streets are added both by `makeTownUpdateSizeCmd` (sent every update by the base growth script) and by `makeTownDevelopAtCmd` with `developStreets` true (**files**; the first is inferred from observed street growth below).
- Measured: with the base growth script alone, 4 of 21 towns gained 2 to 7 street segments within 1000 m in 8 months, a fifth gained 1 by October (**game**, one save). With a script building by `makeTownDevelopAtCmd(…, false, …)` and the game's own growth off, the street count did not change in 20 of 21 towns; the exception got 10 segments in the same days a new industry spawned and was connected, so new industries add roads whatever towns do (**game**; the link to the industry is inferred from timing).
- `BaseEdge.roadDevelopmentLocked` is documented as preventing towns from updating or extending that road. The in-game Locking Tool sets it and also makes the road player owned, with upkeep (**files**). Whether a script-set lock holds, and whether buildings still fill in along locked roads, is untested.
- No field links a street to its town. How to find a town's streets: [`../api/towns.md`](../api/towns.md).

## Which streets take trucks and buildings

A street segment (`BASE_EDGE_STREET`) need not be a road:

- The tram track templates (`street/tram/`) and the airport runway and taxiway templates are streets with no truck lane, and tram track has no sidewalk. So are the light rail tracks of the mod Ultimate Light Rail (`mrnickert_ultimate_metro`, `lightrail_*`): `roadType = "STREET"`, tram lanes only (**files**). For `street/tram/tram_new` the lanes allow `TRAM` and `ELECTRIC_TRAM` only (**game**).
- Of 360 segments nearer to industry than to any other building in three towns of a save with that mod, 127 had no truck lane, and all of them were `street/tram/tram_new` in tunnels. The other 233 were ground-level segments of `street/town/` templates, each with a route both ways to every destination tried (**game**).
- `BaseEdge.type` is `NORMAL`, `BRIDGE` or `TUNNEL` (`api.type["enum"].BaseEdgeType`); the game's own `town_util.tl` tells tunnels apart this way (**files**). A script reads it, and `BaseEdge.roadTemplate` gives the template's name; a tunnel segment keeps its x and y, so a search by distance on the map finds tunnels under buildings (**game**; no bridge or road tunnel turned up in that run).
- A parcel is a place beside a street where a town building can stand; `Parcel.streetSegment` names its segment (**files**). Whether tunnels, bridges, highways or tram track have any has not been tried. Reading a segment's parcels with `parcelSystem.getParcelData` can crash the game ([`docs/api/towns.md`](../api/towns.md)).
