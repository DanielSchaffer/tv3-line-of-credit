# Industry rules: when a batch is made and how long it waits

How an industry's stock-list rule runs. Tags as in [README.md](README.md): **game**, **files**, **inferred**. The depot and market are Urban Development's ([../urban-development/README.md](../urban-development/README.md)); facts seen in game with them came from a test build of the same constructions. API calls: [../api/cargo-industry-stocks.md](../api/cargo-industry-stocks.md).

## The wait between batches

- A rule makes a batch (consumes its input, produces its output) and then waits before the next one. The wait is `3,184,000 ms / (rule capacity x productivity)`, whatever the batch size; at 4000 ms a day that is 796 days / (capacity x productivity). **game** (depot with capacity 20 and a 16-item batch waited 159,200 ms at productivity 1; capacity 1 and a 1-item batch waited 3,184,007 ms; some depots wait up to 10 % less, by a factor of their own that stays the same for every batch).
- The wait is fixed when the batch is made, from the productivity at that moment. Changing productivity later does not shorten or lengthen it. **game**
- At productivity 0 the wait is endless (2147483647 ms), so a depot that makes a batch at productivity 0 never makes another, whatever productivity is set later. **game**
- The first batch is made when the industry is built, at productivity 1. **game** (a rule without input makes one item at build and the next about a day later with capacity 800).
- The industry window computes the same duration as `defaultYearDuration / rule capacity` (divided by the boost when above 1), and shows a rule as running while `lastApply.time + lastApply.interval > gameTime`. **files** (`gui/entity_window/industry_react_util.tl`, `GetRuleDurationTextAndBoosted`).

## What a rule needs to make a batch

- `rules[].input` is a list of alternatives, each a list of amounts per input stock (steel mill: `{ { 6, 6 } }` for iron ore and coal, the input stocks listed first; the district market: `{ { 8 } }`). With no input stock the rule is `{ { } }` and always runs. **files**
- That a rule with an empty input stock makes no batch and so starts no wait is **inferred** from how every base industry stops without input. It does not freeze the rule: a depot that had made no batch with its input empty made batches again once a script filled the input (**game**, 2026-12-30, by Daniel).
- The construction param `inputEnabled` (Off) replaces the rule's input with `{ { } }` when the construction is built (`industryutil.lua`), so an industry's rule can change only by rebuilding it. **files**

## Workers (`personCapacity`)

- `industryutil` gives an industry a `PERSON_CAPACITY` component of type INDUSTRIAL only when `stockListConfig.industrialCapacity` (or the param) is set; without it the entity has none. **files**
- Everything in the base game that reads it checks for it first: the industry window (`personCapacity and capacity > 0` decides whether the workplaces row and the worker boost are shown), the industry statistics, `industry_util` (boost fraction), `isPersonCapacityBoosted`, and the "Transport Workers" subsidy (`deliver_workers.script.tl` lists only industries that have `PERSON_CAPACITY`). **files**
- The base workers script (`industries/industry_workers.script.tl`) only touches industries that have `PERSON_CAPACITY` (it drops others from its state) and sets productivity to 1 or to the boost (above 1) from the number of visitors. An industry without workers is never boosted and the script never sets its productivity. **files**
- Industry production itself (stocks, rules, productivity) does not read `PERSON_CAPACITY`. **files** (no read in the industry scripts; the stock list is the engine's).
- A construction's `personCapacity` is set when it is built, so an existing building keeps its workers until it is rebuilt. **inferred**
- The district depot and market have no workers (no `industrialCapacity`). No subsidy offer for them was seen (**game**, 2026-12-30, by Daniel); that nothing else needs workers is **files**.
- A market can be offered the base "Supply Industry" subsidy once a depot has made goods: `deliver_cargo.script.tl` picks any industry with an input cargo that some industry has made (`getAllIndustries`, line 147; `onSpawn`, line 204), skips one that has already made a batch (line 63), and checks neither workers nor owner. A depot is not affected, since nothing makes its trigger cargo. **files**, not tested in game.

## The industry window and an input stock

- The industry window lists every rule input with an amount above 0 as an input stock, with the cargo's name and icon, a "0/capacity" bar and the hint to connect the location to the transport system; no flag on the stock, the rule or the cargo hides one. **game** (the district depot's trigger stock shows like that) and **files** (`industry_react_util.tl`, `industry_util.tl` read no such flag). Hiding it would need a replacement industry window (GUI script), not done.
- A cargo can be carried only from a stock that outputs it, and towns ask only for cargos with a category. A cargo that no stock outputs and that has no category is never loaded or demanded; a warehouse's universal stock would take it only if something delivered it. **files** (`cargo-industry-stocks.md`, `cargo.md`)
