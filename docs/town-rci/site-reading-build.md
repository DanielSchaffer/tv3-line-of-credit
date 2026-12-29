# Site-reading test build (branch `site-reading`, not for merging as is)

Logs what a mod could use to steer where homes, shops and industry are built, for one town per run, with the prefix `TSITE`.

**Read only.** The script sends no command. `town_growth.gs.lua` is not in this build, so the growth control does not run, whatever its option says; its modules and specs stay. The bars on the town labels work as usual. Files: `site_reading.gs.lua`, `site_reading.script.tl` (engine, run against a fake API by `site_reading_wiring_spec.lua`) and `site_reading.tl` (pure, `site_reading_spec.lua`).

**Town.** The one with the most industrial cargo supplied; ties go to the most industry buildings in a freight catchment, then to the most shop cargo supplied. Stations are searched up to 400 m beyond the town's farthest building.

**Readings.** 8, one every 7 game days, the first at once. The first and last are full; the others read only industry and shop buildings. Items delivered to each building are counted from `OnCalcTicketPrice` since the start.

| Lines | Content |
|---|---|
| `TOWN` | the town picked and the next four candidates |
| `READING` | reading number, full or consumers only, game date |
| `SETTINGS`, `TOWNRATING` | noise, pollution and traffic sensitivity in effect, town-wide noise and pollution in dB, cached ratings |
| `NOISE` | spread of noise and pollution (`Avg`: `useAverage = true`; `Now`: `false`) at the town's buildings and at possible sites; `noEmission` points are counted as 0 dB |
| `SITE` | up to 12 possible sites, quietest, spread and loudest: values, buildings within 150 and 300 m, working passenger stops within 300 m, stations the catchment map gives for the site's street |
| `NEARALL` | spread over all sites of the homes, shops, industry and passenger stops within 300 m |
| `STATION`, `LINE` | each station and what it catches; each of its lines, with `working` = two or more stops, a vehicle not stopped by the player and no path problem |
| `BUILDING`, `TALLY`, `TOWNSUPPLY` | industry and shop buildings: consumption rate, stored cargo and delivered items, by whether a freight catchment with or without a working freight line holds them |
| `COST` | milliseconds per kind of reading and how many things it read |
| `ERROR` | a reading that failed |

A possible site is a point 20 m to either side of the middle of a street segment with no town building within 15 m; other constructions there are not checked. Distances are straight lines, not walking distances.
