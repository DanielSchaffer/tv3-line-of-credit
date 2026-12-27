# Transport probe (test code, not for merging)

Logs how full the public transport stops of one town are over time, which lines serve them, and what sampling costs. Read-only: it sends no commands and changes nothing. Code: `mods/town-rci/danielschaffer_town_rci/content/town_rci/transport_probe.tl`; its only hook is `probe.tick(dt, state)` at the top of `update` in `town_growth.script.tl`, so it runs with 'Control town growth' on or off. The calls it uses, each marked tested or only read from the files: [`../api/transport-signals.md`](../api/transport-signals.md) (tested 2026-12-27) and [`../api/transport-stops-lines.md`](../api/transport-stops-lines.md) (files only until this test has run). The earlier road-speed logging is gone: it was answered.

## What it does

- **Probe town**: the town with most buildings, chosen once per session (ties to the lower entity id) and never changed. Stops are the `STATION` entities within 500 m of its centre.
- **Only stops with a working line are tracked.** A stop is working when at least one line stopping there has at least 2 stops, a vehicle that is not stopped by the player and has a path, and no `NO_PATH`, `ZERO_OR_ONE_STATION` or `INCOMPATIBLE_STATIONS` problem. Every stop logs once when first seen (`WORKING, tracked` or `SKIPPED` with the reason: `no line`, or the broken lines with why), and again whenever it changes between working and not working. Health is rechecked every 10 s of game time.
- **Sampling**: every 2 s of *game* time, `calculateStationUsage` per working stop (used = `totalUsed`, capacity = `terminalCapacity`, full = `overflow > 0` or used at or over capacity) and the waiting passengers (`getCargoQualityDataAtStation`). `dt == 0` (paused) adds nothing and game time does not advance, so speed and pauses do not change the cadence per game second. A sample stands for at most 6 s.
- **Copies**: game scripts run in 10 to 14 Lua states, each with its own copy of the probe. Every line carries `c=<tag>`; each copy samples and logs on its own. Pick one tag from a `copy started` line and `grep "TPROBE c=<tag>"`. Raw series are logged only by copies whose tag hashes even.

## In-game test

1. Install the mod from this branch (staging link as usual). Use a save with a town with several stops and lines. In range of that town's centre (500 m), if easy: one stop with no line, and one stop whose line is broken (for example every vehicle stopped with the stop button, or a line with one stop). A light rail or tram line and a train line through the town help.
2. 'Control town growth': on gives the best check of whether copies share `state:get()`; off is fine otherwise.
3. Load the save and play at speed 1 for 15 minutes (3 short windows if game time runs about as fast as real time; the `short window` line says how much real time passed against game time). Then 5 minutes at the highest speed, then pause for 1 minute, then unpause for a minute. During the first part, change the broken line (start the vehicles again) to see a `changed ... -> working` line.
4. Quit and `grep TPROBE` the latest game log (`stdout.txt`; `just log` shows only errors). Send the grep output, or the lines of one tag.

## Reading the log

All lines `TPROBE c=<tag> ...`.

- `copy started`: os.time/os.clock availability, game ms, day length, sample cadence. `state check`: a fingerprint of `state:get()`; the same values from several tags at the same game time (they should change when the growth control visits towns) mean the state is shared. It repeats every long window.
- `town chosen`: town, buildings, centre. If two tags chose different towns, say so.
- `stop <id> <name> kind=pax|cargo|pax+cargo: WORKING, tracked | SKIPPED, not tracked (lines=n) -> <reason>`, and `stop ... changed ...` lines.
- `line <id> ...`: once per line: stops, health, mode union, vehicle count, `isLightrail(true/false/unreadable, read at ...)`, model `filterTags`, capacity per vehicle, `stopsInProbeTown`, `otherTowns`, `townsServed`, `allStopsInOneTown`, `capacityUsages`, `maxFrequency`, and its time in ms.
- `raw stop=<id> t=.. step=2s used/capacity[pPassengers]: ...`: samples of one minute, for the first 3 stops during the first 10 game minutes and for any minute with a full reading (at most 60 per copy).
- `stopwin win=short|long t=[a..b] stop=.. samples= covered= mean= max= capMean= overShare= longestFull= last=used/cap lastOver= pax(mean max last)`: per stop and window (short 5 game minutes, long 30). `mean` and `overShare` are weighted by game time; `last` is the single latest reading, to compare with the tracked values. `longestFull` counts consecutive samples at or over capacity.
- `cost t=[..]`: sampling passes, ms per pass and per stop sample, per game minute, health check cost, and an estimate for all towns (station groups with line stops in the world times the cost per stop). `world:` gives those counts and what the two map calls cost. All per copy: multiply by the number of copies for the real load.
- `ERR <label>: <message>`: a call that failed (once per distinct message).

Volume: about one line per working stop per 5 game minutes per copy, plus the raw lines.
