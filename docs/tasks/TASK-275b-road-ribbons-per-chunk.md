# TASK-275b: Terrain load time (2a/n) – road ribbons per chunk around the camera, background chunks fade in

- **Status**: in progress
- **Layers**: presentation (`FeatureRibbons`, `RoadRibbons`, `RoadJunctions`, `LatticeDrape`, `ChunkManager`, new road ribbon `ChunkLayer`, `road.gdshader`)
- **Depends on**: TASK-275a (done; soft: TASK-270 – it changes the input of the same code, see "Boundary")
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering" (bullets "Roads and rivers", "River water and bridges"); Implementation notes of TASK-266 and TASK-275a
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The terrain viewer (and the battle) no longer waits for the road ribbons of the whole cut: only the chunks the start camera sees are built before the loading screen goes, the rest follow per chunk in the background and fade in. Bridge sites stay whole-cut here (TASK-275h).

## Context

Measured by the TASK-275a load timeline (Windows, RX 580, i5-2500K 4 cores, median of 3 runs, `tools/load_time.sh`), stage `map_build/ribbons`, the largest single stage on every reference hex, all on the main thread's critical path (the "after 275a" column; "before" in Implementation notes of TASK-275a):

| ms | Suwalki 47:45 | Suwalki town | Vilnius 64:17 |
|---|---|---|---|
| ribbons (FeatureRibbons.add_to) | 28 460 | 13 983 | 70 123 |
| · bridge sites (WaterBridges.sites) – stays in 275b, moves in 275h | 3 187 | 1 301 | 6 838 |
| · road plan (RoadRibbons.mesh, threaded) | 9 846 | 4 810 | 21 628 |
| · road drape (LatticeDrape, threaded) | 14 307 | 7 127 | 39 643 |
| · road mesh (ArrayMesh) | 811 | 453 | 1 589 |
| scene built (total) | 75 520 | 46 690 | 161 940 |
| share of "scene built" | 38 % | 30 % | 43 % |

Today (TASK-266): `MapView.build` calls `FeatureRibbons.add_to` once: `WaterBridges.sites` for the whole cut, then `RoadRibbons.mesh` (junctions, strips, junction patches in blocks of 256 / 512 on the pool, joined in order), then `LatticeDrape` over every ribbon point (the exact `TerrainSurface.ground_height` once per near-lattice vertex under a road, each point takes the height of the near-mesh triangle under it), then one `Roads` `MeshInstance3D` and one merged `Bridges` node. The bridge sites also feed the road cut at decks (`FLAG_BRIDGE` runs) and the road furniture. `RoadRibbons.plan` (centrelines, whole cut, cached) feeds the ribbon clearance index (`ribbon_clearance`, 4.9 / 2.5 / 10.8 s: stays whole-cut, out of scope), scatter / grass clearing and the forest masks.

## Decisions (human interview, 2026-12-17)

