# TASK-275o: Terrain load time (5b/n) – cheaper or tiled long loops of the map build

- **Status**: to playtest
- **Layers**: presentation (`FeatureRibbonPlanner.clearance_index`, `TreeLines`, `SatelliteColour.from_layer`, `RealScaleVegetation`, whatever is still long after TASK-275e)
- **Depends on**: TASK-275e
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; Implementation notes of TASK-275a, TASK-275e, TASK-276, TASK-277
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The long GDScript loops that remain in the map build after the overlap (TASK-275e) get cheaper algorithms or are tiled, so the longest stages shrink. The map stays bit-identical.

## Context

- Measured 2026-12-19 on 47:45 (before 275e): ribbon_clearance 4.8 s, tree_lines 4.2 s, forest 3.4 s, cover/colour 1.8 s, water_terrain 1.3 s, grass 1.3 s, parcels_apply 5.0 s, crops 0.7 s, far_shadow 1.4 s. Full table and the idle-core analysis: TASK-275e.
- Known candidates: the clearance index's ~1 M segment registrations made one by one in GDScript (275a notes); `TreeLines` loops; the colour crop (`SatelliteColour.from_layer` samples the layer's own pixel centres, so probably an image crop – prove equality first); and whatever is still long in the `Load timeline` after 275e.
- The list of stages is decided from the state after 275e, not from the table above.

## Decisions (human, 2026-12-19)

- Stages: all that are still >= ~0.7 s after 275e, biggest first.
- Approach: cheaper algorithms or tiling of the remaining long loops (overlap was 275e).
- Output bit-identical: same arrays and meshes as today, a hash test per stage (as in 275a); deterministic whatever the thread timing.
- Load gate: >= 70 % of the upper bound re-measured from the state after 275e, with a throwaway switch; stop and ask the human if the bound is below half of the expected share.
- [ASSUMPTION] Node / scene tree / RenderingServer work stays on the main thread; only pure data planning may use workers (no shared caches without a lock).
- [ASSUMPTION] Timings: median of 3 `tools/load_time.sh` runs, base re-measured the same day.

## Expected saving

Estimate (replaced by the measured bound): about −3 s (47:45) / −2 s (town) / −5 s (Vilnius), the rest of the −9 / −5 / −13 s target after 275e's −6 / −3 / −8 s. Can move behind the first frame: no, except possibly the far parts of the tree lines.

## Acceptance criteria (testable)

- [x] Before any change: re-measure the base after 275e; with a throwaway switch (not committed) that skips the candidate stages, record the bound at the three hexes (median of 3). If it is < half of the expected share (−1.5 / −1 / −2.5 s), stop and ask the human.
- [x] The clearance index registers segments in a way that cuts the stage to <= 50 % of its post-275e time on 47:45 (e.g. batched `PackedArray` writes or a coarser cell grid); `is_clear` answers identical for every sampled point (test: 10 000 random points on a fixture hex, equal to the old index).
- [ ] The colour crop: `SatelliteColour.from_layer` equals the per-pixel `layer.sample` result byte for byte (test on a fixture layer incl. edge pixels) before the image-crop path replaces it; if not equal, keep the old path and say so in the notes.
- [x] `TreeLines` output (positions, kinds, order) hash equal to before (test), stage <= 50 % of its post-275e time.
- [ ] Every other stage still >= 0.7 s after 275e: hash of its output equal to before, with the pool at 1 and at 4 threads (test).
- [x] No node, scene tree or `RenderingServer` access in any changed planner function (test calls them off the main thread).
- [x] Yields between stages (`build_pause`) still fire >= 250 ms apart; a tiled loop yields between tiles where it exceeds 250 ms.
- [x] Load gate: "scene built" drops by >= 70 % of the re-measured bound at 47:45, town and Vilnius (median of 3, RX 580 / i5-2500K); per-stage ms before / after in the notes.
- [x] `tools/readme_screenshot.sh` image unchanged (or a map hash equal to before).

## Playtest (for the human)

1. Open the terrain viewer at 47:45, the town and Vilnius 64:17; read the `Load timeline:` line.
2. The listed stages are shorter, the load log shows no long main-thread block without a note, and the terrain is unchanged.

## Player manual

None (load time only).

## Out of scope

- Road ribbons (TASK-275i), chunk plans (TASK-275f), vegetation masks (TASK-275g), overlapping stages as worker jobs (TASK-275e).
- `unit_views` waiting 4.4 s for frames while workers plan road chunks (TASK-275i).
- A frame suite run (nothing the battle scene draws changes).

## Implementation notes

### Result 2026-12-20: −4.1 s / −1.6 s / −9.2 s, output bit-identical

