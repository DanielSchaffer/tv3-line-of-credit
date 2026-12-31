# Ratings

Six ratings, each 0 to 1, are cached per town (`townState.cachedRatings`). The **authority score is the lowest of the six**; it gives the growth level and hence the XP factor ([growth.md](growth.md)). So a rating affects growth only while it is the worst one. All **files** (`town_util.tl`, `emission/emission_config.tl`) unless noted. Player sensitivity settings and their multipliers: [`../api/towns.md`](../api/towns.md). A sensitivity of Off returns a rating of 1.

| Rating | Computed from |
|--------|---------------|
| Reputation (`urban_care`) | Event penalties (for example severed main connections) recovering over time; see [Reputation](#reputation) |
| Traffic (`traffic_congestion`) | The engine's per-town traffic speed (`computeTownsTrafficSpeedMap`), raised to the sensitivity, plus the nearby constructions' `trafficRatingIncrease`, clamped to 0..1 |
| Happiness (`people_happiness`) | Share of unhappy people among those travelling in, to, from the town (at least 15 counted), rescaled between boundaries set by the sensitivity |
| Delivery (`cargo_delivery`) | Share of on-time deliveries over the last half year (at least 10 counted), rescaled the same way |
| Noise | Mean noise in dB, sampled at the town's buildings, mapped linearly from 65 dB (rating 1) to 80 dB (rating 0) |
| Pollution | Mean pollution over the town's area in grid cells, in dB, mapped from 60 dB (1) to 74 dB (0). The area is clamped to 5 to 10 km² unless emissions are normalised on productivity |

- Sensitivity shifts noise and pollution by `10 x log10(sensitivity)` dB, applied only when the rating is computed (**files**). Checked in one town at noise sensitivity 0.25: the town's noise reading is not shifted, and the -6 dB shift reproduces the game's rating (0.735 against 0.734) (**game**).
- The noise overlay, tooltip and building window show the average value, not the current one; the average is stable over weeks and the current value is not (**files** for what is shown, **game** for the stability; [`../api/towns.md`](../api/towns.md), "Emission readings").
- Two different things, not to be mixed up: the rating scale above (65 to 80 dB, the range the rating covers) and the measured spread of average noise in one town. Within that town the average noise varies a lot from place to place: at 129 street-side points it ran 66 to 85 dB between the quietest and loudest 10 %, while at the town's homes the same measure ran 67 to 81 dB (**game**, one town). Whether it changes what is built where is still open question 4.
- The random offsets that could shift noise and pollution per town are set to 0 in the shipped config.
- Noise and pollution come from the emission grid: `getInterpolatedEmission` reads it at a point ([`../api/towns.md`](../api/towns.md)); constructions can add emissions through metadata, and pollution cleanup facilities reduce them.
- Where the traffic rating's thresholds come from is inside the engine. The Traffic Congestion slider appears to do nothing. How empty roads read is unknown (open question 5).
- The town window's growth names run Stagnant to Growing Lightning Fast, the six growth levels.

## Reputation

All **files** (`towns.script.tl`, `town_util.tl`, `town_react_util.tl`); not tested in game, except where a bullet says **game**. Where Urban Development is named, the test was of its reputation handling for a town under growth control, which calls the base `town_util` functions.

- The rating is `eventFactors.score`, 0 to 1, starting at 1. `eventFactors.reasonToPenalty` holds the penalty per reason.
- What lowers it:

  | Reason | Penalty |
  |--------|---------|
  | `DemolishedTownBuilding` | Building capacity / the town's total capacity of that land use / 0.405 ([demolition penalty](#demolition-penalty)). Level and plot size count only through the capacity. Only for builds the player started, and not for a building the proposal replaces (`old2new`) |
  | `SeveredConnection` | 1/3 per severed main connection, reached over 3 months |
  | `Trees`, `Rocks` | 0.0025 each, scaled by distance; planting gives it back |
  | `TerrainModification` | By volume moved: 100 % at 20 million m³ with the brush, 4 million m³ for terrain alignment |
  | `FailedSubsidy` | Set by the subsidy; also the default reason of the event below |

### Demolition penalty

- Per demolished building: its capacity / the town's total capacity of that land use / 0.405 (**files**: `town_util.tl:1096-1099` and `:787`).
- The build tooltip shows the penalty in whole percent and hides it under 0.5 %, but the unrounded amount is applied (**files**: `proposal_strings.script.tl:10-48`).
- Penalties under Urban Development's growth control match the base game's, and with the growth control off a demolition is penalised once, as normal (**game**, 2026-12-30).

### Recovery and other changes

- It recovers by 1/6 per 360 s of game time (3 months of 120 s), three times as fast during a marketing campaign. All reasons shrink together. First deliveries, first line use and town level-ups give a one-off amount back. **files**; recovery during a marketing campaign works (**game**, 2026-12-30, Urban Development). The campaign's end notification of a town handled by a mod is not tested in game.
- **A mod can add a penalty** with the event `makeScriptingSendEventCmd("", "Towns", "decreaseReputation", { townEntity, amount, reason })`. A negative `amount` lowers the score, a positive one raises it. `reason` is one of the names above.
- The town window lists the known reasons above 0.5 % ("Demolished Buildings" and so on). A reason of a mod's own lowers the score but gets no row.
- **While a town's development is off, the base script freezes its reputation**: the event, demolition penalties, recovery, marketing campaigns, the delivery rating and the authority score are all skipped. **game** for the event (a 30-point penalty changed nothing); the rest is **files**.
- A mod can do the skipped work by [redirecting the towns script](../api/mod-packaging.md) and using the base's `town_util` functions, without switching development on. With development off, a penalty, recovery, a demolition penalty and the score's survival over save and load work this way. **game** (2026-12-30) Urban Development does this for the towns under its growth control ([its docs](../urban-development/README.md#reputation-and-ratings)); there the delivery rating works too (**game**, 2026-12-30). Interrupted connections are not tested in game.
- At sensitivity Off the rating is always 1.
- No player notification for a lower score was found; only the achievements script listens to `ScoreDecreased`.

## What the ratings affect

Only the authority score and growth level, and the town window and notifications that show them. No file shows a rating changing which buildings are built or where. Not tested in game; open question 4.
