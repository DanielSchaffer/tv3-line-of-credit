# Mod packaging (this repo)

Generic `mod.json` fields: [../api/mod-packaging.md](../api/mod-packaging.md).

## Identity

- **`modId`:** `danielschaffer_line_of_credit`
- **Package:** `mods/line-of-credit/`
- **Folder to stage:** `mods/line-of-credit/danielschaffer_line_of_credit/`

## Planned layout

```text
mods/line-of-credit/
  danielschaffer_line_of_credit/
    mod.json
    _metadata/modinfo.json
    _content.json
    content/
      line_of_credit.gs.lua   (stays Lua: data() file)
      mod.script.tl
      … react plugins, notification types …
    res/scripts/loc/
      ledger.tl, config.tl
      engine_adapter.tl    (engine bridge; not yet in tree)
  tests/
    run.lua, *_spec.lua
```

Commit `_metadata/mod.io_fileid.txt` after first Hub upload. Bump `revision` per release.

## Params (planned)

| Param | Role |
|-------|------|
| `eligibilityRank` | Minimum company rank to open a line (default 3) |
| `fundBuildsFromLoC` | Enable build pre-funding via `builder.proposalCreate` |
| `debugRankOverride`, `debugHistoryOverride`, `debugPanel` | Debug mode testing |

Read at runtime: `api.engine.config.getModParams()[modId]`. Capture `modId` once with `getCurrentModId()` in the entry script.

## Bundled mods that affect behavior

| Mod | Relevant effect |
|-----|-----------------|
| `urbangames_no_costs` | Disable LoC (`noCosts`) |
| `urbangames_tycoon` | Rank forced to 15 |
| Campaign mission mods | Disable LoC |
| `urbangames_sandbox` | Policy per design |