Measured with `tools/load_time.sh` settings on the Windows Godot (RX 580, i5-2500K), median of 3,
`SCREENSHOT_ROAD_RING` empty (as in TASK-275e: the ring wait after "scene built" does not change it).
Logs: `.screenshots/load_time/275o_{base,bound,final}`.

| "scene built" (s) | 47:45 | town | Vilnius 64:17 |
|---|---|---|---|
| base (HEAD 9b2e2fd, before any change) | 29.57 / **29.81** / 29.83 | 19.14 / **19.83** / 23.07 | 56.17 / **56.21** / 56.35 |
| bound: tree lines skipped (throwaway `return lines` at the top of `TreeLines.build`) | 25.69 / **25.74** / 25.95 | 18.09 / **18.26** / 18.54 | 48.33 / **48.93** / 49.49 |
| bound Δ (gate: ≥ half of −3 / −2 / −5 s → −1.5 / −1 / −2.5) | −4.07 | −1.57 | −7.28 |
| final | 25.55 / **25.70** / 25.73 | 18.13 / **18.22** / 18.33 | 46.40 / **47.05** / 47.71 |
| final Δ (share of the bound; gate ≥ 70 %) | **−4.11 (101 %)** | **−1.61 (103 %)** | **−9.16 (126 %)** |

- **Stages chosen** from the base Load timeline (main ≥ ~0.7 s): tree_lines 4.6 / 1.9 / 6.7 s was the
  biggest and the one GDScript loop that dominated; the clearance index (worker, 1.9 / 1.4 / 5.5 s)
  was named by the task. The bound switch skipped the tree lines only (the other ≥ 0.7 s stages are
  GPU / resource creation – forest_setup, shrubs, area_trees, grass, crops – or a threaded job waiting
  for the busy pool – buildings, water_field; see "Not done"). Vilnius beats its bound because the
  cheaper clearance index also frees pool time the masks and buildings were waiting for.

**Per stage** (median runs, ms; `[w]` worker time):

| stage | 47:45 before | 47:45 after | town before | town after | 64:17 before | 64:17 after |
|---|---|---|---|---|---|---|
| map_build | 21 747 | 17 623 | 15 172 | 13 708 | 31 036 | 23 132 |
| **tree_lines** (≤ 50 %) | 4 563 | **1 226 (27 %)** | 1 881 | **651 (35 %)** | 6 687 | **1 395 (21 %)** |
| **Ribbon clearance [w]** (≤ 50 %) | 1 863 | **540 (29 %)** | 1 432 | **392 (27 %)** | 5 500 | **1 954 (36 %)** |
| buildings (pool contention) | 2 291 | 1 400 | 2 182 | 1 416 | 6 424 | 4 163 |
| forest | 3 489 | 3 595 | 3 515 | 4 268 | 3 460 | 3 485 |
| · shrubs (waits for Lake shores [w]) | 1 471 | 1 501 | 1 451 | 2 352 | 1 451 | 1 502 |
| parcels_apply | 948 | 940 | 561 | 557 | 1 112 | 1 081 |
| chunk_prebuild | 5 417 | 5 432 | 2 461 | 2 316 | 21 620 | 20 415 |

Town's `forest/shrubs` grew 0.9 s: it now waits for the low-priority Lake shores job that the long
tree-line stage used to hide (the same shift shows in the bound run at 47:45); the net is still
−1.6 s.

**1. Tree lines** (`TreeLines`, `TreeFeatures`, new `RibbonNearCells`):
- Profile (headless, serial, 47:45): 9.4 s of which 8.1 s in `TreeFeatures._off_ribbons` – every
  `FeatureRibbonPlanner.edge_distance` scanned the whole clearance-index list of the point's tile
  (~0.5 ms a question: thousands of real-road segments per tile list).
- `RibbonNearCells` (pure RefCounted): the plan segments in runs of 8 consecutive segments, each run
  box grown by its largest half width + `reach` (3 m: the largest limit the stand test asks with), the
  boxes bucketed in a 0.25-unit grid. A question tests only the segments of the runs whose box holds
  the point, filtered by the index's own tile rule (midpoint tile within one step of the point's
  tile; a midpoint closer than 0.9 units is always so – tiles two steps apart are ≥ 1 unit apart – so
  the tile test runs only beyond), with the index's arithmetic (`is_clear`'s squared test,
  `_segment_distance - half < limit`: the minimum `_nearest` takes is below the limit exactly when one
  term is). A segment of the tile list that is not tested is farther than half + reach, so it could
  not answer yes: the booleans are the index's bit for bit. Limits above `reach` fall back to the
  index. First tried per-tile cells made lazily: only −60 % (building a tile's cells cost ~10 queries
  and a tile is asked ~17 times), dropped.
