# Depot Test (throwaway)

Test-only mod `danielschaffer_depot_test`. Never merged to main. A depot (industry with output stock of one test cargo, no input), a market (industry with an input stock that consumes it), the test cargo (classes UNIVERSAL and GOODS, no category) and a game script that logs what the game does. Every log line starts with `DEPOTTEST` (`grep DEPOTTEST crash_dump/stdout.txt`); the lines are described in `content/depot_test/depot_test.script.tl`.

Both buildings are industry constructions (`isIndustry = true`, menu category `industries`) built with the base game's `industryutil`, without terminals: a station of your own has to reach them. Link beside town-rci: run `just link worktree-depot-test depot-test` from inside the worktree of that branch (the script lists the mods of the checkout it runs in, so it does not find `depot-test` from another checkout); remove with `just unlink depot-test`.
