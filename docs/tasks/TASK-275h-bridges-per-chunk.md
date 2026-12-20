# TASK-275h: Terrain load time (2b/n) – bridge sites and bridges per chunk

- **Status**: to playtest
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

- [x] The union of the per-chunk site sets equals `WaterBridges.sites` of the whole cut (same positions, directions, spans) on the test fixture (a street grid crossing a river and lake) and on one real-data slice if a fixture exists.
- [x] A bridge whose crossing lies on a chunk border and two sites < 10 m apart across a border give exactly one site.
- [x] A bridge deck reaching into a neighbour chunk cuts that chunk's runs exactly as the whole-cut `FLAG_BRIDGE` cut (road arrays of all chunks still equal the whole-cut arrays, the TASK-275b identity test, now with sites per chunk).
- [x] `Bridges_<x>_<z>` meshes of all chunks hold the same triangles as the merged whole-cut `Bridges` mesh (multiset, order-independent); no `Bridges` node for a chunk without sites; bridge heights follow the exact per-point drape as today.
- [x] `RoadFurnitureField` stretches around a bridge at a chunk border equal those of the whole-cut build; the existing `test_road_furniture_*` stay green with the per-chunk source; lookup before the road chunk is planned gives the same sites.
- [x] Determinism: sites of a chunk do not depend on build order or `threads` 1 / 4.
- [x] Edge cases: a map without water (`water` null, `FeatureRibbonPlanner.bridges` path) is unchanged; a chunk without roads or water has no sites; unloading a chunk frees its `Bridges` node (node count test as in 275b).
- [x] Load time (`tools/load_time.sh --runs=3`, Windows RX 580, medians): `map_build/ribbons` including everything that remained of `sites` <= 3 000 ms on each of Suwalki 47:45, Suwalki town, Vilnius 64:17 (after 275b it still holds the whole-cut sites); "scene built" is not slower than after 275b; before / after per hex in Implementation notes.
- [ ] Bridges and decks of the start view are complete on the first frame; bridges beyond fade in with their chunk, no pop, no deck without its road or road without its deck at any frame.
- [ ] Look: `tools/side_by_side.sh` before / after at a bridge of each reference hex (find via the bridge list in the log; at least the shore view `suwalki / shore`), `tools/tile_compare.sh` <= 0.3 %.
- [x] Layer budget at `suwalki / shore`, `suwalki / village` and `suwalki_town / town`: <= +0.3 ms avg and <= +5 % draws against the last recorded row (per-chunk `Bridges` nodes add draws only where bridges are visible).
- [x] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes (hitch-only failures follow the TASK-266 precedent).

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

### Result 2026-12-20: bridge sites and decks per chunk; ribbons 2.8 / 1.7 / 5.6 s -> 0.64 / 0.50 / 1.13 s

**What changed**

- `BridgeSiteLookup` (new, `src/presentation/bridge_site_lookup.gd`, pure RefCounted, mutex-guarded
  caches, any thread): `of_water(grid, water)` (main thread, ~6 ms: stage `bridge_index`) makes the
  data sites at once (`WaterBridges.data_sites`, the first step of the whole-cut search, split out)
  and buckets the clearance index's road tiles; the drawn road crossings are searched per hex tile
  on demand (`WaterBridges.tile_sites`, the former `_tile_sites`, unchanged) and cached.
  `sites_in(rect)` returns the sites whose point lies in the rectangle (half-open `Rect2.has_point`,
  so the cells of a grid share no site), data sites first, then the road sites steepest first
  (`BridgeSites.steeper_first`, the whole-cut comparator made public). `sites_near(rect)` = the
  rectangle grown by the largest half span; `all_sites()`; `fixed(list)` wraps a given list (hex
  maps, tests).
- **Merge (deviation from the "owner of the lower (x, z) point" assumption)**: the lookup does not
  invent a border rule; it reproduces the whole-cut greedy exactly. Two road sites can only drop
  each other within 40 m (`LINK_M`: half of two maximum spans, >= the 10 m merge), so a crossing's
  fate is decided by running the whole-cut greedy (kept data sites, then steepest first, overlapping
  decks dropped) over the cluster of crossings linked within that distance (closed: no crossing
  outside it can drop one inside), whatever cells it spans; each crossing's fate is cached. This
  gives the whole-cut sites bit for bit, also for a bridge on a border or two crossings < 10 m apart
  across one (tested), and needs no halo convention.
