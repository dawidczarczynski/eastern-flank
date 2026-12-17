# TASK-275b: Terrain load time (2a/n) – road ribbons per chunk around the camera, background chunks fade in

- **Status**: to playtest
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
6. **Overview hitch (human, 2026-12-17, after the first measurements)**: the frame suite's
   one-frame hitch on `suwalki / overview` came from the screenshot tool building the start view's
   remaining chunks at once right before timing it (their GPU upload landed in the first timed
   frame). Fix the harness (the suite waits a few frames before its first view), the human checks
   real-play hitches in the playtest (fast pan over Vilnius).
7. **First frame (human, 2026-12-17)**: a closer start camera (~12 units / ~1.7 km instead of
   `CameraRig.DEFAULT_DISTANCE` 24) for the battle and the terrain viewer; the loading filter is the
   start frustum AND a radius of ~3 km around the camera target, a data value (ChunkRings
   `start_reach_m`). Farther roads come in the background with the fade.
8. **Ring target (human, 2026-12-17)**: everything within that radius (~1 km since decision 9)
   complete <= 10 s after the first frame on all three hexes; beyond it the background builds
   without a time limit. A cheaper per-km plan / drape is TASK-275i (idea).
9. **Start radius ~1 km (human, 2026-12-17, after the 3 km measurement missed the 10 s target:
   26 / 13 / 71 s)**: ChunkRings `start_reach_m` `road_ribbons` = 1000 m, still intersected with
   the start frustum.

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
- [ ] Every road chunk whose rectangle the start camera's view frustum touches **and that lies within the start radius (ChunkRings `start_reach_m`, ~1 km, decision 7)** is built before the first frame (test: after loading the layer's built set is those chunks; the start camera is the closer `CameraRig.START_DISTANCE`).
- [ ] **Every road chunk within the start radius** is complete <= 10 s after the first frame on each hex (`Road ribbons: start radius done … ms` line; recorded per hex); the rest of the view ring (the layer's `ChunkRings` reach) streams in the background without a time limit (its time recorded too) (decision 8).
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

Updated (2026-12-17, decision 7): the "Zoom" row of the battle controls says a battle opens at about 1.9 km and that roads beyond about 1 km of the start view fade in during the first seconds.

## Out of scope

- Bridge sites and bridges per chunk, road furniture source (TASK-275h).
- A vertex-shader drape; a coarser far LOD of roads.
- Fewer town ribbons, bridges only from data (TASK-270); rule-based sidewalks (TASK-274b).
- Rivers (hex-line ribbon), rail, `WaterSurfaces`; the ribbon clearance index (`ribbon_clearance`, 275e).

## Implementation notes

### Result 2026-12-17: roads per chunk; scene built 75.5 -> 63.7 s / 46.7 -> 37.5 s / 161.9 -> 149.7 s; the start-radius target (<= 10 s) is NOT met

**What changed**

- `RoadRibbonChunks` (new, pure): a cheap whole-cut index (run boxes in 512 m buckets, drawing
  order by a native sort, junction inputs, bridge circles, road length per 256 m cell; 0.2-0.9 s,
  `road_index`) and `plan(origin, size, cell)` – the ribbon arrays of one grid cell on any thread.
  The union of all cells is the whole-cut `RoadRibbons.mesh` triangle for triangle (street grid
  test at two cell sizes; real data at Suwalki 47:45 with 8-unit cells: 0 differences in 4.7 M
  triangles). The whole-cut mesh is byte-identical to before (hash of every array at 47:45).
- **Whole-cut pre-pass made lazy** (spec warning): the junction table alone was 7.3 s threaded on
  Vilnius (courses 1.15 s, but they are already cached by `ribbon_clearance`), so
  `RoadJunctions.build_near` builds only the junctions within `NODE_MARGIN_M` (108 m) of a cell,
  counting arms `COUNT_REACH_M` (93 m) further: a junction farther along an arm than
  `MAX_CUT_M / ROOM_SHARE` leaves the cut at `MAX_CUT_M`, so every built junction is the whole-cut
  one (same cuts, tangents, patches, in node order). Patches carry their `node`.
- `RoadRibbons.append_run` takes an `Owner` (keep callable + clip): only the sections near the
  cell are computed (exact: a section needs only its neighbour points) and only the owned
  intervals appended. **Deviation from the ownership assumption**: an interval whose centreline
  midpoint is within 48 m (`OWN_RADIUS_M`) of a junction node belongs to the node's cell (nearest
  node, ties by x then z), else to the cell of its midpoint – the road shader is transparent and
  the junction patches must draw after the through road's verge in the same mesh, else a verge
  stripe shows across a mouth at a chunk border. Shared cross sections are computed from the whole
  run in both cells: bit-identical.
