# Transport probe (test code, not for merging)

Logs which transport signals a game script can read. Read-only: it sends no commands and changes nothing. Code: `mods/town-rci/danielschaffer_town_rci/content/town_rci/transport_probe.tl`; its only hook is `probe.tick(dt)` at the top of `update` in `town_growth.script.tl`, before the `stopped` check, so it runs with 'Control town growth' on or off. What the signals are, with evidence: [`../api/transport-signals.md`](../api/transport-signals.md).

## In-game test

1. Install the mod from this branch (staging link as usual), load a save with a few towns and some lines. Leave 'Control town growth' as you like.
2. Play ~1 minute: the first snapshot comes ~5 s after the first update, then one every 20 s; the heavy probe at ~15 s.
3. Turn on the traffic flow overlay. Let a few snapshots log, then pause, and wait 40 s. Look at the colours of the roads in the log (below) and note which are empty, flowing and jammed.
4. Unpause, quit, then `grep TPROBE` the latest log (the game's `stdout.txt`/`stdout*.txt`; `just log` shows only errors, so use grep).

## Reading the log

Every line starts with `TPROBE`. `grep TPROBE <log>`.

- `probe started ...`: whether `os.time` and `os.clock` work. Without `os.time` the cadence counts `update` calls (about 60 per second at normal speed).
- `town chosen: <name> ... centre=(x,y)`: the probe town is the one with most buildings. Roads are the street segments within 300 m of its centre.
- `snapshot N day-ms=... paused=... updates(running=a paused=b since last)`: if `paused=true` snapshots appear, the script runs while the game is paused, and the last snapshots show the frozen values. `b` counts `update` calls with `dt == 0`. If none appear after you paused, the last snapshot before the pause is the one to use (`day-ms` stops advancing).
- `road seq=N paused=.. set=near|spread|low|high id=<entity> name=<NAME component or -> tpl=<road template> at=(x,y) <compass> <dist>m from <town> centre len=<m> vehNear=<n> lowestRatio=<r> lanes=<n> L<i>[<modes> cur= lim= crv= r=]...`
  - `set`: `near` = 8 stable roads nearest the centre; `spread` = 6 stable roads spread across the circle (the same ids every snapshot); `low`/`high` = the 3 lowest and highest `lowestRatio` among the other roads in that snapshot.
  - Find a road in game by its position: `at=(x,y)` are world coordinates, and `compass`/`dist` are relative to the town centre. The `name` is whatever the NAME component gives (probably `-` for streets). The entity id shows in the debug panel if you use it.
  - Lane `L<i>`: index in the segment's TRANSPORT_NETWORK edges (zero-based); modes c=car b=bus t=truck m=tram e=electric tram p=person g=cargo; `cur`=curSpeed, `lim`=speedLimit, `crv`=curveSpeedLimit, `r`=cur/min(positive limits). `lowestRatio` is the lowest `r` over the segment's lanes.
  - `vehNear`: player vehicles (from `getVehicles`, by distance to the segment midpoint, reach = half its length + 10 m). It does not see town traffic. `n/a` = not readable.
- `---- heavy probe` block, every 10 minutes:
  - `getStation2edgesMap: N stations, M edge entries; call X ms, counting it Y ms`, a content sample, and `EdgeId lookup: ... edges[index]=... edges[index+1]=...`, which says whether the key can be looked up and if it is zero-based.
  - `stations within 500m ...` then `calculateStationUsage` per stop (up to 8).
  - `lines in the world: N`, then `getLineCapacityUsages` and `getMaxFrequency` for up to 6 lines.
  - `timing run 1..3`: 240 TRANSPORT_NETWORK reads in one step, with every edge record of each segment read.
- `ERR <label>: <message>`: a call that failed; the other probes still run.

Rate: 1 snapshot per 20 s (about 20 lines), heavy probe per 10 min, at most 400 snapshots per session.
