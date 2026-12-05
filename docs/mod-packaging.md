# mod.json, params, and bundled mods

Reference for packaging the LoC mod alongside Urban Games script mods.

## `mod.json` shape

Example: `mods/release/urbangames_no_costs/mod.json`

| Field | Purpose |
|-------|---------|
| `modId` | Unique id (bundled mods often suffix `_1`, e.g. `urbangames_no_costs_1`) |
| `revision` | Increment on each Mod Hub upload |
| `preRunScript` / `postRunScript` / `runScript` | `{ "fileName": "<modId>::/mod.script@functionName" }` or empty |
| `params` | Player-configurable mod parameters (schema in mod metadata) |
| `options`, `dependencies`, `incompatibilities` | Hub metadata |
| `severityAdd` / `severityRemove` | Compatibility hints when adding/removing mod from save |

### Run hook scripts

**`preRunFn`** — runs before game load; receives `(captureParams, configDict, allModParams, baseConfig)`. Example (`urbangames_no_costs/content/mod.script.tl`):

```lua
mod.preRunFn = function(captureParams, configDict, allModParams, baseConfig)
  baseConfig.noCosts = true
end
```

**`postRunFn`** — after resources load. Tycoon sets enforced company rank here (`urbangames_tycoon`).

**`runFn`** — per-session modifier registration (e.g. `vehicles_no_end_year` `addModifier("loadModel", …)` in `mod.script.lua`).

LoC will eventually wire `mod.json` → `line_of_credit.gs.lua` and params (`eligibilityRank`, `fundBuildsFromLoC`, debug overrides, etc.).

## `_content.json`

Bundled mods include (`urbangames_no_costs/_content.json`):

```json
{ "archives": null, "files": ["mod.script.tl"] }
```

Lists packaged content files. Verify whether Mod Hub upload regenerates this or expects it committed.

## Mod folder layout (target)

Per repo README / NOTES (aligned with bundled mods):

```text
mod/danielschaffer_line_of_credit/
  mod.json
  _metadata/modinfo.json
  _content.json
  content/
    line_of_credit.gs.lua
    mod.script.lua | .tl
    … gui / notification resources …
  res/scripts/loc/          -- pure Lua (ledger, config); engine_adapter when added
```

**Params access at runtime:**

```text
api.engine.config.getModParams()[modId]  -- this mod's params
api.engine.config.getModParams()[""]      -- engine keys, e.g. isMapEditor
```

Capture **`modId` at load** via `getCurrentModId()` in the entry script; helpers may not call `getOwningModId()`.

Wiki: players set mod params when **creating or loading** a save.

## Bundled mods affecting LoC

| Mod | Hook | Effect on LoC |
|-----|------|----------------|
| `urbangames_no_costs` | `preRunFn` → `baseConfig.noCosts = true` | Disable (infinite money behavior) |
| `urbangames_sandbox` | `preRunFn` → `sandboxMode = true` | Design choice per NOTES |
| `urbangames_tycoon` | `postRunFn` → `enforcedLevel = 15` | Max rank; detect via config |
| Campaign missions | mod id prefix `urbangames_campaign_mission_*` | Disable LoC |

## Platforms

Console uploads require stricter validation; script mods using official `api` only are not excluded. No `io`/`os` file access on console; load modules via `ug_require` and game paths. tf3-lua-bridge stays idle without file access.

## Publishing checklist (from repo README)

Staging area (Steam): `~/Library/Application Support/Steam/userdata/<SteamID>/3493540/local/staging_area/`. Upload via Mod Hub; commit `_metadata/mod.io_fileid.txt` after first publish; bump `revision` per release.