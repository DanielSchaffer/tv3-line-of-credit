# AGENTS.md

Guidance for coding agents working in this Transport Fever 3 mods monorepo.

## Layout

- **`mods/<mod-id>/`** — one package per mod. The publishable game folder inside is named after that mod's `modId` (for Line of Credit: `mods/line-of-credit/trexarming_line_of_credit/`).
- **`docs/api/`** — shared generic TF3 API reference (not mod-specific).
- **`docs/api/modding-best-practices.md`** — official / community / Lua guidance for TF3 mods (not LoC-specific).
- **`docs/game-mechanics/`** — how the base game's town mechanics behave (growth, building type and upgrades, roads, cargo, ratings); each fact tagged game / files / inferred.
- **`docs/<mod-id>/`** — how that mod uses the APIs.
- **`justfile`**, **`scripts/staging.sh`** — recipes that symlink a mod's folder from any branch's checkout into the TF3 staging area (README, "Switching the staging link between branches").
- **`NOTES.md`** — engine findings for Line of Credit (journal categories, rank, ticks, saves, campaign, notifications). Items tagged **LIVE** still need checking in a running game.
- **`mods/urban-development/`** — Urban Development: the RCI demand bars (read-only) and the town growth control (off by default; changes town development when on). Pure modules (`config.tl`, `demand.tl`, `town_target.tl`, `xp.tl`, `pace.tl`, `roads.tl`, `type_steering.tl`, `districts.tl`, `density.tl`, `held_places.tl`, `depot_rule.tl`, `growth_*.tl`) take no engine globals; only `town_label.script.tl`, `held_places_window.script.tl`, `town_growth.script.tl`, `transport_reader.tl`, `timing.tl`, `district_seeds.tl`, `road_lock.tl` and `depots.script.tl` (the district depot and market), and `reputation_hook.script.tl` with `town_reputation.script.tl` (which runs in place of the base towns script) talk to the engine. The growth control never sends `makeTownUpdateSizeCmd` (it adds streets) and must give towns their development back when the option is off or on any error, and unlock the roads it locked when the option is off. Docs: `docs/urban-development/`. Tests: `tools/test.sh`.

## Teal

Mod scripts and pure modules are typed Teal (`.tl`); the game loads them directly. Details and sources: [`docs/api/teal.md`](docs/api/teal.md).

- **Stays Lua:** `.res.lua` and `.css.lua` (and `.gs.lua`): the game reads them as `data()` files. Specs and `tools/` are Lua too.
- **Module shape:** a `.tl` file returns its module table and defines no `data()`. Load modules with `ug_require "<path>.tl" as Type` (real extension, a relative or `<modId>::/` path); never a dotted `require`.
- **Types:** our declarations are `global record` types in `mods/*/tealdef/*.d.tl` (not shipped), loaded through `tealdef/all_def.tl`. The game's declarations are never committed to the repo.
- **Nil:** Teal refuses only indexing and looping on a `T | nil` value; test it with `is nil`. Nil marks on game values go in `ci/stubs`: `just check` and CI catch them, `tools/typecheck.sh` alone doesn't. What Teal misses: [`docs/api/teal.md`](docs/api/teal.md#nil).
- **Check before committing:** `tools/typecheck.sh` (needs the game installed; `TF3_DIR` if it is not in a default Steam folder) and `tools/test.sh`.
- `just check` runs both of those (tools/check.sh) and explains what is missing; `just log [file]` shows our mods' errors, warnings and Lua exceptions, including those our scripts catch, with stack traces, from the game's latest log (or the given one). Test steps for a new build start with the short run and log check in README, "Checking the game's log". `just validate [mod]` starts the game program for about 15 s to run its `--validate` ([`docs/api/mod-validator.md`](docs/api/mod-validator.md)), and the start overwrites `crash_dump/stdout.txt`. Agents must not run it, or start the game program any other way, unless asked to; its tests (`tools/test_validate.sh`) use a fake program.
- When you add or rename a `.tl` file in `urban-development`, list it in `_content.json` (`packaging_spec.lua` checks this).
- Do not edit `mods/urban-development/trexarming_urban_development/` casually: it is the folder the staging link loads into the game.

## Sources of truth (Line of Credit)

- **Engine findings:** [`NOTES.md`](NOTES.md)
- **Generic API reference:** [`docs/api/README.md`](docs/api/README.md)
- **Modding best practices (generic):** [`docs/api/modding-best-practices.md`](docs/api/modding-best-practices.md)
- **LoC engine integration:** [`docs/line-of-credit/README.md`](docs/line-of-credit/README.md)

## Architecture rules (Line of Credit)