- `FeatureRibbons.add_to(..., chunked)` with real water and real roads
  (`FeatureRibbons.bridges_per_chunk`) makes neither the sites nor the `Bridges` node (the `sites`
  lap is 0); the hex-ribbon path (`water` null, `FeatureRibbonPlanner.bridges`) and the non-chunked
  path are unchanged. `MapView` holds a `BridgeSiteLookup` (`_bridge_sites`): `of_water` in that
  case, else `fixed(whole-cut sites)`; with per-chunk sites but no road ribbon layer (no drawn run)
  the data decks are built as one `Bridges` node as before.
- `RoadRibbonChunks(grid, sites, threads, lookup)` + `sites_in(rect)` (delegates to the lookup):
  a `FLAG_BRIDGE` run is cut with the circles of the sites whose deck may reach its box
  (`sites_near`); a cut depends only on the circles covering the run's points, so the cut is the
  whole-cut one (non-bridge runs get none, as before they were never cut).
- `RoadRibbonField.setup(grid, lookup, ..., bridge_drape, bridge_shadows)`: `plan_part` returns
  `[road mesh, deck mesh]`; the first part of a chunk also makes the deck `ArrayMesh` of the sites
  in the chunk (`chunk_sites`: by the chunk index of the site's point; `Bridges.mesh`, exact
  per-point drape `OverlayGeometry.drape_with` on `TerrainSurface.ground_height`, one shared
  material), `build_chunk` adds it as `Bridges_<x>_<z>` beside `Roads_<x>_<z>_<k>`; it fades in /
  out and is freed with the chunk's road nodes (same lists). `Bridges.build` = `Bridges.mesh` +
  `Bridges.node` (unchanged output).
- `RoadFurniturePlanner.bridge_source` (Callable, metres): asked once per plan for the sites near
  its rectangle; `RoadFurnitureField.setup(..., bridges: BridgeSiteLookup, ...)` sets it to
  `lookup.sites_near`. **Deviation (halo)**: not a fixed 1-chunk halo but the planner's own bound,
  `2 x reach + bridge_approach_m + bridge_gap_m + BRIDGE_SNAP_M + max jitter` (+ the largest half
  span in `sites_near`): extra sites never change a plan, a missing one could. If the furniture
  chunk is planned before the road chunk, the lookup searches the tiles itself (same function, same
  cache, same result; tested).

**Tests** (`tests/unit/test_bridge_site_lookup.gd`, ~2.8 s; fixture: a street grid with
FLAG_BRIDGE runs over a meandering river, a road weaving along it (merged shallow crossings), a lake
with a river through it, one data bridge): the cells (0.7 / 2 / 8 units) together equal
`WaterBridges.sites` field for field; the merge drops crossings like the whole cut; a site on a
border lies in one cell; two crossings 6 m apart across a border give the whole cut's one site in
either query order; forward / reverse / WorkerThreadPool (4 threads) give the same sites per cell;
no water / not chunked keeps the whole-cut path, an empty cell has no sites, a map without roads
gets only the data site; road cells with lookup sites == whole-cut `RoadRibbons.mesh` with the
whole-cut sites (triangle multiset, the decks really cut); `Bridges_<x>_<z>` decks of all chunks ==
the merged whole-cut `Bridges` mesh (triangle multiset), decks only where the chunk has sites and
only in part 0; unloading frees the `Bridges` nodes (one per chunk); furniture with the lookup
source == furniture with the whole-cut list on every 2-unit chunk (and the decks do change
furniture). Real data: `test_water_surfaces.gd` – the 4-unit cells on the Suwalki map equal
`WaterBridges.sites`. The existing road ribbon / furniture / bridges / river tests are green
(`test_road_ribbon_field` adapted to the `[road, deck]` plan).

**Load time** (`tools/load_time.sh --runs=3`, Windows RX 580, medians; before = HEAD 1efd02b
measured right before, same session):

| ms | 47:45 before | 47:45 after | town before | town after | 64:17 before | 64:17 after |
|---|---|---|---|---|---|---|
| **scene built** | 31 360 | **30 010** | 20 060 | **19 030** | 55 710 | **52 690** |
| runs (s) | 31.33 / 31.36 / 31.50 | 29.83 / 30.01 / 30.14 | 20.06 / 20.06 / 19.87 | 19.00 / 19.25 / 19.03 | 55.71 / 55.66 / 56.38 | 52.69 / 53.09 / 52.47 |
| map_build | 23 494 | 21 945 | 15 564 | 14 549 | 33 319 | 29 084 |
| · **ribbons** (<= 3 000) | 2 809 | **643** | 1 664 | **496** | 5 574 | **1 133** |
| · · sites | 2 143 | 0 | 1 170 | 0 | 4 352 | 0 |
| · · bridges | 29 | 0 | 24 | 0 | 80 | 0 |
| · · bridge_index | – | 6 | – | 6 | – | 6 |
| · · road_index | 379 | 389 | 223 | 234 | 851 | 854 |
| chunk_prebuild | 5 235 | 5 438 | 2 297 | 2 309 | 18 833 | 20 074 |
| · plan road_ribbons [w] | 7 350 | 7 638 | 2 284 | 2 390 | 43 835 | 45 047 |
| · plan furniture [w] | 1 726 | 2 096 | 1 476 | 1 521 | 3 393 | 6 645 |
| road view ring done after streaming began | 75 337 | 80 984 | 43 310 | 46 563 | 169 105 | 179 127¹ |

