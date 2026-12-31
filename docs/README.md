# Documentation

| Tree | Audience |
|------|----------|
| [`api/`](api/README.md) | Generic Transport Fever 3 scripting and modding API reference |
| [`game-mechanics/`](game-mechanics/README.md) | How the base game's towns work (growth, buildings, roads, cargo, ratings), with how sure each fact is |
| [`line-of-credit/`](line-of-credit/README.md) | How the Line of Credit package (`mods/line-of-credit/`) uses those APIs |
| [`urban-development/`](urban-development/README.md) | How the Urban Development package (`mods/urban-development/`) uses those APIs |

Cross-cutting (not tied to one mod): [api/modding-best-practices.md](api/modding-best-practices.md) — official wiki, community TF2/TF3 gotchas, and Lua performance guidance, with source labels.

Teal scripts: [api/teal.md](api/teal.md).

**Sources for `api/`:** base game Teal in `base/content/*.zip`, stubs in `api/tealdef/api/*.d.tl` and `base/tealdef/**`. Items that still need a running game are marked **LIVE**.

**macOS Steam paths**

| Path | Contents |
|------|----------|
| `~/Library/Application Support/Steam/steamapps/common/Transport Fever 3/base/content/` | `game_mechanics.zip`, `gui.zip`, `scripts.zip`, … |
| `…/api/tealdef/api/` | Public API stubs |
| `…/base/tealdef/` | Shared record definitions |
| `…/mods/release/` | First-party script mods (`urbangames_*`) |

A read-only extract may exist at `/tmp/tf3src/` on Daniel’s machine.