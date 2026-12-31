# Transport Fever 3 modding API reference

Engine and GUI APIs traced from shipped base sources and `api/tealdef` stubs. Not tied to any single mod.

## Topics

| Doc | Contents |
|-----|----------|
| [modding-best-practices.md](modding-best-practices.md) | Official, community, and Lua performance guidance (not mod-specific) |
| [finance-journal-loans.md](finance-journal-loans.md) | Journal categories, booking commands, player `Account`, base loan script |
| [company-rank.md](company-rank.md) | Company progression state, ranks, XP, bundled Tycoon interaction |
| [game-script-lifecycle.md](game-script-lifecycle.md) | `GameScript` / `GameScriptWithGui`, state, subscriptions, lifecycle events |
| [events.md](events.md) | `makeScriptingSendEventCmd`, subscriptions, engine vs GUI delivery |
| [time-and-ticks.md](time-and-ticks.md) | `GAME_TIME`, default durations, `update` / `dt` |
| [gui-react-plugins.md](gui-react-plugins.md) | React extension points, tools, recipe replacement limits |
| [builder-proposals.md](builder-proposals.md) | `builder.proposal*` events, costs, return values; swapping a construction's file by script; stations need a terminal |
| [notifications.md](notifications.md) | Notification types, `Notifications` events |
| [towns.md](towns.md) | Town capacity targets, the town label recipe, recipe replacement |
| [transport-signals.md](transport-signals.md) | Stop room readings, line room and bus/train modes, road speeds and vehicles a game script can read; the traffic flow overlay (tested in game, except the overlay thresholds) |
| [transport-stops-lines.md](transport-stops-lines.md) | Lines of a stop, line health, vehicle capacities and passenger counts at stops (tested in game unless marked files) |
| [cargo-industry-stocks.md](cargo-industry-stocks.md) | Cargo type files, which vehicles and warehouses take a cargo, industry stock lists and recipes, removing a mod |
| [pathfinding.md](pathfinding.md) | Truck route calls and their cost, a search of your own, adding up a route's time, the fastest truck on sale, ignoring availability years (game and files) |
| [teal.md](teal.md) | Writing mod scripts in Teal: what the game loads, requires, type checking |
| [mod-packaging.md](mod-packaging.md) | `mod.json`, run hooks, params, `_content.json` |