# mod.json, params, and content layout

Evidence: the wiki pages [Mod Definition](https://wiki.transportfever3.com/doku.php?id=modding:general:moddefinition), [Mod Parameters & Scripts](https://wiki.transportfever3.com/doku.php?id=modding:general:modscripts), [Resource Types & Structure](https://wiki.transportfever3.com/doku.php?id=modding:general:resourcetypes) and [Publish a mod](https://wiki.transportfever3.com/doku.php?id=modding:general:publishing), checked against the bundled mods in the game's `mods/release/` folder. Nothing here was tested by uploading a mod.

## `mod.json`

Example: `mods/release/urbangames_no_costs/mod.json`

| Field | Purpose |
|-------|---------|
| `modId` | Unique id: only `a-z`, `0-9`, `_`. The wiki recommends `<author>_<modname>` and says there is no `_1`-style major-version suffix; the bundled mods show both forms (`urbangames_no_costs_1`, `urbangames_tycoon_1`, but `urbangames_campaign_mission_01`) |
| `revision` | Integer; raise it for each published update |
| `preRunScript` / `postRunScript` / `runScript` | `{ "fileName": "<modId>::/mod.script@fn" }` or `""` |
| `params` | Player-configurable parameters (below) |
| `severityAdd` / `severityRemove` | `None`, `Warning` or `Critical`: how risky adding or removing the mod is for a savegame. When unset: add `None`, remove `Warning` (wiki) |
| `visible` | `false` hides the mod from the mod list (the campaign mission mods do this). Default `true` |
| `cosmetic` | `true` keeps achievements available. Anything that changes the simulation is not cosmetic |
| `dependencies`, `incompatibilities` | Lists of `{ mod = { modId, revisionMin?, revisionMax? }, modInfo = { displayName, url? }, loadBefore?, optional? }`; the wiki documents the dependency form, and bundled mods set both to `null` |
| `options` | Present as `null` in every bundled `mod.json`; the wiki does not document it |

The folder name has no functional meaning; keep it equal to `modId`. If several installed mods share an id, the game prefers the staging area, then the manual installation directory, then subscribed mods (wiki).

### Run hooks

A hook is referenced as `<modId>::/<file>@<functionKey>`, where `functionKey` is a key of the module the file returns. Base-game hooks run first, then mods in activation order.

**`preRunFn`** — before game and mod resources load; `(captureParams, configDict, allModParams, baseConfig)`. Example: `baseConfig.noCosts = true` (`urbangames_no_costs/content/mod.script.tl`). The wiki lists three parameters (`configDict`, `allModParams`, `baseConfig`) because it omits `captureParams`, the argument that the engine passes first to every referenced script function (wiki Resource Types page; the bundled `preRunFn` signature). Read from files, not tested in game.

**`runFn`** — called when the mod loads; the wiki gives `(configDict, allModParams)` after `captureParams`, and bundled mods declare fewer (`urbangames_vehicles_no_end_year`: `(captureParams, settings)`). It can register file filters and resource modifiers such as `addModifier("loadModel", …)` (`urbangames_vehicles_no_end_year`). The wiki recommends filtering and altering resources in `postRunFn` when possible.

**`loadGameScript`** — `addModifier("loadGameScript", fn)`, registered from a mod's `runFn`, is called for every game script, the base game's and mods', with the resource name (`<modId>::/path/file.gs.lua`, the base game's with an empty `modId`) and the `data()` table, and returns the table. A mod can redirect a base script this way: `town.gs.lua` names `towns.script@update` and `towns.script@handleEvent`, and pointing both at a mod's script (by absolute name) runs that script as the towns script, on the towns script's saved state. The new script can load the base one with `ug_require "::/game_mechanics/towns/towns.script.tl"` and call its functions. A save played this way also opens without the mod. **game** (2026-12-30). What happens when two mods redirect the same script is unknown.

**`postRunFn`** — once after all resources are loaded; `(captureParams, configDict, allModParams, startGameVersion)`. The wiki lists the first three; the fourth, an integer, is in the `urbangames_tycoon` signature and its meaning is not documented. It can use `api.res.*` (e.g. Tycoon `enforcedLevel`).

`configDict` holds the selected climate, economy and name list. `allModParams[getCurrentModId()]` holds this mod's parameters.

### `params`

Each entry has `key`, `name`, optional `tooltip`, `uiType` (`Button`, `Slider`, `ComboBox`, `IconButton` or `CheckBox`), `values` (strings, or file paths for `IconButton`), optional `numbers` (the values scripts receive; default 1, 2, 3, …) and optional `defaultIndex` (**0-based** in `mod.json`; script indices are 1-based).

Our use: `mods/urban-development/trexarming_urban_development/mod.json` has two `ComboBox` entries, `town_growth_control` (`defaultIndex` 0, Off) and `town_density_needs` (`defaultIndex` 1, On), both with values Off/On, `numbers` `[0.0, 1.0]`, `yearFrom` and `yearTo` 0. No bundled mod ships `params`, so the format is from the wiki only; that the options screen shows it, that the value is saved with the save and what a script reads (`api.engine.config.getModParams()[modId][key]` is expected to be the entry of `numbers`, so 0 or 1) are **LIVE**. `growth_option.tl` treats anything but 1 or `true` as off, and the growth script logs once if the option cannot be read.

