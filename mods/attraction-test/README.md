# Attraction Test (throwaway)

Not for release. Three placeholder attractions (a fountain on a plot that snaps to a road) with `COMMERCIAL` person capacity 32, and a script that logs who visits them. It changes nothing in the towns. What it tests: [`docs/game-mechanics/visitors.md`](../../docs/game-mechanics/visitors.md).

| Road menu entry | Weight | Walking and driving |
|---|---|---|
| Test attraction A | 1 | allowed |
| Test attraction B | 2 | allowed |
| Test attraction C | 2 | not allowed |

`content/attraction_test/attraction_test.script.tl` describes its log lines (prefix `ATTRACT`, a report at loading and then every 10 game days). Finished landmarks are logged too.

Known limits, accepted for a test:

- Towns grow during the run, so compare with a town without an attraction. The resident sample grows with the town.
- Arrivals count shop visits only. Arrivals at an attraction since the last report are lost if it is demolished.
