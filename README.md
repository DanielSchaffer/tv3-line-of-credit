# Line of Credit for Transport Fever 3

A script mod that adds a revolving **Line of Credit (LoC)** next to the base game's loans. Once your company reaches a configurable rank, you can open one line at a time, draw on it whenever you need cash (by hand or automatically), and repay it to free up credit. A better company rank and a good credit history unlock better offers.

Status: the repository contains the money ledger and its tests. It doesn't yet contain the game script, UI, offer generation or `mod.json`, so the mod can't be loaded in game.

## How it works (for players)

- **Draws** made in the same game month form one **batch**. Each batch is repaid in equal monthly payments over the line's term, after an optional grace period, using the base game's flat-interest loan math.
- **Repaying** applies to the oldest batch first, frees credit immediately, and forgives interest that hasn't been billed yet on the principal you repay.
- **Auto-draw** (optional) tops your cash back up to a target when it falls below a trigger. It reacts after cash drops, so it can't fund a single purchase larger than your current cash. Auto-draws get no grace period, and the window warns you when auto-draw is paying your LoC payments.
- **Offers** refresh every 6 game months. Your tier depends on company rank and credit history. You can roll an open line over to a new offer if its limit covers what you owe.
- Free Game only. The mod stays disabled in campaign missions and in games with infinite money.
- **Removing the mod erases any outstanding balance.**

## Repository layout

```
mod/danielschaffer_line_of_credit/     the mod folder, named after the modId
  res/scripts/loc/
    ledger.lua                         pure: batches, draw, repay, month turns, rollover, auto-draw, ladders
    config.lua                         pure: tier table, defaults, mod-param mapping
tests/
  run.lua                              dependency-free test runner
  *_spec.lua                           specs for the pure modules
.github/workflows/test.yml             CI: runs the tests on Lua 5.2, 5.1 and LuaJIT
AGENTS.md                              guidance for coding agents and contributors
NOTES.md                               engine findings (branch cursor/phase0-notes-e346)
docs/                                  documentation index (see docs/README.md)
  api/                                 generic TF3 modding API reference
  line-of-credit/                      how this mod uses those APIs
```

## Documentation

- [`docs/api/`](docs/api/README.md) — generic Transport Fever 3 scripting API reference (base game sources and `api/tealdef`).
- [`docs/line-of-credit/`](docs/line-of-credit/README.md) — Line of Credit engine integration and packaging for this mod.

## Running the tests

Install Lua 5.2 (for example `sudo apt-get install lua5.2`), then run this from the repository root:

```bash
lua5.2 tests/run.lua
```

The suite also runs on `lua5.1` and `luajit`. The runner needs no other dependencies. It prints one line per spec and exits non-zero if any spec fails.

## Testing in game

1. Enable **Settings › Advanced › Debug Mode**, load a game, and press the key below Esc to open the console.
2. Use the mod's `debugRankOverride`, `debugHistoryOverride` and `debugPanel` params to set rank and history and to force month turns.
3. Optionally, use [tf3-lua-bridge](https://github.com/sweetgiorni/tf3-lua-bridge) to inspect state from outside the game.

## Publishing (Mod Hub / mod.io)

1. Copy `mod/<modId>/` into the game's staging area. On Windows/Steam: `C:\Program Files (x86)\Steam\userdata\<SteamID>\3493540\local\staging_area\`.
2. In the game, open **Mod Hub › My Mods**, select the mod, and set the name, tags, cover image, gallery, visibility and changelog.
3. Click **Upload**. The game validates the mod, may build PS5/Xbox versions, and then writes `_metadata/mod.io_fileid.txt`. Commit that file.
4. For updates, increment `revision` in `mod.json` and add a changelog message.
5. Upload as hidden/private first, test by subscribing from a clean profile, and then make the mod public.