1. **Approach**: a `ChunkManager` layer `road_ribbons`: plan (strips, junction patches) and exact drape (`LatticeDrape`) per chunk on worker threads, nearest the camera first, the rest in the background. The look stays 1:1: roads lie on the same near-mesh triangles as today. A vertex-shader drape is NOT in scope.
2. **Far roads**: full roads (no coarser LOD), built in the background after the first frame and faded in gently (no pop) – as decided for the TASK-275 series.
3. **Targets**: ribbons stage minus `sites` <= 3 s per hex before the first frame; every road chunk visible from the start camera complete on the first frame; the **view ring** (everything the start camera's view range shows) complete <= 10 s after the first frame; chunks beyond stream in the background and on camera movement like terrain / buildings (the whole Vilnius cut may take longer – accepted, its roads alone are ~61 s of 4-core work); 60 FPS holds while they build.
4. **Split (human, 2026-12-17)**: bridge sites and bridges per chunk are TASK-275h. Here the sites are still found whole-cut before the first frame and passed to the layer (so roads are cut at decks as today).
5. **Roads only**: rivers (hex-line ribbon), rail, `WaterSurfaces` stay as they are.

## Assumptions (designer's call – the agent may deviate with a reason in Implementation notes)

- **[ASSUMPTION] Chunk size**: 8 x 8 units (the `TreeField` / terrain chunk, 1.15 km), so a chunk reads whole near-lattice cells. If a Vilnius chunk plans for > ~150 ms, slice the layer (`parts` / `plan_part` / `assemble`, as the buildings, TASK-195a) – decide from `ChunkManager.stats()`.
- **[ASSUMPTION] Ownership of strips**: the interval between cross sections i and i+1 belongs to the chunk containing the **midpoint** of its centreline segment; a chunk's strip reads the neighbouring cross sections beyond its edge, so the shared cross section appears in both chunks with identical position, across vector, `UV` and `CUSTOM` values (no gap, no overlap, no double quad). Mitre / tangent at a shared cross section come from the whole run, never from the chunk's piece.
- **[ASSUMPTION] Ownership of junction fans**: a junction (shared OSM node) with all its patches / discs / fans belongs to the chunk containing the node; arms starting in the neighbour are trimmed by the whole-run junction rule, so trimmed ends are identical on both sides. Fan vertices stay shared inside the owning chunk; no vertex is shared across chunks (each chunk mesh is self-contained and indexed on its own).
- **[ASSUMPTION] Whole-cut pre-pass (cheap, before the first frame)**: what cannot be done per chunk without changing the result stays whole-cut and cached: `RoadRibbons.courses` (RoadCurves smoothing) and the junction-node table (`RoadJunctions` nodes, trims, rank lifts, tangents). Its cost counts into the 3 s; if it alone exceeds ~1.5 s on Vilnius, measure it and make it lazy per chunk rectangle, noting it in Implementation notes.
- **[ASSUMPTION] Fade-in**: a background chunk's `Roads_<x>_<z>` node fades in through an instance uniform (`fade` 0 -> 1 over ~0.6 s, driven by `_process`; `road.gdshader` multiplies the alpha) or `visibility_range_begin` + `FADE_SELF` if the road shader is in the transparent pass anyway – whichever keeps one pipeline (no new shader compile on the first fade). Chunks built before the first frame appear at fade 1.
- **[ASSUMPTION] Memory / reach**: far chunks are freed beyond 1.2 x the build ring like every other layer; the reach is a `ChunkRings` entry `road_ribbons` (data), HIGH large enough for the start camera's view range and its furthest default zoom (measure from the start view); LOW 0.66 x as everywhere.

## Expected saving

At the first frame: the ribbons stage minus `sites` shrinks to <= 3 s (-25 s / -12 s / -64 s of the plan + drape + mesh work moved to near-ring only); the rest is worker work behind and after it. The wall-clock saving is smaller where the pool is busy with other plans (275a: the build is CPU-bound on 4 cores); the series total is tracked in TASK-275a's table.

## Acceptance criteria (testable)

Load time (`tools/load_time.sh --runs=3`, Windows RX 580, `Load timeline:` line, medians; before / after table in Implementation notes):
- [ ] `map_build/ribbons` minus its `sites` child <= 3 000 ms on each of Suwalki 47:45, Suwalki town, Vilnius 64:17 (now 25 273 / 12 682 / 63 285 ms); it contains the whole-cut pre-pass and the near ring.
- [ ] Every road chunk whose rectangle the start camera's view frustum touches is built before the first frame (test: after `finish_loading` the layer's built set is a superset of those chunks).
- [ ] The view ring (all road chunks within the layer's `ChunkRings` reach of the start camera) is complete <= 10 s after the first frame on each hex (timeline marker `road_ribbons_ring_done` or empty ring queue in `ChunkManager.stats()`; recorded per hex).
- [ ] "Scene built" is not slower than after 275a on any hex (75.5 s / 46.7 s / 161.9 s); the number is in Implementation notes.
- [ ] Timeline rows for the layer (`plan road_ribbons [w]`, `build road_ribbons` in the prebuild rows) so 275a's table stays comparable.

Geometry identity (tests in `tests/unit/`, a 24 x 24 street grid fixture like `test_road_ribbons_threads.gd` plus one real-data slice if a fixture exists):
- [ ] The union of all chunks' road arrays (positions before drape, `UV`, `CUSTOM0/1`, lifts) equals the whole-cut `RoadRibbons.mesh` as a multiset of triangles (same vertex attributes per triangle, order-independent); none appears twice, none is missing.
- [ ] Border seams: for every run crossing a chunk border the two chunks' vertices at the shared cross section are bit-identical in position and attributes; the strips' union has the same area as the whole-cut strips (no gap, no overlap).
- [ ] A junction whose arms lie in 4 chunks: the owner chunk holds all its fan triangles, the arm ends in the neighbours are trimmed at the same distance as the whole-cut build.
- [ ] Drape: each chunk vertex height equals the whole-cut `LatticeDrape` height + class lift, also for a point exactly on a chunk border and for near-lattice vertices shared by two chunks (each vertex's exact ground height sampled once per chunk, results equal).
- [ ] Determinism: a chunk's plan depends on the chunk alone – any build order and `threads` 1 / 4 give identical arrays.
- [ ] Edge cases: an empty chunk (no roads) builds nothing; a chunk fully over water builds nothing; a map without real roads (`RoadRibbons.active` false) keeps the hex ribbon path unchanged (no layer registered); a run of 1 and of 2 points; a run lying exactly on a chunk border line (owned by one chunk only); roads at a bridge deck are cut as in the whole-cut build (sites passed in).

Look and fade:
- [ ] `tools/side_by_side.sh` before / after images (left before, right after) at the start camera of Suwalki 47:45, Suwalki town, Vilnius 64:17 and a town street close-up (`at:60.5;34.5;30;0.25` on `contact_battle`, as TASK-266): no visible difference; `tools/tile_compare.sh` max tile difference <= 0.3 % each (noise floor of unchanged code ~0.25 %).
- [ ] Fade-in test: a chunk built after the first frame starts at fade 0, rises monotonically and reaches 1 within 1 s; chunks built behind the loading screen start at 1; no new pipeline compile counted by the frame suite.

Frame behaviour and cost:
- [ ] While background chunks build, no frame of the timed window exceeds `hitch_ms` 25 because of ribbon work: main-thread cost is only mesh upload, budgeted per frame (`budget_usec` 4 ms, first chunk always runs; a chunk's `ArrayMesh` build + `add_child` <= 4 ms p95 at Vilnius, from `ChunkManager.stats()`); plans run on the `WorkerThreadPool` at normal priority within cores - 2 threads.
- [ ] Layer budget at the named frame-suite views (`tools/perf_views.json`): `suwalki / village`, `suwalki / mid`, `suwalki / overview`, `suwalki_town / town`: each <= +0.3 ms avg and <= +5 % draws against the last recorded row (one `Roads` node per chunk replaces one node: if draws grow > +5 %, merge a 2 x 2 chunk group or raise the chunk size; do not accept).
- [ ] The layer is on whenever real roads exist (terrain viewer and battle; `ChunkManager.set_enabled`); unload: chunks beyond 1.2 x the build ring are freed and the road node / mesh count returns to the pre-move count after a 20-unit camera move there and back (test).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (RX 580), the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes (hitch-only failures follow the TASK-266 precedent: show the parent commit fails the same way, and say so).

## Boundary

- TASK-270 (fewer town ribbons, bridges only from data) cuts the input of the same code and is independent. Keep the road set and bridge rules as today; do not drop footways / service roads here.
- TASK-275h moves the bridge sites into the chunks; here `FeatureRibbons.add_to` still returns the whole-cut sites for `Bridges` (one merged node) and `RoadFurnitureField`.

## Playtest (for the human)

1. `tools/load_time.sh` (or the terrain viewer by hand) at Suwalki 47:45, Suwalki town and Vilnius 64:17; read the `Load timeline:` line: ribbons stage (minus `sites`) <= 3 s, "scene built" no higher than after 275a.
2. On the first frame the roads around the camera are complete; farther roads appear within ~10 s and fade in, no pop.
3. Look for seams: roads across chunk borders (8-unit grid), junction fans at borders, a road end at a bridge.
4. Pan fast over Vilnius and zoom out: roads stream in behind the camera move without frame hitches; zoom back: far chunks are freed.
5. Compare the town street close-up before / after: identical roads, markings, junctions.

## Player manual

None (load time and internal chunking only; the look is unchanged except a short fade-in of far roads).

## Out of scope

- Bridge sites and bridges per chunk, road furniture source (TASK-275h).
- A vertex-shader drape; a coarser far LOD of roads.
- Fewer town ribbons, bridges only from data (TASK-270); rule-based sidewalks (TASK-274b).
- Rivers (hex-line ribbon), rail, `WaterSurfaces`; the ribbon clearance index (`ribbon_clearance`, 275e).

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations; the before / after load-timeline table per hex, the frame-suite rows._
