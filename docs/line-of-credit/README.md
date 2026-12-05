# Line of Credit mod — engine integration

How this repository’s Line of Credit mod uses Transport Fever 3 APIs. Generic API facts live under [`../api/`](../api/README.md). Pure ledger rules and batch math are in [`AGENTS.md`](../../AGENTS.md); engine findings are in [`NOTES.md`](../../NOTES.md). The package lives at [`mods/line-of-credit/`](../../mods/line-of-credit/).

## Documents

| Doc | Contents |
|-----|----------|
| [engine-integration.md](engine-integration.md) | Journal adapter, events, lifecycle, scheduling, rank, disables, build pre-fund, notifications, GUI plan |
| [packaging.md](packaging.md) | Planned `modId`, folder layout, params |

## API usage map

| Mod concern | APIs | API doc |
|-------------|------|---------|
| Draw / repay / interest / fees | `makeJournalBookAssetCmd`, `JournalEntry.Type` | [finance-journal-loans](../api/finance-journal-loans.md) |
| Offer tier / eligibility | `getCompanyProgressionState`, `getMaxRank` | [company-rank](../api/company-rank.md) |
| Month / day turns | `GAME_TIME.gameTime`, `getDefaultMonthDuration` | [time-and-ticks](../api/time-and-ticks.md) |
| GUI ↔ engine | `makeScriptingSendEventCmd`, prefixed names | [events](../api/events.md) |
| Indicator + window | `GameBarInfoDisplayExtension`, `ModEntryPointExtension`, `registerToolWithWindow` | [gui-react-plugins](../api/gui-react-plugins.md) |
| Build pre-funding | `builder.proposalCreate` in `guiHandleEvent` | [builder-proposals](../api/builder-proposals.md) |
| Auto-draw alerts | `Notifications` / `add` | [notifications](../api/notifications.md) |
| Missions / sandbox / infinite money | `initMission`, `getModParams`, `getPlayersBalance`, `BaseConfig` | [game-script-lifecycle](../api/game-script-lifecycle.md), [mod-packaging](../api/mod-packaging.md) |
| Base loan payoffs for history | Read `loan.gs` state | [finance-journal-loans](../api/finance-journal-loans.md) |