# TASK-275h: Terrain load time (2b/n) – bridge sites and bridges per chunk

- **Status**: blocked
- **Layers**: presentation (`WaterBridges`, `Bridges`, `FeatureRibbons`, `RoadFurnitureField`, the road ribbon layer of TASK-275b)
- **Depends on**: TASK-275b
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering" (bullet "River water and bridges"); Implementation notes of TASK-275b and TASK-275a
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The bridge-site search no longer runs for the whole cut before the first frame: sites and bridge meshes come per chunk together with the roads of TASK-275b, so the whole ribbons stage (roads + bridges) is <= 3 s before the first frame.

## Context

After TASK-275b the only whole-cut part left in `FeatureRibbons.add_to` is `WaterBridges.sites` (after 275a: 3 187 / 1 301 / 6 838 ms on 47:45 / town / Vilnius; measured table of the stage in TASK-275b). Today the sites feed the road cut at decks (`FLAG_BRIDGE` runs), one merged `Bridges` node, and `RoadFurnitureField.setup(..., _bridge_sites, ...)` (decks are kept clear of furniture, ADR 0042).

## Decisions (human interview, 2026-12-17)

1. Bridge sites move into the chunks together with the roads; bridges always match the roads built in their chunk.
2. Data-only bridges (no load-time guessing at drawn road crossings) remain TASK-270's topic; the site rules stay as today.

## Assumptions (designer's call – the agent may deviate with a reason in Implementation notes)

- **[ASSUMPTION] Ownership**: a site is searched by the chunk containing the **crossing point**; its deck may reach into a neighbour. The road cut at a deck reads the sites of the chunk plus a 1-chunk halo, so a neighbour's run is cut by the same site.
- **[ASSUMPTION] Merge across borders**: sites closer than 10 m are merged as today; across a chunk border the merge is decided by the owner of the lower (x, z) point, so the halo lookup gives one site, not two.
- **[ASSUMPTION] Bridges nodes**: `Bridges` becomes one node per chunk (`Bridges_<x>_<z>`) built by the road layer together with `Roads_<x>_<z>`, sharing its fade-in.
- **[ASSUMPTION] Furniture source**: `RoadFurnitureField` reads the sites of its chunk plus a 1-chunk halo from a pure, cached, thread-safe lookup (`RoadRibbonChunks.sites_in(rect)`); if its chunk is planned before the road chunk, the lookup plans the sites itself (same function, same result). The road layer registers before the furniture layer.
- **[ASSUMPTION] Per-chunk site search** uses the same `WaterNetwork.segments_in` index and block threading as today, restricted to the chunk's road segments; a site's span / direction are identical to the whole-cut result.

## Expected saving

-3.2 / -1.3 / -6.8 s of main-thread `sites` before the first frame (it moves to worker plans of the chunks).

## Acceptance criteria (testable)

- [ ] The union of the per-chunk site sets equals `WaterBridges.sites` of the whole cut (same positions, directions, spans) on the test fixture (a street grid crossing a river and lake) and on one real-data slice if a fixture exists.
- [ ] A bridge whose crossing lies on a chunk border and two sites < 10 m apart across a border give exactly one site.
- [ ] A bridge deck reaching into a neighbour chunk cuts that chunk's runs exactly as the whole-cut `FLAG_BRIDGE` cut (road arrays of all chunks still equal the whole-cut arrays, the TASK-275b identity test, now with sites per chunk).
- [ ] `Bridges_<x>_<z>` meshes of all chunks hold the same triangles as the merged whole-cut `Bridges` mesh (multiset, order-independent); no `Bridges` node for a chunk without sites; bridge heights follow the exact per-point drape as today.
- [ ] `RoadFurnitureField` stretches around a bridge at a chunk border equal those of the whole-cut build; the existing `test_road_furniture_*` stay green with the per-chunk source; lookup before the road chunk is planned gives the same sites.
- [ ] Determinism: sites of a chunk do not depend on build order or `threads` 1 / 4.
- [ ] Edge cases: a map without water (`water` null, `FeatureRibbonPlanner.bridges` path) is unchanged; a chunk without roads or water has no sites; unloading a chunk frees its `Bridges` node (node count test as in 275b).
- [ ] Load time (`tools/load_time.sh --runs=3`, Windows RX 580, medians): `map_build/ribbons` including everything that remained of `sites` <= 3 000 ms on each of Suwalki 47:45, Suwalki town, Vilnius 64:17 (after 275b it still holds the whole-cut sites); "scene built" is not slower than after 275b; before / after per hex in Implementation notes.
- [ ] Bridges and decks of the start view are complete on the first frame; bridges beyond fade in with their chunk, no pop, no deck without its road or road without its deck at any frame.
- [ ] Look: `tools/side_by_side.sh` before / after at a bridge of each reference hex (find via the bridge list in the log; at least the shore view `suwalki / shore`), `tools/tile_compare.sh` <= 0.3 %.
- [ ] Layer budget at `suwalki / shore`, `suwalki / village` and `suwalki_town / town`: <= +0.3 ms avg and <= +5 % draws against the last recorded row (per-chunk `Bridges` nodes add draws only where bridges are visible).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes (hitch-only failures follow the TASK-266 precedent).

## Playtest (for the human)

1. Terrain viewer at Suwalki 47:45 and Vilnius 64:17: read the `Load timeline:` line (`ribbons` <= 3 s in total).
2. A bridge in the start view is there on the first frame with its road; a bridge farther away appears with its road chunk, faded in together.
3. A bridge at a chunk border (8-unit grid): deck and both road ends meet, no gap or doubled deck.
4. Roadside furniture (posts, signs) does not stand on a deck, also at a chunk border.

## Player manual

None (load time and internal chunking only).

## Out of scope

- Data-only bridges / removing the guessed crossings (TASK-270).
- Rivers (hex-line ribbon), rail, `WaterSurfaces`, the water network itself.
- Anything about the road strips and fade-in (TASK-275b).

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations; the before / after load-timeline table per hex, the frame-suite rows._