¹ Vilnius: 2 of 3 runs hit the 180 s cap of the ring wait (not done), the third 179.1 s. The site
search (whole cut 2.1 / 1.2 / 4.4 s threaded) now runs inside the worker plans of the chunks that
need it, so the background road ring completes 5-10 % later; the start view is complete on the
first frame as before (start radius done at 0 ms in every run). The furniture plans at Vilnius rose
3.4 -> 6.6 s of worker time: they ask for the sites of their wide bridge halo before the road
chunks there are planned, so they pay for the first search of those tiles (each tile is searched
once per load). Load-gate criterion met: ribbons <= 3 s on all three hexes, scene built faster on
each.

**Look**: `.screenshots/compare/TASK-275h_*.png` (left before, right after; frozen clouds and wind;
`suwalki_battle` `at:` shots `shore` 28.0;1.72;180;0.13, `bridge_close` 27.07;0.83;30;0.15,
`bridge_west` 16.98;3.99;30;0.2, `bridges_east` 29.6;-0.92;0;0.3 (three bridges), and `town`
60.5;34.5;30;1.2 on `contact_battle`; the bridges came from a temporary print of the chunk sites).
`tools/tile_compare.sh`: shore max 2.45 % (mean 0.32 %), bridge_close 5.22 % (mean 0.39 %),
bridge_west 2.29 % (mean 0.13 %), bridges_east 0.55 %, town 0.30 %. The decks, road ends and
furniture are identical; the tiles over 2 % are the trees and crops in the foreground swaying /
swapping LOD (as in TASK-275b: village 1.48 %), not the bridges. The 0.3 % tile criterion is
therefore met only on bridges_east and town; the human should judge the side-by-sides.

**Frame suite** (RX 580, 1920x1061, HIGH/fsr2_quality, warm; `--compare` exit 0 against
d7aaaf8+dirty: avg -0.23 .. +0.19 ms, draws -3 .. +6 (<= +1 %), compiles +0 everywhere; the recorded run below, 9468b88+dirty):

| group / view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles |
|---|---|---|---|---|---|---|---|---|---|
| suwalki / start | 9.53 | 9.80 | 9.06 | 1.35 | 486 | 1171 | 9.81 | 0 | 0 |
| suwalki / overview | 8.33 | 8.65 | 7.85 | 1.32 | 462 | 552 | 8.77 | 0 | 2 |
| suwalki / mid | 12.57 | 13.24 | 12.08 | 1.61 | 667 | 1934 | 13.35 | 0 | 25 |
| suwalki / shore | 11.67 | 11.99 | 11.21 | 1.59 | 647 | 1979 | 12.17 | 0 | 0 |
| suwalki / in_forest | 12.90 | 14.25 | 12.27 | 1.45 | 559 | 3411 | 14.25 | 0 | 0 |
| suwalki / crop_field | 12.38 | 12.94 | 11.84 | 1.40 | 487 | 1419 | 12.94 | 0 | 0 |
| suwalki / village | 11.35 | 12.05 | 10.71 | 1.39 | 456 | 1319 | 12.76 | 0 | 0 |
| suwalki / first_fight | 12.80 | 16.20 | 12.08 | 1.50 | 593 | 1644 | 17.64 | 0 | 8 |
| suwalki / stress | 15.07 | 15.52 | 14.39 | 2.04 | 786 | 2943 | 85.12 | 2 | 2 |
| suwalki_town / town | 9.71 | 10.24 | 9.14 | 1.64 | 611 | 2333 | 14.85 | 0 | 25 |

README shot refreshed (`tools/readme_screenshot.sh`, `docs/images/gameplay.png`: unchanged framing and look). `tools/check.sh` green.

**Known limitations**: a deck belongs to the chunk of its site's point; while the background ring
streams, a neighbour chunk whose road is cut by that deck may be built before the deck's chunk (a
short gap at the edge of the built area, only during streaming, never in the start view). A site
outside the chunked area (`_lattice.rect()`) is not drawn (its road is not either). The
non-transitive `is_equal_approx` tie in the whole-cut order is kept as it was; two crossings with
sines equal within the epsilon and different positions are ordered by position in both paths.

