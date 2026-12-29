# Modding best practices and performance guidance

Generic guidance for Transport Fever 3 mods in this monorepo. It is **not** tied to any single package.

Labels used below:

| Label | Meaning |
|-------|---------|
| **Official** | Urban Games / TF3 wiki (or the language authors for Lua) |
| **Community** | Third-party docs, forums, Steam discussions, TF2-era community practice |
| **Language** | Lua language performance material (not TF-specific) |

---

## Official — Urban Games / TF3 wiki

The [Modding Manual](https://wiki.transportfever3.com/doku.php?id=modding:start) is part of the Transport Fever 3 Wiki at wiki.transportfever3.com. Its Start page describes the wiki as "a collaborative work of the Transport Fever 3 development team at Urban Games and the Transport Fever community". The site is on the game's own domain, lists Urban Games in its footer, and links the Urban Games contact page, so it is the game's official wiki, with community contributions. It is the **starting point for mod structure, `mod.json`, mod parameters and run scripts, resource types and publishing**; see [mod-packaging.md](mod-packaging.md) for how our docs line up with those pages.

Wiki coverage of scripting is partial. In the manual's Scripting section, "Game Scripts" and "User Interface" are marked "Coming Soon", and there is no GUI/React page. The API Reference page links the wiki's own generated scripting reference ([stable](https://wiki.transportfever3.com/script-doc/), [preview](https://wiki.transportfever3.com/preview-script-doc/)) and says the reference is not yet complete.

### Assets and content (**Official**)

[Common Pitfalls and Best Practices](https://wiki.transportfever3.com/doku.php?id=modding:general:bestpractice) and [Guidelines & Requirements](https://wiki.transportfever3.com/doku.php?id=modding:general:guidelines) are the primary official checklists. They are **asset-heavy**: draw calls, LODs (about a quarter of the triangles per lower LOD), light count and range, glass sorting, and Model Editor stats. Script mods without meshes still inherit the Mod Hub / tech rules from Guidelines.

### Scripting rules on the official wiki (**Official**)

Guidelines’ scripting section is thin. The rules that matter for script mods:

- Use only the **official scripting API**.
- Handle edge cases gracefully.
- Console / platform constraints: no custom shaders; **no gameplay changes that compromise performance**.
- Unpacked mod size cap (500 MB) and other Mod Hub requirements on the same page.

There is **no** dedicated official guide for game-script hot paths (per-`update` budgets, entity-query cost, save-state size).

### Game Scripts wiki page (**Official**, TF2-shaped)

[Game Scripts](https://wiki.transportfever3.com/doku.php?id=modding:scripting:gamescripts) covers engine vs GUI threads, no direct shared variables across those threads, and the usual callbacks (`update`, `postUpdate`, `handleEvent`, `guiUpdate`, `guiHandleEvent`) plus save/load. The page carries a banner that it is **not yet adapted for Transport Fever 3**, so treat structure as TF2-shaped and verify against TF3 Teal stubs and shipped base scripts. Its `save` / `load` callbacks and `game.interface.sendScriptEvent` are TF2 (see [game-script-lifecycle.md](game-script-lifecycle.md)). It is thin on performance.

For TF3 lifecycle and state as observed from base sources in this repo, see [game-script-lifecycle.md](game-script-lifecycle.md).

### Transformators (**Official**, vehicle animators)

[Vehicle Advanced Topics — Transformators](https://wiki.transportfever3.com/doku.php?id=modding:vehicles:advancedtopics) states that transformator update functions have **no `api` except `api.type`**, “to minimize the performance impact,” and that less complex transformators perform better. That restriction is for **vehicle transformators**, not for ordinary game scripts. Do not read it as a general ban on `api` in `.gs` scripts.

---

## Community — TF2 / TF3 practice and gotchas

These are **not** Urban Games–authored. They are widely cited for script mods and remain useful until TF3 has richer official scripting performance docs.

### Lua API reference (**Community**)

[TF3 Lua API reference](https://tf3-docs.transportfever.net/en/reference/index.html) on tf3-docs.transportfever.net. The site is an unofficial fan site, not affiliated with Urban Games. It generates pages from the game's Teal definitions (`base/tealdef`, `api/tealdef`) and adds notes and usage counts from the base game. Use it for **lookups** (record fields, function signatures, which base scripts call what). The installed game's files and in-game tests win when they disagree with it, and so do the wiki pages above.

### Community scripting overview (**Community**)

[tf3-docs scripting guide](https://tf3-docs.transportfever.net/en/guides/scripting.html) documents engine vs GUI, commands, and game-script callbacks from shipped Teal definitions. It is community-maintained. It infers `update` ≈ each simulation step and `guiUpdate` ≈ each frame from mission sources.

### Keep save payloads small (**Community**, TF2)

Large tables returned from `save` can be serialized often and cause severe slowdowns or crashes. Avoid stuffing big caches into persisted state. Prefer durable essentials in script state and rebuild caches. Community discussion (TF2): [Frequent Event Save harms large mods](https://steamcommunity.com/app/1066780/discussions/0/4859966604380681002/). The same thread calls out `print` in `guiUpdate` as harmful.

### Avoid expensive entity scans on hot paths (**Community**, TF2)

Broad queries such as `game.interface.getEntities` (especially with full data) are expensive. Prefer narrower queries or newer component-oriented APIs when available. Community thread (TF2): [game script API / getEntities cost](https://www.transportfever.net/thread/18137-game-script-api-res-constructionrep-getall/).

### Cheap per-tick work (**Community** practice + base patterns)

`update` and `guiUpdate` run frequently. Keep each call light: skip work when the simulation is paused (`dt == 0`) or when balance / mode makes the mod a no-op; do expensive catch-up infrequently and idempotently; avoid allocating or scanning the world every step. Durable data belongs in `state:get()` / `set()` because game scripts run in more than one Lua VM — see [game-script-lifecycle.md](game-script-lifecycle.md).

### Slice long work over frames (**Community**)

Two UI-side mods spread a long job over frames from `guiUpdate`:

- [TF3OpenAPI road names](https://github.com/k8se10/TF3OpenAPI/blob/main/re_notes/map_export/road_names.md): a coroutine that yields after 3 ms of a frame (its path when its native worker thread is not available).
- [tf3-dashboard](https://github.com/M1r077/tf3-dashboard/blob/main/docs/DETAILS.md): a resumable job that runs steps within a budget of 2 ms a frame (50 ms for a short time after the player uses its dashboard; the first pass after loading is not throttled).

For game-script threads and the GUI's parallel calls, see [game-script-lifecycle.md](game-script-lifecycle.md#threads-and-parallel-work).

---

## Language — Lua performance

TF3 game scripts run on Lua. Nothing below is Urban Games policy; it is general Lua advice that applies on hot paths (`update`, `guiUpdate`, transformator updates, tight loops).

### Prefer locals (**Language**)

[Roberto Ierusalimschy — Lua Performance Tips](https://lua.org/gems/sample.pdf) (Lua Programming Gems, ch. 2): locals are faster than globals; cache frequently used functions and values in locals on hot paths. Same theme on [lua-users Optimisation Coding Tips](http://lua-users.org/wiki/OptimisationCodingTips).

### Reduce table and GC churn (**Language**)

Ierusalimschy’s tips emphasize **reduce / reuse / recycle** for tables: avoid building fresh tables every iteration when you can reuse one; measure before optimizing. [lua-users Optimising Garbage Collection](http://lua-users.org/wiki/OptimisingGarbageCollection) covers pooling / reuse to cut GC pressure. Heap allocation (tables, closures) is relatively costly on paths that run every sim step or every frame.

Default garbage collection is usually fine; tune or stop/restart the collector only when you have measured a problem ([Lua reference manual — Garbage Collection](https://www.lua.org/manual/5.2/manual.html#2.5); same themes in 5.1 and later manuals).

### Target runtime in this monorepo

Mods here target **Lua 5.2**, the version the game embeds (**files**: the `TransportFever3` binary names "Lua 5.2", and `base/init.lua` uses `package.searchers`, which LuaJIT lacks). Avoid `//`, bitwise operators and 5.3+ library functions. That is a **repo convention**, not an Urban Games rule.

---

## Quick orientation

| Concern | Where to look | Label |
|---------|---------------|-------|
| Draw calls, LODs, lights, glass, Model Editor | [Best practice](https://wiki.transportfever3.com/doku.php?id=modding:general:bestpractice), [Guidelines](https://wiki.transportfever3.com/doku.php?id=modding:general:guidelines) | Official |
| Official API only, edge cases, console perf | [Guidelines](https://wiki.transportfever3.com/doku.php?id=modding:general:guidelines) | Official |
| Game-script callbacks / threads (wiki still TF2-shaped) | [Game Scripts](https://wiki.transportfever3.com/doku.php?id=modding:scripting:gamescripts) | Official |
| Transformator `api` restriction | [Vehicle advanced topics](https://wiki.transportfever3.com/doku.php?id=modding:vehicles:advancedtopics) | Official |
| Modding manual start (structure, `mod.json`, params, resources, publishing) | [Modding Manual](https://wiki.transportfever3.com/doku.php?id=modding:start) | Official |
| Wiki-generated scripting reference | [stable](https://wiki.transportfever3.com/script-doc/), [preview](https://wiki.transportfever3.com/preview-script-doc/) | Official |
| Lua API lookups (fields, signatures) | [tf3-docs reference](https://tf3-docs.transportfever.net/en/reference/index.html); installed files win on conflict | Community |
| TF3 scripting from Teal | [tf3-docs scripting](https://tf3-docs.transportfever.net/en/guides/scripting.html) | Community |
| Save size, `getEntities`, hot-path cost | Steam / transportfever.net threads linked above | Community |
| Locals, tables, GC | Ierusalimschy PDF, lua-users tips | Language |
| TF3 lifecycle as documented in this repo | [game-script-lifecycle.md](game-script-lifecycle.md) | Repo (from base Teal / scripts) |
