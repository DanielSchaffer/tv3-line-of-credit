# People, shop destinations and attractions

What people travel for, and what a building other than a town's own needs to get visitors. Tags as in the [README](README.md). Nothing here has been tested in a game yet; the throwaway mod [`attraction-test`](../../mods/attraction-test/README.md) is built to do that.

## What people travel for

- A person cycles home, shop, home, work (**files**: `base/strings/en/LC_MESSAGES/base.mo`). There is no leisure trip.
- `SIM_PERSON.destinations` is home, shop, work, with `moveModes` and `travelTimes` in the same order; `LandUseType` has only `RESIDENTIAL`, `COMMERCIAL` and `INDUSTRIAL` (**files**: `engine.d.tl`, `type.d.tl`). That a mod cannot add a fourth is **inferred**.
- No command was found that creates people or sets a chosen destination. The debug command `makeSimPersonSetStateCmd` only offers state changes such as "go shopping" (**files**: `gui/debug_panel/make_entity_debug_panel.tl`).

## Attractions are shop destinations

- A construction's subconstruction gets visitors through `personCapacity = {type="COMMERCIAL", capacity, destinationWeight, disallowedMoveModes}`. Finished landmarks set 8 to 32, shown as "Visitors" (**files**: `landmarks/landmark_util_serialized.tl`); campaign missions 6 (school, 32), 7 (park and oval, 32) and 8 (grandstand, 100) do the same.
- Industries and the mission 6 school use weight 2 and disallow `WALK` and `DRIVE`, so only lines bring people (**files**: `industries/industryutil.lua`). That weight 2 draws more people than weight 1 is **inferred** from the name.
- The engine's target data has free capacity, weight, and reachability on foot, by car and by line for each destination (**files**: `TargetDataEntry` in `type.d.tl`). How it chooses among them is compiled code.
- **Inferred**: visitors are shopping trips taken from shops, not extra trips, and the town's shop capacity, growth target and cargo needs, which count town buildings, stay as they were.
- Arrivals there, and trips home from there, earn the town no experience (**files**: `game_mechanics/towns/town_growth.script.tl`).

## Reading visitors in a script

All **files**:

- The `PERSON_CAPACITY` component is on the subconstruction entity, which is also the entity in `destinations`. `streetConnectorSystem.getConstructionEntityForSubconstruction(e)` gives the construction, and `getConstructionClosestTown(construction)` the nearest town. A town building has both `PERSON_CAPACITY` and `TOWN_BUILDING`.
- The game refuses to loop over `PERSON_CAPACITY`; how to find these entities is under [Entity lookup](../api/game-script-lifecycle.md#entity-lookup).
- `simPersonSystem.getSimPersonsForDestination(e)` lists everyone assigned to a building, wherever they are now; the game's windows show its length over the capacity as occupancy.
- Event `OnToArriveAtDestination` (id `SimPersonSystem`) carries `param.entities`, the people arriving; `lastMoveMode` says how they came. It also fires for trips home, so compare `targetOrAtEntity` with `destinations[2]` to count shop visits only.
- `industry_workers.script.tl` treats any non-town building visited by line as an industry, and may send it a stock list modifier command when half full. Finished landmarks, which have no stocks either, take the same path, so this is presumably harmless (**inferred**).
