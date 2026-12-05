# Company rank and progression

LoC uses company **rank** for eligibility and offer tiers. Read applied rank from progression state; poll daily in sim time (no rank-change event required).

## State location

**Game script:** `::/game_mechanics/company/company_progression.gs` (implemented in `company_growth.script.tl`).  
**Shape:** `CompaniesGrowthState.companyState[playerEntity] = { experience, level, potentialLevel, ticketPriceMultiplier }`.

| Field | Meaning |
|-------|---------|
| `level` | **Applied** rank; raised by `applyLevel` up to `potentialLevel` |
| `potentialLevel` | Rank implied by XP / world population |
| `experience` | Company XP |

State is cleared on **`initNewGameFromMap` and `initMission`** (not only mission start). `basePopulation` on `company.gs` is recomputed on those events.

## Reading rank

**API** (`game_mechanics/company/company_progression_util.tl`):

```text
company_progression_util.getCompanyProgressionState(entity : Engine.Entity)
  → CompaniesGrowthState.CompanyData | nil
```

Load via `ug_require("::/game_mechanics/company/company_progression_util.tl")` and `api.engine.util.getPlayer()` for the player entity.

**Gotchas:**

1. **Nil return:** no `companyState` entry yet and no enforced level → guard before reading `level`.
2. **Resource path spelling:** base uses both `"::game_mechanics/company/company_progression.gs"` (`company_progression_util.tl:78`) and `"::/game_mechanics/..."` elsewhere; both resolve.
3. **`enforcedLevel`:** from `::/game_mechanics/company/company_growth_config.res`. When set, `getCompanyProgressionState` returns synthetic data with `level = potentialLevel = enforcedLevel` and XP preserved (`company_progression_util.tl:84–89`). Rank-up notifications are suppressed when enforced.

**LoC eligibility:** prefer `level`, fall back to `potentialLevel` only if `level` is nil. Default eligibility rank in mod design: **3 (Engineer)**.

## Rank table

`getMaxRank()` → **15** (`company_progression_util.tl:21–22`).

Display names via `company_static_util.getRole(i)` (`company_static_util.tl:6–31`):

| Rank | Name | Rank | Name |
|------|------|------|------|
| 1 | Junior | 9 | Director |
| 2 | Mechanic | 10 | Senior Director |
| 3 | Engineer | 11 | CEO |
| 4 | Coordinator | 12 | Chairperson |
| 5 | Expert | 13 | Vice President |
| 6 | Team Leader | 14 | President |
| 7 | Supervisor | 15 | Tycoon |
| 8 | Manager | | |

Outside 1–15, `getRole` returns a localized `"Rank n"` string. Names go through `_()`; always call `getRole` at runtime for UI labels.

## XP per rank

`calcXpNeededForRank` / `getXpNeededForRank(basePopulation, rank)` interpolates between a normalized base population (725) and the map's `basePopulation`, scaled by `townGrowthFunction.worldGrowthFactor(rank)` (`company_progression_util.tl:6–18`).

## Bundled Tycoon mod

`urbangames_tycoon` uses **`postRunFn`** (not `preRunFn`) to set `companyGrowthConfig.enforcedLevel = 15` via `res:setData`. Under Tycoon, rank reads as 15 from the start → LoC tier/eligibility maxed unless the mod detects `enforcedLevel ~= nil` and optionally bases standing on `potentialLevel`. Product decision, not engine limitation.

## Map editor

`api.engine.config.getModParams()[""]["isMapEditor"]` gates company logic (`company.script.tl:232`, `company_growth.script.tl:74`). LoC should treat map editor like other disabled contexts.