# Transport Fever 3 mods

Monorepo for Transport Fever 3 script mods. Each package under `mods/<mod-id>/` is one publishable mod, with its game-facing folder named after the Steam/Mod Hub `modId`.

Shared documentation:

- [`docs/api/`](docs/api/README.md) — generic TF3 scripting and modding API reference
- [`docs/game-mechanics/`](docs/game-mechanics/README.md) — how the base game's towns grow, build, upgrade and rate
- [`docs/api/mod-validator.md`](docs/api/mod-validator.md) — the game's `--validate` command: what it did when run on this Mac
- [`docs/api/modding-best-practices.md`](docs/api/modding-best-practices.md) — official, community, and Lua performance guidance
- Per-mod docs under `docs/<mod-id>/` when that mod needs integration notes beyond the package itself

## Mods in this repository

### Line of Credit (`mods/line-of-credit/`)

A script mod that adds a revolving **Line of Credit (LoC)** next to the base game's loans. Once your company reaches a configurable rank, you can open one line at a time, draw on it whenever you need cash (by hand or automatically), and repay it to free up credit. A better company rank and a good credit history unlock better offers.

Status: the package contains the money ledger and its tests. It doesn't yet contain the game script, UI, offer generation or `mod.json`, so the mod can't be loaded in game.

**How it works (for players)**

- **Draws** made in the same game month form one **batch**. Each batch is repaid in equal monthly payments over the line's term, after an optional grace period, using the base game's flat-interest loan math.
- **Repaying** applies to the oldest batch first, frees credit immediately, and forgives interest that hasn't been billed yet on the principal you repay.
- **Auto-draw** (optional) tops your cash back up to a target when it falls below a trigger. It reacts after cash drops, so it can't fund a single purchase larger than your current cash. Auto-draws get no grace period, and the window warns you when auto-draw is paying your LoC payments.
- **Offers** refresh every 6 game months. Your tier depends on company rank and credit history. You can roll an open line over to a new offer if its limit covers what you owe.
- Free Game only. The mod stays disabled in campaign missions and in games with infinite money.
- **Removing the mod erases any outstanding balance.**

LoC docs: [`docs/line-of-credit/`](docs/line-of-credit/README.md). Engine findings: [`NOTES.md`](NOTES.md).

### Urban Development (`mods/urban-development/`)

A script mod that shows residential, commercial and industrial demand (target capacity minus built capacity) as a small bar graph under each town's floating label (green, blue and orange bars growing up or down from a middle line; read-only), and has an optional town growth control, which also locks the country roads around each town: with the mod option "Control town growth" on, towns keep growing but only along the roads that exist and add none, and where a call builds follows what each kind of building wants (stops with room, shops or homes nearby, quiet, freight for industry). The option is saved with each save and must be turned off before the mod is removed. A save treats a changed mod ID as a different mod: if it had growth control on under another ID, its towns stay without growth until "Control town growth" is on in this mod. Settings are constants in `config.tl` (bars) and `growth_config.tl` (growth). Docs: [`docs/urban-development/`](docs/urban-development/README.md).

## Repository layout

```
mods/
  line-of-credit/                      LoC package
    trexarming_line_of_credit/         game mod folder (modId); copy this to staging
      res/scripts/loc/
        ledger.tl                      pure: batches, draw, repay, month turns, rollover, auto-draw, ladders
        config.tl                      pure: tier table, defaults, mod-param mapping
    tests/
      run.lua                          dependency-free test runner
      *_spec.lua                       specs for the pure modules
  urban-development/                   Urban Development package
    trexarming_urban_development/      game mod folder (modId)
      content/urban_development/       config.tl, demand.tl (pure); town_label.script.tl, town_label.res.lua (engine)
    tests/                             runner and specs
  */tealdef/                           our Teal type declarations (not shipped)
tealdef/, tlconfig.lua                 Teal global environment and configuration
ci/stubs/                              CI-only stand-ins for the game's declarations
tools/                                 Teal setup, type check, build and test scripts
docs/
  api/                                 shared generic TF3 API reference
  urban-development/                   Urban Development engine integration
  line-of-credit/                      LoC-specific engine integration and packaging
.github/workflows/test.yml             CI: sets up the pinned tools, type check against stubs, then both mods' specs on Lua 5.2
AGENTS.md                              guidance for coding agents and contributors
NOTES.md                               engine findings for the LoC mod
```

## Running the tests

