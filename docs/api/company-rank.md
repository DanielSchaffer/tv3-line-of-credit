# Company rank and progression

## State location

**Game script:** `::/game_mechanics/company/company_progression.gs` (`company_growth.script.tl`).  
**Shape:** `CompaniesGrowthState.companyState[playerEntity] = { experience, level, potentialLevel, ticketPriceMultiplier }`.

| Field | Meaning |
|-------|---------|
| `level` | Applied rank; raised by `applyLevel` up to `potentialLevel` |
| `potentialLevel` | Rank from XP / world population |
| `experience` | Company XP |

State clears on **`initNewGameFromMap` and `initMission`**. `basePopulation` on `company.gs` recomputes on those events.

## Reading rank

```text
ug_require("::/game_mechanics/company/company_progression_util.tl")
  .getCompanyProgressionState(entity) → CompaniesGrowthState.CompanyData | nil
```

**Gotchas:**

1. **Nil** when no `companyState` entry and no enforced level — guard before reading `level`.
2. Resource paths: `"::game_mechanics/company/company_progression.gs"` (`company_progression_util.tl:78`) and `"::/game_mechanics/..."` both appear in base code.
3. **`enforcedLevel`** from `::/game_mechanics/company/company_growth_config.res`: when set, `getCompanyProgressionState` returns `level = potentialLevel = enforcedLevel` with XP preserved (`company_progression_util.tl:84–89`). Rank-up notifications suppressed when enforced.

## Rank table

`getMaxRank()` → **15** (`company_progression_util.tl:21–22`).

`company_static_util.getRole(i)` (`company_static_util.tl:6–31`):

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

Outside 1–15, localized `"Rank n"`. Names use `_()` — call `getRole` at runtime for UI.

## XP per rank

`getXpNeededForRank(basePopulation, rank)` interpolates normalized base population (725) vs map `basePopulation`, times `townGrowthFunction.worldGrowthFactor(rank)` (`company_progression_util.tl:6–18`).

## Bundled Tycoon mod

`urbangames_tycoon` **`postRunFn`** sets `companyGrowthConfig.enforcedLevel = 15` via `res:setData`. Rank reads as 15 while Tycoon is active.

## Map editor

`api.engine.config.getModParams()[""]["isMapEditor"]` gates company logic (`company.script.tl:232`, `company_growth.script.tl:74`).