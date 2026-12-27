# Town growth experiment (town-growth-test)

**Experiment, not a feature.** Question: can a town keep gaining buildings while adding no new streets? Method: switch one town's own development off (`makeTownSetDevelopmentActiveCmd false`), then trigger growth from the mod with `makeTownDevelopAtCmd(position, false, true)` along its existing streets. API facts: [`../api/towns.md`](../api/towns.md). Nothing here is tested in game yet.

## Files (`mods/town-rci/danielschaffer_town_rci/content/town_rci/`)

| File | Role |
|------|------|
| `growth_config.tl` | Pure settings. Off by default |
| `growth.tl` | Pure decisions and log text (`tests/growth_spec.lua`) |
| `growth_test.gs.lua`, `growth_test.script.tl` | Game script. The only engine-facing part; the RCI label code is untouched |

The `.gs.lua` resource is registered the way the base `loan.gs.lua` is. Whether the engine finds it in a mod's `content/` folder is **LIVE**: if the log never shows a `TGTEST idle` line, it was not loaded.

## Settings

| Constant | Default | Meaning |
|----------|---------|---------|
| `ENABLED` | `false` | Master switch. `false` restores the town |
| `TOWN_NAME` | `""` | Exact town name; only this town is touched |
| `DEVELOPMENT_OFF` | `true` | `true`: development off, mod drives growth. `false`: development on, extra DevelopAt calls added (comparison) |
| `INTERVAL_DAYS` | `10` | Game days per cycle |
| `BATCH_SIZE` | `5` | DevelopAt calls per cycle, taken in turn along the town's segments |
| `TOWN_RADIUS` | `400` | Metres from the centre within which street segments count |
| `DEVELOP_STREETS`, `UPGRADE_BUILDINGS` | `false`, `true` | DevelopAt arguments |
| `DRIVE_SIZE`, `SIZE_EVERY_N_CYCLES`, `SIZE_STEP`, `SIZE_MAX_GAIN` | `true`, `3`, `0.02`, `0.3` | Raise the town's size factors by 2 % on every third cycle (a size-only cycle, no DevelopAt calls), up to 30 % above the start |

## Behaviour

- On start it records the town's size factors, turns development off if it was on, and then runs a cycle every `INTERVAL_DAYS`.
- Turning `ENABLED` off, changing `TOWN_NAME` or setting `DEVELOPMENT_OFF` false turns development back on (only if the experiment turned it off) and sets the size factors back to the start values.
- Segments are street edges whose midpoint lies within `TOWN_RADIUS` of the town centre, so a nearby town's streets can be counted too. The change between samples is what matters.
- The sample is taken before a cycle's calls, so the effect of a cycle shows in the next line.
- State is saved in the game script state: the town, the first sample, the call counts and whether the mod switched development off.

## Log

Every line starts with `TGTEST`. Per cycle, a sample line (date, kind, development flag, segments, buildings, target and built capacity R/C/I, size factors, calls so far) and a `TGTEST SUMMARY` line comparing the first sample with the latest, ending in a verdict.

| Verdict | Meaning |
|---------|---------|
| `YES: buildings grew with no new street segments` | The idea works |
| `MIXED: ... street segments grew too` | Check whether the streets came in size-only cycles (the size update, not DevelopAt, adds them) |
| `NO: street segments grew without new buildings` | DevelopAt or the size update only built streets |
| `NO GROWTH` | No effect: DevelopAt does nothing with development off, or there is no gap between target and built |
| `NO DATA YET` | No DevelopAt call has been made yet |
