# Documentation

| Tree | Audience |
|------|----------|
| [`api/`](api/README.md) | Generic Transport Fever 3 scripting and modding API reference |
| [`line-of-credit/`](line-of-credit/README.md) | How this repository’s Line of Credit mod uses those APIs (design and integration) |

**Sources for `api/`:** base game Teal in `base/content/*.zip`, stubs in `api/tealdef/api/*.d.tl` and `base/tealdef/**`. Items that still need a running game are marked **LIVE**.

**macOS Steam paths**

| Path | Contents |
|------|----------|
| `~/Library/Application Support/Steam/steamapps/common/Transport Fever 3/base/content/` | `game_mechanics.zip`, `gui.zip`, `scripts.zip`, … |
| `…/api/tealdef/api/` | Public API stubs |
| `…/base/tealdef/` | Shared record definitions |
| `…/mods/release/` | First-party script mods (`urbangames_*`) |

A read-only extract may exist at `/tmp/tf3src/` on Daniel’s machine.