- `TreeLines.Cut`: the cells (one pool task, from plans captured on the main thread) beside the
  roadside lines of every road (one group task; 0.4 s that ran serially on the main thread before),
  then the source cut as before; `poll()` starts the second step and tells when done, `result()` lists
  the runs once. `TreeLines.build` = `Cut.new(...).result()` (`cells := false`: the reference path of
  the tests). `MapView.build` polls it through `_join` (frames every `build_pause_usec` while the pool
  cuts; joined in predelete). `RealScaleVegetation.build_lines` had no other caller and is removed.
- Headless, idle pool: 3.3 → 0.84 s (47:45), 0.98 → 0.47 s (town), 4.0 → 1.05 s (Vilnius).

**2. Clearance index** (`FeatureRibbonPlanner.index_part`): one `Hex.from_world` per segment instead
of seven dictionary get / take-out / append / put-back rounds. The part's segments are listed flat,
grouped by midpoint tile (contiguous id ranges); a tile's list = the ranges of its own and its six
neighbours' groups sorted, copied as slices. Tile order = the one-by-one order (a tile is created by
the first segment of the first group within one step of it, so walking the groups in first-segment
order reproduces it). `_register` removed (the tests keep their own one-by-one reference). Headless
serial parts: 2 453 → 528 ms (47:45), 1 287 → 273 ms (town), 5 476 → 1 221 ms (Vilnius); the merge
is unchanged (117 / 60 / 302 ms).

**3. Colour crop** (`SatelliteColour.from_layer`): not changed. Since TASK-275e it runs on a worker
and the main thread does not wait for it (`colour_wait` 0 / 0.3 / 0 s), so it was not a candidate;
no image-crop path was added, so the byte-equality precondition does not apply.

**Bit-identical / tests**:
- `tests/unit/test_ribbon_near_cells.gd` (4 tests, ≤ 2.1 s each): is_clear on 10 000 points of a
  hex-link fixture (half uniform, half within ±6 m of a ribbon edge) and 4 000 on real roads, plus
  edge < limit for road and river at crown / margin / margin − verge and one limit above the reach
  (whole-list fallback) on every 10th point, equal to the index; the same from the pool (4 threads,
  another cells object); a grid without ribbons; the tree lines (real roads + two OSM rows) cut with
  the cells serially, on the pool and polled (`Cut.poll`) equal the index cut byte for byte, listed once.
- `tests/unit/test_map_build_overlap.gd`: the existing reference (one-by-one registration, tile order
  included) now also covers the grouped parts; new `test_the_grouped_registration_of_real_roads_equals_the_serial_one`
  (street grid with lines leaving and re-entering tiles, weaving road, river links; parts of 5 / 40 / all
  segments, serial and pool).
- **The three hexes** (headless one-off script `.screenshots/prof_build.gd`, not committed; real map
  build, cover applied): TreeLines md5 (vertices, pieces, bounds, runs, kinds) in the build = cells on
  the pool = old index path: 47:45 `5f6d54ac…`, town `4d697c3c…`, Vilnius `7a7356d3…`; clearance index
  md5 (`var_to_bytes`, all parts merged) old = new: 47:45 `e71917f6…`, town `ca906fa3…`, Vilnius
  `482e8fc6…`. Both stages make the same bytes, so the map is unchanged; `tools/readme_screenshot.sh`
  was not re-rendered (two renders of the same tree already differ by wind / temporal noise, TASK-275e).
- Off the main thread: the cells, roadside lines and the cut run on pool threads in the tests (no node
  or RenderingServer access: RefCounted only); index parts on a `Thread` (existing test).
- Yields: the tree-line wait goes through `MapView._join` (frames ≥ 250 ms apart,
  `test_map_view_build_pause.gd` green); no other stage changed its blocking.

**Not done** (left for a later task): stages still ≥ 0.7 s – forest 3.5 s (forest_setup 0.7, shrubs
1.4–2.3 of which most waits for the low-priority Lake shores job, area_trees 0.6: GPU / resource
setup), buildings 1.4 / 1.4 / 4.2 s (`BuildingSet.make` – 1.4 s serial GDScript over 12 000 footprints at
47:45, min_rect / street direction / dictionaries – on the pool shared with the masks), water_field
2.7 s (a wait on its stamping workers), water_terrain 1.3 / 0.7 / 2.1 s, ribbon_plans 1.0 / 0.7 / 2.5
s, grass 1.3 s, backdrop 0.9 s, far_shadow bake_start 0.9 s. No frame suite (nothing drawn changes).


### Review follow-ups (not done, minor)

- `RibbonNearCells` calls `FeatureRibbonPlanner._KINDS` / `_segment_distance` (private by convention); a public wrapper would be cleaner.
- Run boxes are a `PackedVector4Array` (float32); `SLACK = 1e-4` covers coordinates up to ~3 300 units – today's maps are well inside, a larger map would need a wider slack or float64 boxes.
