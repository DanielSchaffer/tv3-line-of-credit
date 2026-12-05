# Transport Fever 3 API reference (Line of Credit mod)

Reference for the engine APIs the Line of Credit (LoC) mod depends on. Sources are the base game Teal sources shipped in `base/content/*.zip`, type definitions in `api/tealdef/api/*.d.tl` and `base/tealdef/**`, repo `NOTES.md` (branch `cursor/phase0-notes-e346`), and the local install survey in the Project store (`internal/local-api-survey.md`). Paths below are inside those archives unless noted.

**Confidence:** Facts traced to sources are stated as such. Items that still need a running game are marked **LIVE**.

## Topics

| Doc | What it covers |
|-----|----------------|
| [finance-journal-loans.md](finance-journal-loans.md) | Journal categories, `makeJournalBookAssetCmd`, player `Account`, base loan state and billing |
| [company-rank.md](company-rank.md) | Company progression state, ranks, XP, Tycoon mod interaction |
| [game-script-lifecycle.md](game-script-lifecycle.md) | `GameScript` / `GameScriptWithGui`, state, subscriptions, lifecycle events |
| [events.md](events.md) | `makeScriptingSendEventCmd`, naming, engine vs GUI delivery |
| [time-and-ticks.md](time-and-ticks.md) | `GAME_TIME`, default durations, `update` / `dt`, calendar vs simulation time |
| [gui-react-plugins.md](gui-react-plugins.md) | React extension points, tools/windows, game bar |
| [builder-proposals.md](builder-proposals.md) | `builder.proposal*` events, costs, permit-style return values |
| [notifications.md](notifications.md) | Notification types, `Notifications` events, GUI data |
| [mod-packaging.md](mod-packaging.md) | `mod.json`, run hooks, params, bundled-mod layout |

## Game source locations (macOS Steam)

| Path | Contents |
|------|----------|
| `~/Library/Application Support/Steam/steamapps/common/Transport Fever 3/base/content/` | `game_mechanics.zip`, `gui.zip`, `scripts.zip`, … (full Teal sources) |
| `…/api/tealdef/api/` | Public API stubs (`cmd.d.tl`, `engine.d.tl`, `util.d.tl`, …) |
| `…/base/tealdef/` | Shared record definitions (e.g. `scripts/journal.d.tl`) |
| `…/mods/release/` | First-party script mods (`urbangames_*`) |

A read-only extract of the content zips may exist at `/tmp/tf3src/` on Daniel's machine.

## LoC usage map

| LoC concern | Primary APIs |
|-------------|----------------|
| Draw / repay / interest / fees | `api.cmd.makeJournalBookAssetCmd`, `JournalEntry.Type` |
| Eligibility tier | `company_progression_util.getCompanyProgressionState`, `getMaxRank` |
| Month turns | `GAME_TIME.gameTime`, `api.util.getDefaultMonthDuration` |
| GUI ↔ engine | `makeScriptingSendEventCmd`, prefixed event names |
| Credit indicator / window | `GameBarInfoDisplayExtension`, `ModEntryPointExtension`, `registerToolWithWindow` |
| Build pre-funding | `builder.proposalCreate` in `guiHandleEvent` |
| Auto-draw alerts | `Notifications` / `add` |
| Disable in missions / sandbox | `initMission`, `getModParams`, `getPlayersBalance`, `BaseConfig` |