- `RoadRibbonField` (new, Node3D): ChunkLayer `road_ribbons`, 16-unit chunks (one draw per part:
  8-unit chunks were +15 % draws), sliced into n x n parts by road length (`PART_LENGTH_M` 50 km;
  smaller parts cost more: a dense Vilnius chunk 5.8 s as 1 part, 6.0 s as 4, 7.2 s as 16), each
  part's plan + exact `LatticeDrape` (`threads` off on the worker) + its ArrayMesh on the worker;
  the main thread only adds the `Roads_<x>_<z>_<k>` nodes (build_avg 0.05-1.9 ms). In play a node
  fades in (`transparency` 1 -> 0 over 0.6 s; no shader change, compiles +0); built at once
  (loading screen, finish_chunks) it shows at once. `FeatureRibbons.add_to(..., chunked)` no
  longer makes the whole-cut `Roads` node; `real_road_mesh` is shared.
- `ChunkManager`: `loading` setter (rescans; `loading_ended_usec`), `building_at_once()`,
  `queued_count(id, within)`, `start_radius(id)`; `ChunkLayer.loading_filter`; held-back chunks
  (beyond the start radius or rejected by the filter) are not queued while loading; a play batch
  takes at least one job per thread (a road chunk plans for seconds). `MapView.finish_chunks` ends
  with `RenderingServer.force_sync()` (the worker-made meshes upload while the caller waits).
- Decisions 6-8: `CameraRig.START_DISTANCE` = **13** units (~1.9 km; BattleController and the
  terrain viewer start there). **Deviation**: 13, not 12 – `TerrainNear.ENABLE_DISTANCE` is 12, at
  12 the near terrain and the LOD0 buildings would be built behind the loading screen. The road
  layer's loading filter = start frustum (the viewport camera's planes against the chunk over the
  sampled terrain height band) AND ChunkRings `start_reach_m` `road_ribbons` = 1000 m (data;
  decision 9, first 3000 m). 1000 m (6.9 units) fits the 16-unit grid: the chunk under the target
  and the neighbours whose nearest point is within 6.9 units: 1 to 2 x 2 chunks. The
  ring reach is 8500 m (`reach_m`; first 4400 m, see the playtest finding below), freed beyond
  1.2 x the build ring like every layer.
- Tools: `tools/perf_suite.gd` waits 3 untimed frames after setting a view's camera before timing
  it (not for `stress` / `first_fight`), so the uploads of the chunks built at once for the view
  are not in its hitch window (decision 6); `tools/perf_views.json`: new view `start` (no focus:
  the new start camera) and `overview` pinned to the former start camera (focus 25.55, 17.25, 0,
  24) – both got new view hashes (no earlier rows). `SCREENSHOT_ROAD_RING=1` (screenshot.gd) keeps
  the map view streaming after the load until the road ring is complete; `tools/load_time.sh`
  prints the `Road ribbons: start radius done … / view ring done … ms after streaming began`
  lines (in a screenshot run streaming begins with the first frame).
- TASK-275i (idea): a cheaper road plan / drape per km.

