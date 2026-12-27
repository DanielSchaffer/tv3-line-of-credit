# Teal scripts

Teal is a typed dialect of Lua. Facts are tagged **game** (tested in a running game), **files** (read from the installed game's files) or **LIVE** (still to be checked in game). Sources: the game's `base/init.lua` and `base/tl.lua` (inside `base/content/base.zip`), `base/tealdef/` and `api/tealdef/`, `vscode-template/`, the bundled mods in `mods/release/`, and the guides at tf3-docs.transportfever.net (unofficial) and wiki.transportfever3.com.

## What the game loads

- The game loads `.tl` files directly; there is no build step. **game** (2026-12-27: Town RCI Display loads `config.tl`, `demand.tl` and `town_label.script.tl`, and the label works)
- Script files may be `.script.tl` or `.tl`; types-only files are `.d.tl`. Bundled mods use `mod.script.tl` (`mods/release/urbangames_tycoon/content/mod.script.tl`). **files**
- `.res.lua`, `.gs.lua`, `.con.lua` and the `.css.lua` style files are Lua `data()` files; the base game ships no Teal equivalents. **files** (the docs list only `.res`, `.gs` and `.con` as Lua; the base game's style files are `.css.lua`.)
- A `.tl` module returns its table directly; a Lua `.script.lua` defines `function data()`. A `.tl` file that defines `data()` is not a module. **game** for `.script.tl`; the data() rule is **files**
- The path in a resource's `filePath` or a `@function` reference omits the extension (`<modId>::/town_rci/town_label.script`). **game** (`town_label.res.lua` finds `town_label.script.tl`)
- Requires name the real extension, and Teal needs the type cast: `local X = ug_require "<modId>::/path/x.tl" as X`. `require` and `ug_require` are the same function and resolve only paths ending in `.lua` or `.tl`; see [towns.md](towns.md#loading-modules-from-a-mod) for the path forms. **game**
- Teal's own module lookup is disabled in the game's `tl.lua` (`search_for` and `search_module` log "not implemented"), so a `require "dotted.name"` is never a way to load a module. **files**
- The game bundles tl `0.24.1+dev` (`base/tl.lua`, `VERSION`). **files**
- What the game does with a type error in a `.tl` file is **LIVE**: the files do not show it, because the engine compiles `.tl` natively (`resolveutil.loadfile`) and that code is not readable. Do not rely on the game to find type errors: run the type check below before testing in game.
- The game embeds Lua 5.2. **files** (the `TransportFever3` binary names "Lua 5.2"; `base/init.lua` uses `package.searchers`.) Whether the game checks types at all, and which Lua version its `tl` generates for, are **LIVE**; our `gen_target = "5.1"` output is only used by the specs.

## Types

- The game's declarations live in `api/tealdef/` and `base/tealdef/` (they are `.d.tl` files); `vscode-template/` holds a `tlconfig.lua` and an `all_def.tl` that load them. **files**
- Declared globals are `global record Name` types. A module gets its type by casting the `ug_require` result: `ug_require "…" as React`. Our own types are declared the same way in `mods/*/tealdef/*.d.tl`; these are not part of the mod folder and are not shipped.
- The declarations have no `CallOriginalRecipe` overload for a recipe with three parameters, so `town_label.script.tl` casts `react.CallOriginalRecipe` to the three-parameter function type. The call itself is unchanged. **files**

## Type checking

From the repository root, with the game installed:

```bash
tools/setup-tl.sh        # once: installs tl 0.24.1 into ./.luarocks (needs luarocks and Lua 5.1-5.4; tl does not run on 5.5)
tools/typecheck.sh       # type-checks every .tl file against the game's declarations
```

- `tlconfig.lua` finds the game through `$TF3_DIR`, then the default Steam folders on macOS, Linux and Windows. It reads the declarations in place and copies nothing into the repository.
- `tl` 0.24.1 type-checks the game's own `.tl` files and declarations without errors. tl 0.15.3 fails to parse the declarations (`balloon_util.d.tl`). **files**
- `TL_STUBS=1 tools/typecheck.sh` checks against the small stand-ins in `ci/stubs/` (written for this repository) and needs no game. It checks syntax and the mods' own types only; it cannot catch a wrong engine function name, argument or return type. CI runs this mode.
- If luarocks cannot find a Lua interpreter, set `LUA_DIR` (for example `LUA_DIR=/opt/homebrew/opt/lua@5.4 tools/setup-tl.sh`).

## Tests

- Specs stay Lua. `tools/test.sh [lua5.2]` generates Lua from the `.tl` files into `.build/` (`tools/build-lua.sh`, `gen_target = "5.1"`, no compat53) and runs both mods' specs.
- Modules load in the specs through `tools/game_require.lua`, which follows the game's resolution rules (extension required, file must exist in the mod, no dotted names, no base-game paths), so a load the game could not resolve fails in the tests.
- The specs run the generated Lua, not the code the game compiles. They cannot show how the game's `tl` compiles a file or whether a type error stops it.