The mod scripts are [Teal](docs/api/teal.md) (`.tl`); the game loads them directly. Install [mise](https://mise.jdx.dev), then from the repository root:

```bash
tools/setup.sh              # or `just setup`: Lua 5.2, just and the pinned Teal compiler; idempotent
tools/test.sh              # generates Lua from the .tl files, then runs both mods' specs
tools/typecheck.sh         # type-checks against the installed game (set TF3_DIR if it is not in a default Steam folder)
```

`just check` runs the type check and the tests together and never starts the game. The tools are pinned in `mise.toml` (Lua 5.2.4, the game's version, and just); the Teal compiler (tl 0.24.1) is installed into `~/.cache/tv3-mods`, shared by all worktrees. The scripts use only these and say "run just setup" when they are missing. In Claude Code sessions a SessionStart hook runs the setup.

The specs run on Lua 5.2, the version the game embeds. Each prints one line per spec and exits non-zero if any spec fails. `TL_STUBS=1 tools/typecheck.sh` runs without the game against `ci/stubs`; it does not check engine calls.

## Checking the game's log

`just log [file]` prints our mods' (`trexarming_*`, `urban_development`, `line_of_credit`) problems, with stack traces, from the latest game log (`crash_dump/stdout.txt`, next to `staging_area`) or from the file you give, such as an older `crash_dump/<id>_0.txt`. It shows WARNING, ERROR and CRITICAL entries, Lua exceptions that blame our mod, "Most likely caused by this mod" lines, and the errors our scripts catch and print as `<TAG> PROBLEM` or `<TAG> ERROR`, and exits non-zero if it prints any. Repeats of an entry are shown once, with a count. The game overwrites `stdout.txt` on every start; `TF3_LOG` also names a file. `tools/test_log.sh` checks the filter against a made-up sample.

Start each new build with about a minute on a new game and a minute on a busy save, then run `just log`, before any longer testing. Run it before restarting the game, or the log is overwritten.

## Validating a mod with the game's validator

`just validate [mod]` (default `urban-development`) runs the game's own `--validate` on the mod's staging link and prints the report. It starts the game program for 3-15 s: the game window appears, sometimes with a "User Profile Creation Failed" dialog; none needs a click. The program may exit by itself within seconds; if it does not, the script stops its own process once it has a result (SIGTERM, then SIGKILL after `TF3_VALIDATE_GRACE` seconds). It refuses to run while the game is running and never stops a process it did not start. Before starting it copies `crash_dump/stdout.txt`, which every game start overwrites, to `.validate-logs/stdout-<time>.txt` (a second copy in the same second gets a `-02` suffix; git-ignored; the newest 5 are kept) and prints the path. It never passes `--and-cook`.

Exit codes: 0 passed (also with warnings), 1 failed (`criticalPc` or `criticalConsole` true, or "Validation Failed" in the log: a failure wins), 2 not started, 3 timeout or no result (a missing, half-written or unrecognised report counts as no result). The game folder is found from the staging area or Steam's usual folders; `TF3_DIR` overrides it. Other variables are listed at the top of `scripts/validate.sh`. `tools/test_validate.sh` (part of `tools/test.sh`) tests the script with a fake game program and never starts the game.

## Testing Line of Credit in game

Start with the short run and log check in [Checking the game's log](#checking-the-games-log).

1. Enable **Settings › Advanced › Debug Mode**, load a game, and press the key below Esc to open the console.
2. Use the mod's `debugRankOverride`, `debugHistoryOverride` and `debugPanel` params to set rank and history and to force month turns.
3. Optionally, use [tf3-lua-bridge](https://github.com/sweetgiorni/tf3-lua-bridge) to inspect state from outside the game.

## Publishing (Mod Hub / mod.io)

1. Copy `mods/line-of-credit/trexarming_line_of_credit/` into the game's staging area. On Windows/Steam: `C:\Program Files (x86)\Steam\userdata\<SteamID>\3493540\local\staging_area\`.
2. In the game, open **Mod Hub › My Mods**, select the mod, and set the name, tags, cover image, gallery, visibility and changelog.
3. Click **Upload**. The game validates the mod, may build PS5/Xbox versions, and then writes `_metadata/mod.io_fileid.txt`. Commit that file.
4. For updates, increment `revision` in `mod.json` and add a changelog message.
5. Upload as hidden/private first, test by subscribing from a clean profile, and then make the mod public.

## Installing and testing Urban Development in game

Before the longer checks below, do the short run and log check in [Checking the game's log](#checking-the-games-log).

1. Copy `mods/urban-development/trexarming_urban_development/` into the game's staging area (see Publishing above).
2. Enable **Urban Development** for a save and load it.
3. Check that each town label shows three bars below the name (green residential, blue commercial, orange industrial), centred and unclipped, growing up when the town wants more and down when it has more than it needs, and that they scale with zoom. Hover the bars for a tooltip with target, built and gap.
4. In a settled town, with Debug Mode on, compare the row with the capacity table in the town's debug panel; set `TARGET_MODE` in `config.tl` to `"unweighted"` to compare.
5. Load a map with many towns and watch the frame rate.

## Snapshotting the game files

`just snapshot-game` copies the readable files of the installed Transport Fever 3 build into `~/Workspace/tv3-game-files` (or `TF3_SNAPSHOT_DIR`), commits them and tags the commit `build-<buildid>`, so builds can be compared after a game update. A repeat run on the same build leaves the tag where it is. It takes about a minute and only reads the install.

After a game update, start the game once first: the game version comes from its log. Then compare two tags:

```fish
git -C ~/Workspace/tv3-game-files tag
git -C ~/Workspace/tv3-game-files diff --stat build-<old> build-<new>
git -C ~/Workspace/tv3-game-files diff build-<old> build-<new> -- files/<path>
```

That is a local git repository with no remote, holding the publisher's files: never push it or copy its contents here. See its `SNAPSHOT.md` for what is included.

## Switching the staging link between branches

Instead of copying a mod into the staging area, symlink it to a branch with [`just`](https://github.com/casey/just) (`tools/setup.sh` installs it; put mise's tools on your PATH with `mise activate`, or run `mise exec -- just ...`). Run these from the main checkout or any worktree:

```fish
just link my-branch              # urban-development (default) -> worktree with my-branch checked out
just link my-branch line-of-credit
just status                      # per link: branch, commit, uncommitted changes or missing target
just branches                    # branches that can be linked
just unlink urban-development
```

A branch without a worktree gets one in `.worktrees/` (git-ignored); existing checkouts are never switched. Only symlinks are replaced or removed; a real folder in the way stops the recipe. The staging area is found under Steam's `userdata/<SteamID>/3493540/`; if you have several, or want another folder, `set -x TF3_STAGING_AREA "/path/to/staging_area"` (fish) or `export TF3_STAGING_AREA=...` (bash). Logic lives in `scripts/staging.sh`.
