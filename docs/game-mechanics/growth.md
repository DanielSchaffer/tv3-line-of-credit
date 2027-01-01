# Growth and targets

A town grows by raising a **target capacity** per land use (homes, shops, industry). The engine then builds or upgrades buildings towards it. The script half is readable; the building half is not (see [buildings.md](buildings.md)).

## Experience and level (files)

`game_mechanics/towns/town_growth.script.tl`, `town_cargo_util.tl`, `town_growth_config.res.lua`.

- Experience (XP) is added only while the town's `developmentActive` is true.
- The town window's "Earned Last Year" shows the town's log book of experience (cargo and passengers, by tier), which is written beside the experience itself, not the experience ([`../api/towns.md`](../api/towns.md#town-growth-experience-and-development-commands)).
- Each cargo item delivered to a town building adds 10 XP, and each passenger arriving by line at a town building adds 5, multiplied by `2^tier`. Cargo tier comes from the cargo's category. Passenger tier is 0 within one town, 1 from a neighbour town and 2 from further away.
- The sum is multiplied by the town's XP factor: its growth level (see below) mapped to 0, 0.2, 0.4, 0.6, 0.8, 1.0 for VeryPoor to Excellent, times `1 + xpIncrease` from nearby constructions' `town_growth` metadata ([`../api/towns.md`](../api/towns.md)).
- Level 1 is below 1000 XP. Each next level costs 1.5 times the previous one. A new town's start level is set from its `initialLandUseCapacities[1]` (above 100, 150, 200 gives level 2, 3, 4).
- Growth factor = cubic in `(level + 1 - startLevel + fraction)`, with factor 1 at the start level.

## Target capacity (files)

- Each update the script computes `newSum = sum(initialLandUseCapacities) x factor` and compares it with the current `sum(initial[i] x sizeFactors[i])`. Only when the integer part rises is the extra capacity distributed; the new `sizeFactors` are then sent with `makeTownUpdateSizeCmd(town, factors, false)`. When nothing rises it sends the unchanged factors anyway.
- The extra is split by **usage**: homes by the mean of passenger line usage (times 2, capped at 1) and the passenger/cargo supply ratio; shops and industry by supply over demand of their cargo (see [cargo.md](cargo.md)). Weights are the usages divided by their total. A type with no demand gets usage 0; with no usage at all nothing is added.
- Limits on the split: every type keeps at least `economy.townDevelopment.townGrowthMinDistrictFraction` (value not found in the files); a type's share is damped from 40 % and capped at 50 % of the town's capacity, and damped from 32 % and capped at 40 % of all towns' capacity on the map.
- The target is therefore the town's initial capacities times level factors. The game's target follows `initialLandUseCapacities x sizeFactors`; in an untouched town built capacity tracks it. **game** (21 towns, February to September 2005, nothing changed by the player: every town ended within about 5 % of its target, most within 2 %; `initialLandUseCapacities` never changed).

## Growth level (files)

`town_util.calculateGrowthLevelMultiplier`: `authorityFactor x suppliesFactor`, where authorityFactor is the town's authority score (the lowest of the six [ratings](ratings.md)) in sixths, and suppliesFactor is the delivery rating level (plus 1) over 6, or 0 when nothing is delivered at all. The product maps to six levels through geometric thresholds (weights `1.4^i`), so poor levels are wide. A town with no deliveries gets VeryPoor and gains no XP.

## Measured pace (game)

Same 21-town run: 55 buildings added and 13 removed in total. The busiest town (level 8) went from 1132 to 1162 capacity with 15 added and 5 removed. The 9 towns whose factor stayed at 1.0 did not change at all. New buildings were more often away from the centre than the town's buildings as a whole (Plainfield median 255 m against 200 m), but none landed beyond the existing edge. Limits: one save, one year, no player action.

## Writing the target

`makeTownSetInitialLandUseCapacitiesCmd` and the effect of `makeTownDevelopAtCmd` on the initial capacities are in [`../api/towns.md`](../api/towns.md).