- **Pure modules** (everything under `res/scripts/loc/` except the engine adapter, `engine_adapter.tl`) must not reference `api`, `game` or any other engine global; the one exception is `ug_require`, which `ledger.tl` uses to load `config.tl` by relative path. A test checks `api` and `game`. Only the engine adapter and the game script talk to the engine; both are planned and not yet in the tree.
- Pure functions take `(state, now, ...)`, where `now` is a month index. They never mutate their input, and return either `newState, effects` or `nil, errorMessage`. `effects` is a list of `{kind = "draw"|"payment"|"fee"|"repay", amount, principal, interest}`. The adapter books them through the journal: draws and repayments as `LOAN`, interest as `INTEREST`, fees as `OTHER` (see NOTES.md §1).
- **Money is whole dollars stored as integers.** Round with `ledger.round`, and give the last payment of a batch the remainder so totals are exact.
- **State** lives only in game-script state (`state:get()`/`state:set()`) and carries `version`. Bump `config.STATE_VERSION` and add a step to `migrations` in `ledger.tl` for every incompatible change. `migrate` also fills in missing fields with defaults. Module-level variables can only be caches, because game scripts run in several Lua states.
- **The game script is the only writer of the ledger.** The GUI only reads state and sends script events.
- **Event names are global.** Prefix every event with `LineOfCredit_` (for example `LineOfCredit_Draw`, `LineOfCredit_Repay`, `LineOfCredit_SetAutoDraw`) so they can't collide with base events such as `Repay`.
- Month turns are processed one at a time and idempotently, from the stored last processed month up to the current one (NOTES.md §4: base on game time, not the calendar).
- Write Teal. The Lua it generates (`gen_target = "5.1"`, no compat53) must run on Lua 5.2, the version the game embeds, so avoid `//`, bitwise operators and 5.3+ library functions.

## Dev tools

- **One toolchain:** Lua 5.2.4, just and tl 0.24.1, pinned in `mise.toml` and `tools/env.sh`. `tools/setup.sh` (`just setup`) installs them; it is idempotent, safe to run in several worktrees at once, and keeps tl in `~/.cache/tv3-mods` (shared by all worktrees).
- A SessionStart hook (`.claude/settings.json`, `tools/session-start.sh`) runs it in every session and puts the pinned `just` and `lua` first on PATH (through `CLAUDE_ENV_FILE`), so `just check` and `lua -v` use them; its timeout is 300 s, enough for a first install. The `tools/` scripts use only that Lua and exit with "run just setup" when it is missing.
- Never install another Lua, luarocks or Teal compiler, and never use Homebrew's or the system's. If setup fails (the hook prints `SETUP FAILED`), stop and report the output to the user.

## Tests

```bash
tools/test.sh           # Generates Lua from the .tl files into .build/, then runs both mods' specs
tools/typecheck.sh       # types, against the installed game's declarations
```

The runners are dependency-free; only the pinned tools are needed (see Dev tools). Modules load in the specs through `tools/game_require.lua`, which follows the game's resolution rules. Add specs to `mods/line-of-credit/tests/*_spec.lua` and register new spec files in `mods/line-of-credit/tests/run.lua`. Assert failures with `T.fails("pattern", fn(...))`, putting the call last so all of its return values reach the assertion. CI (`.github/workflows/test.yml`) runs one job on Lua 5.2: a type check against the stand-ins in `ci/stubs` (`TL_STUBS=1`). That check does not verify engine calls; only `tools/typecheck.sh` with the game installed does. CI must stay green.

Urban Development's specs that load a script or a module that talks to the engine run in one shared fake of the game, `mods/urban-development/tests/fake_game.lua`. It behaves as the game was seen to behave, each behaviour names its source (**game** or **files**), and a call or component type it has no recorded behaviour for fails the spec.

- **A newly learned game fact goes into the docs and the shared fake in the same change.** Don't fake the game inside a spec, and don't add a guess to the fake: find the behaviour in the game's files or have it tested in the game first.
- **Every script's spec runs three standard cases:** a new game (the state is an empty table), an event before the first update, and an entity removed between steps. Leave out only those that can't happen to that script (the town label has no state and gets no events).

## Current design (Line of Credit)

- **Batches:** draws in the same month share one batch, which snapshots the line's rate, term and grace. Payments start at `firstPayMonth = drawMonth + 1 + graceMonths`. Each payment is `round(P/m) + round(I/m)`, and the last payment takes the remainder.
- **Month turn:** `advanceTo` closes the month's batches, bills batches out of grace (oldest first), and updates credit history. Auto-draw needs the cash balance, so the adapter books those payments and then calls `autoDraw(state, now, cashAfterPayments)`.
- **Rollover:** `firstPayMonth` never changes. The current month's open batches are re-priced like any other batch.
- **Auto-draw guardrails:**
  - Auto-draws go into their own batch for the month with `graceMonths = 0`, whatever the line's grace. Manual draws keep the line's grace.
  - The first auto-draw check after a month turn marks its draw `coversLoCPayments = true` when that turn's LoC payments were what pushed cash below the trigger. `ledger.autoDrawWarning(state)` returns `{active, count, window}`, with `count` covering the last 12 months, for the UI warning.
- **LoC credit history:** `history.locCreditableRepaid` counts gross principal repaid, scheduled and manual, with two exceptions:
  - A manual repayment counts only for principal in batches whose snapshotted `firstPayMonth <= now`, i.e. batches out of grace. Same-month draw-and-repay therefore earns nothing.
  - Every auto-draw subtracts its principal, so a line that funds its own payments earns nothing.

  At each month turn, the line earns +1 point each time this total passes another multiple of the current limit, tracked by `locLimitMultiples` as a high-water mark. For example, drawing ⅓ of the limit and repaying it three times earns 1 point. Base-loan payoffs earn +1 each via `recordBaseLoanRepaid`.
- **Mod folder:** `mods/line-of-credit/trexarming_line_of_credit/`, named after the `modId` `trexarming_line_of_credit`.
