# Depot Test (throwaway)

Test-only mod `danielschaffer_depot_test`. Never merged to main. A depot (industry with output stock of one test cargo, no input), a market (industry with an input stock that consumes it), the test cargo (shown as DIY supplies; classes UNIVERSAL and GOODS, no category) and a game script that logs what the game does, sets each depot's productivity and feeds its hidden trigger stock (one `trigger.cargo` item while any delivery is in the window, else none; the depot's rule consumes one per batch, so with no deliveries it makes nothing) from the planks, bricks, cement and tools delivered to the town industry buildings within 300 m of it (nearest depot only). The rule and its tuning values are in `content/depot_test/depot_rule.tl`, with specs in `tests/`. Every log line starts with `DEPOTTEST` (`grep DEPOTTEST crash_dump/stdout.txt`); the lines are described in `content/depot_test/depot_test.script.tl`.

Both buildings are industry constructions (`isIndustry = true`, menu categories `industries` (only shown in sandbox mode and the map editor) and `road_buildings` with filter `cargo` (the road menu, beside the truck stations)) built with the base game's `industryutil`, in a 22 x 20 m plot with one 15 m entrance stub that snaps to a road like the base truck station's entrance and the road depot (`site.script.lua`), a lane loop inside the plot, and one real cargo terminal (`lane_terminal_output` on the depot, `lane_terminal_input` on the market), so a line should be able to stop at the building itself. Place them at a road. Link beside town-rci: run `just link depot-test-road depot-test` from inside the worktree of that branch (`cd /Users/daniel/Workspace/tv3-line-of-credit/.claude/worktrees/depot-test-road`; the script lists the mods of the checkout it runs in); remove with `just unlink depot-test`. Restart the game fully after a change.

## Seeding test (branch `seeding-test`, never merged)

`seeding_test.script.tl` asks whether a depot, a market or a home swapped to a shop or factory can start a district. Log prefix `TSEED`, last line `TSEED done`. It changes the town for good, so use a save that can be thrown away. It runs by itself; the head of the script lists the steps.

1. In this branch's worktree: `just link seeding-test depot-test`, then restart the game fully.
2. New sandbox game with Depot Test on and Urban Development off (or its growth control off). Pick a town with homes at its edge.
3. Place a test depot and a test market at roads at the same town, more than 250 m apart, each 60 to 250 m from the nearest town building, which must be a home. `TSEED PLACE` lines say what does not fit.
4. Let it run until `TSEED PART 1 done` (about 50 to 90 game days: 4 to 6 minutes at normal speed).
5. Save, quit the game completely, start it, load that save, and run until `TSEED done` (about 5 to 10 game days).

The swaps go through both calls (refresh, replace), each with `playerInitiated` once false and once true, so the balance lines show whether a swap costs money. In the 30-day `LIVE` step the town develops by itself again; compare homes capacity before the swaps and after it to see whether lost homes are rebuilt. Other growth in those days counts too.