**Load time** (`tools/load_time.sh --runs=3`, Windows RX 580, medians; "after 275a" from
TASK-275a's table; start radius 1 km):

| ms | 47:45 after 275a | 47:45 now | town after 275a | town now | 64:17 after 275a | 64:17 now |
|---|---|---|---|---|---|---|
| **scene built** | 75 520 | **60 420** | 46 690 | **37 420** | 161 940 | **125 520** |
| runs (s) | | 79.96¹ / 60.42 / 60.02 | | 36.54 / 40.22 / 37.42 | | 150.99¹ / 123.63 / 125.52 |
| map_build | 51 959 | 32 269 | 29 935 | 19 742 | 106 309 | 53 002 |
| · ribbons | 28 460 | 3 888 | 13 983 | 1 875 | 70 123 | 8 202 |
| · · sites | 3 187 | 3 149 | 1 301 | 1 335 | 6 838 | 6 723 |
| · · **ribbons minus sites** (<= 3 000) | 25 273 | **739** | 12 682 | **540** | 63 285 | **1 479** |
| chunk_prebuild | 18 138 | 22 666 | 11 544 | 12 549 | 49 690 | 66 450 |
| · plan road_ribbons [w] | – | 16 424 | – | 3 228 | – | 77 601 |
| terrain_macro | 1 364 | 1 362 | 1 377 | 1 378 | 1 363 | 1 364 |
| **start radius complete after the first frame** (<= 10 000) | | **0** | | **0** | | **0** |
| view ring complete after the first frame (no limit) | | 56 710 | | 33 460 | | 117 230 |

¹ The terrain macro wait hit its 240-frame cap (16.6 s, TASK-275d). The start radius is complete
at 0 ms on every run: with 16-unit chunks the 1 km radius around the target is only the chunks
the start frustum already covers, so they are all built behind the loading screen (none waits for
the first frame). The rest of the view ring streams on the 2 play threads (cores - 2) at ~35 ms
of CPU per km of road (headless Linux; Windows ~1.3x) – slower than with 3 km, because less of it
was built behind the loading screen. History: with the 3 km radius (decision 7) scene built was
63.7 / 37.5 / 149.7 s, the radius complete 26.3 / 13.3 / 71.2 s and the ring 40.1 / 28.5 / 98.2 s
after the first frame (target missed, hence decision 9).

**Look**: `.screenshots/compare/TASK-275b_*.png` (left before = TASK-266 after-shots at the same
fixed cameras, frozen clouds; the start camera change does not affect them): `TASK-275b_town_street.png`
(`at:60.5;34.5;30;0.25` on `contact_battle`), `_town_overview` (`;1.2`), `_village_road` /
`_village_mid` (`at:41.5;3.0;30;0.25` / `;1.2` on `suwalki_battle`). `tools/tile_compare.sh` max
tile difference: town street 0.13 %, town overview 0.60 % (a HUD corner tile), village road 1.48 %,
village mid 0.96 % (crops and grass sway, as in TASK-266: 1.02 % / 0.20 %); all `ok`, no visible
road difference. No before shot of the terrain viewer start views: the start camera moved, so
those views differ by design. README shot refreshed (`docs/images/gameplay.png`, fixed framing,
unchanged look).

**Frame suite** (RX 580, 1920x1061, HIGH/fsr2_quality, warm; recorded with `--record`,
12e3228+dirty; start radius 1 km – the 3 km configuration's rows were recorded just before):

| group / view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles |
|---|---|---|---|---|---|---|---|---|---|
| suwalki / start | 9.91 | 10.25 | 9.28 | 1.55 | 532 | 1473 | 11.41 | 0 | 0 |
| suwalki / overview | 8.41 | 8.80 | 7.80 | 1.42 | 448 | 592 | 8.81 | 0 | 2 |
| suwalki / mid | 13.26 | 14.27 | 12.62 | 1.84 | 724 | 2445 | 14.27 | 0 | 25 |
| suwalki / shore | 12.32 | 12.62 | 11.73 | 1.79 | 713 | 2491 | 12.62 | 0 | 0 |
| suwalki / in_forest | 13.91 | 15.79 | 13.19 | 1.70 | 666 | 4319 | 15.79 | 0 | 0 |
| suwalki / crop_field | 12.67 | 13.31 | 12.07 | 1.68 | 548 | 1834 | 14.90 | 0 | 0 |
| suwalki / village | 11.79 | 12.27 | 10.99 | 1.45 | 513 | 1674 | 12.33 | 0 | 0 |
| suwalki / first_fight | 13.79 | 16.35 | 13.00 | 1.81 | 691 | 2463 | 17.88 | 0 | 8 |
| suwalki / stress | 15.98 | 16.33 | 15.22 | 2.18 | 896 | 3759 | 86.79 | 2 | 2 |
| suwalki_town / town | 9.82 | 10.41 | 9.12 | 1.77 | 619 | 2377 | 16.54 | 0 | 32 |

With 1 km, `--compare` against the 3 km rows recorded minutes before exited 3 twice on hitch
only: avg +-0.4 ms, draws +-0 everywhere, but mid 17.4, first_fight 27.6 / 30.5, town 16.0 /
16.1 ms against 13.6 / 18.4 / 10.5 ms. Those are focus views, built by `finish_chunks` whatever
the start radius (it only acts on the loading screen's prebuild), and the 3 km configuration
itself measured first_fight 30.7 and town 11.2 ms in its other run: run-to-run noise against a
low baseline. The 1 km run above was recorded so later tasks compare against the shipped value.
**Human, 2026-12-17: accepted as noise** (the frame-suite criterion is met by this decision, not
by an exit 0); fast panning over Vilnius is checked in the playtest.

Against the last recorded rows (53e09fe+dirty): avg -0.1 .. -0.95 ms, draws +2 .. +17 (+0 .. +3 %).
The hitch numbers of the focus views fell from 40-58 ms to 11-15 ms because of the three untimed
lead frames: those hitches were the first frames after the camera jump (the parent commit
measured the same way before the harness change: in_forest 46.3, village 53.3, town 50.3 ms).
Before the fix the start view's hitch was 25-35 ms with streaming (one frame: the upload of the
chunks the screenshot tool builds at once right before timing; building everything behind the
loading screen gave 8.9 ms), the ring print's `ChunkManager.stats()` call alone was a frame of
work (removed). Real-play hitches while roads stream are for the playtest (fast pan over
Vilnius).

**Tests**: `test_road_ribbon_chunks.gd` (identity at two cell sizes, border seam bit-identical
and area, a 4-arm junction in 4 cells, determinism any order / threaded, empty cell, 1- and
2-point runs, a run on a cell border line, bridge-deck cuts), `test_road_ribbon_field.gd` (fade-in
monotonic within 1 s, loaded chunks at once, loading filter, start radius, unload and back, the
frustum box test, no layer without real roads, start radius / camera data),
`test_road_ribbon_drape.gd` (every chunk vertex = the whole-cut LatticeDrape height + lift,
triangle count). The whole-cut identity test takes > 8 s and runs with `--full`.

**Playtest finding (human, 2026-12-17)**: zooming out and back in, roads "disappear and come
back, but not smoothly". Cause: (1) with reach 4400 m (build ring 45.7 units) the farthest zoom
(`CameraMath.MAX_DISTANCE` 45 units, tilt up to `PITCH_OFFSET_LIMIT` toward the horizon) shows
ground up to ~82 units from the target, so road chunks at the edge of the view were never built
or were freed while visible – a regression against the whole-cut ribbon, which was always there;
(2) a freed chunk vanished at once (`queue_free`). Fix: the layer's reach is 8500 m (build ring
88 units, free ring 106 units) and MapView passes it as the layer's own `reach_m`, so LOW does
not shrink it (it is what the camera can show, not a look value); on the reference cuts
(77 x 52 units) the whole cut is built in the background and never freed while panning in it,
as before TASK-275b (memory as before). A freed chunk now fades out over the same 0.6 s and is
freed after it; built again meanwhile, its nodes fade back in from where they were (no second
copy). New chunks fade in unless built at once (loading screen, `finish_chunks`). Tests:
`test_a_freed_chunk_fades_out_before_it_goes_and_fades_back_in_if_built_again`,
`test_no_chunk_in_view_at_the_farthest_zoom_lies_beyond_the_build_ring` (max zoom, flattest
tilt, three yaws, a 21:9 window: every chunk the frustum touches lies inside the build ring; at
7500 m it failed at 80-82 units). Frame suite after the fix: `--compare` exit 0 (avg within
+-0.2 ms, draws +0 .. +3), recorded. Load time after the fix (`tools/load_time.sh --runs=1`): 47:45 scene built 58.3 s, Vilnius
144.1 s (16.4 s of it the terrain macro cap, TASK-275d; ~127.7 s without), chunk_prebuild 67.9 s
(66.5 s before the fix): the start radius and the loading screen are unchanged; the background
fills the whole cut (view ring done 57.1 s / 116.4 s after the first frame).

**Known limitations**: the start-radius target (above); behind the loading screen the start
frustum of a 16-unit chunk grid still covers a large part of a 77 x 52-unit cut; the frame
suite's screenshot runs do not process the scene, so streaming hitches in play are not measured
by it.
