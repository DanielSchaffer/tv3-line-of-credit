# Ratings

Six ratings, each 0 to 1, are cached per town (`townState.cachedRatings`). The **authority score is the lowest of the six**; it gives the growth level and hence the XP factor ([growth.md](growth.md)). So a rating affects growth only while it is the worst one. All **files** (`town_util.tl`, `emission/emission_config.tl`) unless noted. Player sensitivity settings and their multipliers: [`../api/towns.md`](../api/towns.md). A sensitivity of Off returns a rating of 1.

| Rating | Computed from |
|--------|---------------|
| Reputation (`urban_care`) | Event penalties (for example severed main connections) recovering over time |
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

## What the ratings affect

Only the authority score and growth level, and the town window and notifications that show them. No file shows a rating changing which buildings are built or where. Not tested in game; open question 4.
