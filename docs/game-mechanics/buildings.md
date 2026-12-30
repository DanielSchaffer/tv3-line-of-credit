# Building type, placement, upgrades and removal

## What is a town building

A building's construction file fixes its land use type (homes, shops, industry), level (1 to 4), plot size and era; building definitions hold no weights and no conditions on street, location, noise or pollution (**files**). `PERSON_CAPACITY.type` is 0/1/2 for homes/shops/industry; the stubs' 1/2/3 is wrong ([`../api/towns.md`](../api/towns.md), **game**). A building never changes type or file by itself: upgrades keep the entity id and change level and capacity in place (**game**, upgrades only; no type change was seen in the 42 upgrades of the second test run, one town).

## Type and placement

Who decides the type of a new building: the place, not the shortage (**game**, one town, two scripted test runs; see [`../api/towns.md`](../api/towns.md) for the call).

- Every one of 55 requested buildings had the type of the building nearest to the requested point, whatever type was short. At the single spot where "nearest" and "most common within 100 m" disagreed, the nearest won. Follow-up requests at a spot gave the same type in 44 of 44 cases.
- With no building within 150 m of the spot, the new building still landed 130 to 258 m away, among existing buildings, and never started a new district.
- Buildings landed 90 to 164 m from the requested point; upgrades 11 to 39 m.
- A placed depot or market does not count as the nearest building: 6 of 6 requests exactly at one (3 each, all three types short) built homes, the type of the nearest town building, 70 to 122 m away (**game**, `TSEED` run in Brading, 2026-12-30).
- Limits: one town, up to 250 m from the nearest building, scripted requests, targets forced by script. Whether the engine's own growth picks types the same way is **inferred**, not seen. In the untouched 21-town run, 33 of 55 new buildings were not typed, so that run does not show it either.
- The base game keeps a district centre per type (`getTownDistrictCenter`), which fits clustering by type (**inferred**). Players report same-type neighbours in TF2 (unconfirmed).

Whether noise, pollution or street type steers what is built where is not shown anywhere in the files; the help text says noise barriers prevent buildings on those road edges (unconfirmed).

## Upgrades

- The scripts never upgrade a building: vanilla growth sends only `makeTownUpdateSizeCmd`, and no shipped script calls `makeTownDevelopAtCmd`, so upgrading and building are engine work (**files**).
- `makeTownDevelopAtCmd(position, developStreets, upgradeBuildings)` is the only call that names upgrades. With `upgradeBuildings` true, a request in the full middle of a homes district upgraded a building (12 of 12 requests, 32 capacity) and built nothing, while requests at the edge of a district built new buildings; upgrades ignored which type was short (**game**, one town; the comparison is across two runs).
- Upgrading seemed to run out: 4 of the 5 requests with no effect were at a building already at level 3 (**game**).
- Does the engine upgrade by itself, and where? Vanilla towns added buildings and removed some without a player or script acting (**game**), but no building was seen replaced on its plot, and growth inside existing buildings was not separated out. Open question 1 in the [index](README.md).
- With development off, the engine still obeys develop calls (**game**); that it makes no upgrades or buildings on its own then is **inferred**.

## Target level (density)

Target capacities are tables `[type 1..3][level 1..4]`, and the level mix is steered by custom distribution weights per type (`makeTownCustomDistributionWeightsCmd`, **files**). Nothing in the files says what the default mix is or whether location (centre, edge, street) changes it. Observed upgrades were in district middles and new buildings at edges, which suggests density rises towards the centre (**inferred**; open question 2).

## Historic preservation and blocking

`TOWN_BUILDING.blockedDevelopment` is set with `makeTownBuildingSetBlockedDevelopmentCmd` (the "Historic Preservation" checkbox in the building window: "Preserves the appearance of the building but it can still level up"). Whether it blocks removal is not stated (**files**).

## Removal

Vanilla towns removed 13 buildings against 55 added in the 21-town run (**game**). The trigger is engine code and unknown. A building replaced on its plot was not seen.

## Placing a building by script

No command creates a town building with a town and parcels; `createProposalReplaceConstruction` could swap a file on an existing building. Neither was tested in game (**files**). Details: [`../api/towns.md`](../api/towns.md).

A swap to another type (the first shop or factory of a new district) is what the `TSEED` test tries (`mods/depot-test/`, `seeding_test.script.tl`, branches `seeding-test` and `seeding-test-fix`). Its first run made no swap, because the calls were given wrong names and ids ([`../api/builder-proposals.md`](../api/builder-proposals.md), "Swapping a construction's file by script"; **game**). Known from the files so far, none of it seen in game on a town building:

- Shipped mission scripts swap a construction for another file with both calls, `refreshConstruction(entity, file)` (`mission/tasks/utility/substitute_constructions.tl`) and `createProposalReplaceConstruction(entity, params, file)` (`landmark_requirements.tl`), sent with `makeWorldBuildProposalCmd` (**files**). None of them does it to a town building.
- The construction file sets a town building's type; its capacity and cargo needs come from the construction's params (`capacity`, `cargoTypes`; `townbuildingutil.lua`) (**files**). So if `refreshConstruction` keeps the params, a home swapped to a shop keeps the home's capacity and cargo needs (**inferred**). `createProposalReplaceConstruction` takes new params, so the needs of the new type (`TOWN.cargoNeeds[type + 1]`) can be passed.
- A town building's construction reports a cost of 1000 and a bulldoze cost of 100 (`townbuildingutil.lua`, **files**). Whether the player pays for a swap is open.