**`numbers` must be floating-point literals.** Seen in game 2026-12-27: with `"numbers": [0, 1]` the log shows `Value is not a double` (JsonConverterContext.h:173), then `Failed to parse mod.json (mod will be skipped)`, and the mod is not loaded. Files-only: the base `base/mod.json` writes every `numbers` entry as `2.0`, `3.0`, …, so write `[0.0, 1.0]` (that the game then loads the mod is **LIVE**). `packaging_spec.lua` checks the raw text, since JSON parsers hide the difference. Base params also all carry `yearFrom` and `yearTo` (0); `tags` is optional there (one base param has none), and we omit it.

## Metadata and file rules

- `_metadata/modinfo.json`: `name` (at most 32 characters), `summary` (at most 100), `description`, optional `localization`, `authors`, `tags`, `dependencies` (mod.io ids) and `url`. An optional `_metadata/description.html` replaces `description`; `0.png` is the grid image and further `N.png` files the gallery (1920×1080). An optional `strings.json` holds translations keyed by language.
- File and folder names: lower-case `a-z`, `0-9`, `_` and `-` only, short, with path, name and extension under 100 characters; text files UTF-8 without BOM. `../` is not allowed in references (wiki).
- References: `/path` is absolute in the current mod, `::/path` in the base game, `<modId>::/path` in another mod, and a bare `path` is relative to the current file.
- Resources are identified by file ending, not folder: `.script.lua` / `.script.tl` (script resources), `.gs.lua` (game scripts), `.res.lua` (generic resources), `.css.lua`, `.con.lua` and so on. A `.lua` resource is a data file whose `data()` returns a table, and `functionKey` names a key of that table. A `.tl` script returns its module table directly. List `.tl` files in `_content.json` like Lua files. See [teal.md](teal.md).

## `_content.json`

```json
{ "archives": null, "files": ["mod.script.tl"] }
```

Every bundled mod ships one that lists its content files. The wiki's Mod Definition layout does not mention it. Whether the Mod Hub needs it or regenerates it on upload is **LIVE**.

## Publishing

Per the wiki: the official mod browser is hosted by mod.io, and mods must be free and non-commercial. Copy the mod folder into the staging area (`local/staging_area` in the Steam userdata folder for the game), open the Mod Hub from the main menu, check the name, tags, images, visibility and changelog under My Mods, then Upload. The game validates the mod first. The upload writes `_metadata/mod.io_fileid.txt`, which links later updates to the same mod.io entry. Raise `revision` and write a changelog for each update. Text edited on mod.io is overwritten from `modinfo.json` on the next update.

## Mod id and savegames

The `modId` is the mod's identity in a save; the game has no alias or rename field (none in `mod.d.tl`, `mod.json` or the binary's strings), so a changed id is a different mod. Evidence below is **files** (a savegame and the game's files read without starting the game) unless marked; none of it was tested by loading a save under a changed id.

- A `.sav` file is zstd-compressed. It holds the list of active mods by id, with the source (`StagingArea,<modId>`) and display name, and the mod's params keyed by `modId` (`<modId>` then `town_growth_control`). **files**
- A game script's saved state is stored with the resource name (`urban_development/town_growth.gs`) and the mod id before it. **files**; whether the engine attaches it by name or by mod id is not known.
- The binary has `Could not load savegame, not all required mods are installed.`, `This savegame requires game resources which are not available, e.g. due to missing mods…` and `Removing entity {} for GameScript {} which is no longer available`. A save made under an old id therefore most likely loads with a missing-mod warning, the new mod is added as a new mod with default params, and the old game script entity is removed with its state. **files**, inferred.
- `severityAdd` and `severityRemove` (`mod.json`) only control the warning shown when a mod is added to or removed from a save; they do not migrate anything.

Nothing in this repo migrates a save across an id change: hand back whatever the old mod holds while it is still enabled, then switch. For Urban Development's growth control the steps are in [`../urban-development/README.md`](../urban-development/README.md) ("Switching a save from Town RCI Display"). Line of Credit has no `mod.json` or game script, so no save holds anything of it.

## Runtime params

```text
api.engine.config.getModParams()[modId]
api.engine.config.getModParams()[""]   -- e.g. isMapEditor
```

Capture **`modId` via `getCurrentModId()`** in the entry script.

Players set mod params when creating a new game or loading a savegame (wiki). Values come from `numbers`.

## Example bundled script mods

| Mod | Hook | Effect |
|-----|------|--------|
| `urbangames_no_costs` | `preRunFn` | `baseConfig.noCosts = true` |
| `urbangames_sandbox` | `preRunFn` | `sandboxMode = true` |
| `urbangames_tycoon` | `postRunFn` | `enforcedLevel = 15` |
| Campaign | mission mod set + save | `initMission`, mission game script |

## Platforms

Official `api` script mods are allowed on console builds; no arbitrary file I/O. Load via `ug_require` and game paths.