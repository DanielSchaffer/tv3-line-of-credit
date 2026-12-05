# mod.json, params, and content layout

## `mod.json`

Example: `mods/release/urbangames_no_costs/mod.json`

| Field | Purpose |
|-------|---------|
| `modId` | Unique id (bundled mods often use `_1` suffix) |
| `revision` | Bump on Mod Hub upload |
| `preRunScript` / `postRunScript` / `runScript` | `{ "fileName": "<modId>::/mod.script@fn" }` or empty |
| `params` | Player-configurable parameters |
| `dependencies`, `incompatibilities`, `options`, `severityAdd` / `severityRemove` | Hub metadata |

### Run hooks

**`preRunFn`** — before load; `(captureParams, configDict, allModParams, baseConfig)`. Example: `baseConfig.noCosts = true` (`urbangames_no_costs/content/mod.script.tl`).

**`postRunFn`** — after resources (e.g. Tycoon `enforcedLevel`).

**`runFn`** — session hooks such as `addModifier("loadModel", …)` (`urbangames_vehicles_no_end_year`).

## `_content.json`

```json
{ "archives": null, "files": ["mod.script.tl"] }
```

Lists packaged files. Confirm whether Mod Hub regenerates it on upload.

## Runtime params

```text
api.engine.config.getModParams()[modId]
api.engine.config.getModParams()[""]   -- e.g. isMapEditor
```

Capture **`modId` via `getCurrentModId()`** in the entry script.

Players set mod params when creating or loading a save (wiki).

## Example bundled script mods

| Mod | Hook | Effect |
|-----|------|--------|
| `urbangames_no_costs` | `preRunFn` | `baseConfig.noCosts = true` |
| `urbangames_sandbox` | `preRunFn` | `sandboxMode = true` |
| `urbangames_tycoon` | `postRunFn` | `enforcedLevel = 15` |
| Campaign | mission mod set + save | `initMission`, mission game script |

## Platforms

Official `api` script mods are allowed on console builds; no arbitrary file I/O. Load via `ug_require` and game paths.