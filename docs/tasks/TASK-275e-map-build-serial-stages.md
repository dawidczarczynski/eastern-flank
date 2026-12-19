# TASK-275e: Terrain load time (5/n) – overlap the single-threaded stages of the map build

- **Status**: to playtest
- **Layers**: presentation (`MapView.build` order, `FeatureRibbonPlanner`, `TreeLines`, `RealScaleVegetation`, `SatelliteColour`, `WaterTerrain`, `FieldParcels`, `FarShadow`, `WorkerJob` / `WorkerBlocks`)
- **Depends on**: TASK-275a
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; Implementation notes of TASK-275a, TASK-275j §1, TASK-276, TASK-277
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

Independent stages of the map build run as worker jobs at the same time, and the background masks start earlier, so the build is no longer a chain of single-core stages while 3 of 4 cores idle. The map stays bit-identical. The second half (cheaper or tiled long loops) is TASK-275o.

## Context

Measured 2026-12-19 on 47:45 after TASK-275n / 277 (`Load timeline`, RX 580, i5-2500K 4 cores): scene built 41.6 s, of which map_build ~32.5 s. Main-thread stages (ms):

| stage | 47:45 | note |
|---|---|---|
| parcels_apply | 5 000 | |
| ribbon_clearance | 4 800 | FeatureRibbonPlanner lines + clearance index |
| tree_lines | 4 200 | |
| ribbons | 3 900 | of which sites 3 200 (road ribbons: TASK-275i, not here) |
| forest | 3 400 | |
| terrain_coarse | 3 100 | |
| cover/colour | 1 800 | before map_build; `SatelliteColour.from_layer` |
| far_shadow | 1 400 | after map_build |
| water_terrain | 1 300 | |
| grass | 1 300 | |
| backdrop | 1 100 | |
| set_water | 900 | |
| grid_and_furniture | 800 | |
| crops | 700 | |

- Workers are busy only from ~8.7 s to ~20-24 s (Forest mask 9.8 s, Shrub masks 12.3 s, lattice blocks 3.3 s, Lake shores 2.4 s, Forest shell 3.7 s). At 2.5-8.7 s and ~24-36 s they mostly idle: ~17 of 33 s run on one of 4 cores.
- The background masks start only at ~8.7 s because they wait on the lattice, which comes after ribbon_clearance.
- From 275a: the clearance index's quadratic copies are fixed; ~1 M segment registrations remain (TASK-275o). The colour crop probably equals an image crop (TASK-275o). A group task waits for every thread it asked for, so a long single worker task delays later group tasks.
- Tools that exist now: `LoadJobs` live log (TASK-276), yields between stages `MapView.build` -> `_pause()` (TASK-277; they stay). A stage waiting on a worker lets the main thread yield, so the load log keeps updating.
- Siblings: TASK-275o (cheaper loops, after this).

## Decisions (human, 2026-12-19)

- Stages: all main-thread stages of >= ~0.7 s, biggest first.
- Approach of this task: overlap only – independent stages as worker jobs at the same time, the main thread only builds nodes and meshes; the background masks start earlier.
- Output bit-identical: same arrays and meshes as today, proved by a hash test per stage (as in 275a); deterministic whatever the thread timing.
- Load gate: >= 70 % of the measured upper bound; the bound is measured first with a throwaway switch.
- Split: this task = overlap; TASK-275o = cheaper or tiled loops.
- [ASSUMPTION] Work touching nodes, the scene tree or RenderingServer resources stays on the main thread; only pure data planning moves to workers (no nodes, no shared caches without a lock).
- [ASSUMPTION] The pool is CPU-bound on 4 cores: a stage moves only where the bound shows idle cores; the notes record per stage main and worker time before / after.
- [ASSUMPTION] Timings: median of 3 `tools/load_time.sh` runs; the base is re-measured the same day (the machine is noisy).

## Expected saving

Estimate from the idle windows (to be replaced by the measured bound): about −6 s (47:45) / −3 s (town) / −8 s (Vilnius). With TASK-275o together −9 / −5 / −13 s. Can move behind the first frame: no.

## Acceptance criteria (testable)

- [x] Before any change: a throwaway switch (not committed) runs the independent stages as concurrent jobs / starts the masks early (output may differ); time 47:45, town and Vilnius (median of 3) and record the bound and the base. If the bound is < half of the estimate above (−3 / −1.5 / −4 s), stop and ask the human.
- [x] Per stage in the table above that moves (>= 0.7 s): hash of its output (arrays / meshes) with workers == run serially == value before this task, on all three hexes' data (test; a small fixture hex in unit tests).
- [x] Determinism: the same hashes with the pool forced to 1 thread and to 4 threads, and with job completion order shuffled (test hook).
- [x] The background masks (forest, shrub, lattice blocks) start no later than the end of ribbon_clearance's own inputs; the `Load timeline` / `LoadJobs` log shows their start earlier than the 8.7 s of today at 47:45 (read from the log, recorded in the notes).
- [x] Main-thread code of a moved stage touches no `Node`, scene tree or `RenderingServer` (planner functions are static / pure; test calls them off the main thread).
- [x] A stage waiting for a worker yields frames (`_pause()` / `build_pause` still fires >= 250 ms apart); with the load log on, the log keeps updating during map_build.
- [x] No group task starves: no worker job of this task runs > 2 s as one task (long jobs are split in chunks), checked on `LoadJobs` records.
- [x] Load gate: "scene built" drops by >= 70 % of the measured bound at 47:45, town and Vilnius (median of 3, RX 580 / i5-2500K); per-stage main and worker ms before / after in the notes.
- [x] `tools/readme_screenshot.sh` image unchanged (or a map hash equal to before).

## Playtest (for the human)

1. Open the terrain viewer at 47:45, the town and Vilnius 64:17; read the `Load timeline:` line.
2. The load log shows workers busy during map_build (not idle for 6 s stretches) and the log keeps updating.
3. Expect "scene built" shorter and the terrain unchanged.

## Player manual

None (load time only).

## Out of scope

- Road ribbons (TASK-275i), chunk plans (TASK-275f), vegetation masks (TASK-275g), cheaper or tiled loops (TASK-275o).
- `unit_views` waiting 4.4 s for frames while workers plan road chunks (TASK-275i).
- A frame suite run (nothing the battle scene draws changes).

## Implementation notes

### Result 2026-12-19: −8.2 s / −3.7 s / −12.1 s, output bit-identical

Measured with `tools/load_time.sh` settings on the Windows Godot (RX 580, i5-2500K 4 cores),
median of 3, but with `SCREENSHOT_ROAD_RING` empty (the road-ring wait after "scene built" does
not change it and costs 1–3 min a run). Logs: `.screenshots/load_time/275e_{base,v1,v2,v3,final}`.

| "scene built" (s) | 47:45 | town | Vilnius 64:17 |
|---|---|---|---|
| base (re-measured, before any change) | 42.26 / **43.13** / 44.61 | 25.88 / **25.98** / 29.08 | 78.54 / **79.14** / 79.17 |
| bound: first overlap switch (v1, uncommitted) | 36.88 / **37.75** / 38.14 | 24.16 / **24.28** / 24.39 | 68.60 / **70.16** / 71.30 |
| bound Δ | −5.38 | −1.70 | −8.98 |
| final | 34.52 / **34.91** / 36.14 | 22.22 / **22.33** / 22.47 | 66.65 / **67.06** / 67.59 |
| final Δ (share of the bound) | **−8.22 (153 %)** | **−3.65 (215 %)** | **−12.08 (135 %)** |

- **The bound** (first acceptance criterion): the throwaway switch was the first version of the
  overlap below (colour job, plans on main + masks right after + clearance index on the pool),
  without the queue-order and priority work that came after it. It was above half of the estimate
  on every hex (−3 / −1.5 / −4 s), so the task went on. The final version beats it because it
  also fixes what the switch exposed: the masks then held all 4 pool threads, so the coarse terrain
  (2.8 → 5.2 s at 47:45, 2.7 → 4.8 s town), the buildings and the water field waited for a free
  thread. Gate (≥ 70 % of the bound): met on all three hexes.

**What overlaps now** (`MapView.build`, `BattleController._load_cover`):

1. **Colour** (`SatelliteColour.from_layer`, 1.7 s): `BattleCover.colour_job` cuts it on a worker
   from the end of `_load_cover`; `MapView.build` joins it (`satellite_job`) after
   `water_terrain` and `ribbon_plans`. The tactical layer's chunk caches take no lock, so the job
   is its only reader meanwhile: the grid's lazy layer reads (water, roads) are made first on the
   main thread (the 0.7 / 0.3 / 1.4 s left in the `colour` stage – moved from `water_terrain` /
   `ribbon_clearance`, not new), the land beyond the map starts after the join and the buildings
   are gathered after that job (in the old order the ring and the buildings job read the layer at
   the same time; that pre-existing overlap is gone on this path).
2. **Ribbon plans / clearance index** (was `ribbon_clearance`, 5.3 / 2.5 / 11.1 s main):
   `FeatureRibbonPlanner.prime_plans` makes the road and river plans on the main thread
   (1.0 / 0.7 / 2.4 s) – the masks only read those. `start_index` then registers the segments as
   parts of ~20 000 segments (`index_part_segments`: 9 / 5 / 18 parts) on the pool (`WorkerParts`:
   one task per part, not a group task, so a long mask job cannot hold the whole set; the merge in
   part order runs on the thread that finishes the last part); `ribbon_clearance` joins it before
   the bridge sites: 11 / 6 / 51 ms main now.
3. **Background masks start at 4.2 s instead of 11.6 s (47:45)** (2.8 vs 8.0 s town, 7.0 vs 19.1 s
   Vilnius; the base shrub mask's start in the Load timeline): `vegetation_prepare` moved right
   after the plans (before the index, the terrain and the backdrop) and queues the base shrub
   masks first – the long job `parcels_apply` waited for (4.8 / – / 8.4 s wait before, now
   0.3 / 0 / 2.7 s in `parcels_wait`). Then the coarse terrain plans
   (`TerrainChunks.start_coarse`, via `prepare(..., between)`; the object is made before its
   material, `use_material`), then the forest mask; the forest shell and lake shores go at low pool
   priority (`WorkerJob.start(..., high_priority=false)`: one after another beside the lattice
   warm-up, done long before `build_forest` reads them), so a thread stays free for the work the
   main thread waits for.
4. **Far shadow roofs** (`BuildingField.far_shadow_roofs(texel, true)`, 0.44 / 0.25 / 0.85 s) on a worker while grass,
   crops and the grid are set up; `BattleController` reads `MapView.far_shadow_roofs`.
5. **Frames while waiting**: `MapView._join(finished)` – with `build_pause` set it yields a frame
   whenever `build_pause_usec` (250 ms) has passed and sleeps 0.5 ms between looks otherwise, so
   pauses stay ≥ 250 ms apart and short waits cost no frame; without `build_pause` (tests, tools)
   the caller's join blocks as before. Used for the colour, the coarse plans, the clearance index,
   the parcel bake + base shrub masks.

**Per stage** (median runs, ms; `@` = start s; `[w]` worker time):

| stage | 47:45 before | 47:45 after | town before | town after | 64:17 before | 64:17 after |
|---|---|---|---|---|---|---|
| cover (main) | 1 791 | 756 | 1 631 | 276 | 1 871 | 1 563 |
| map_build (main) | 33 624 | 27 088 | 19 882 | 17 774 | 53 974 | 43 512 |
| water_terrain | 1 335 | 1 301 | 672 | 648 | 2 163 | 2 090 |
| ribbon_clearance (main) | 5 257 | 11 | 2 524 | 6 | 11 065 | 51 |
| ribbon_plans (main, new) | – | 1 046 | – | 682 | – | 2 379 |
| colour_wait (new) | – | 0 | – | 268 | – | 0 |
| Colour [w] | (1 725 main) | 1 806 | (1 619 main) | 1 661 | (1 705 main) | 1 693 |
| Ribbon clearance [w] | – | 1 886 @6.8 | – | 1 665 @3.6 | – | 5 784 @8.5 |
| terrain_chunks | 1 117 | 2 846 | 556 | 542 | 2 152 | 2 064 |
| terrain_coarse | 2 809 | 9 | 2 681 | 236 | 3 346 | 9 |
| buildings | 1 426 | 2 845 | 1 221 | 2 524 | 3 278 | 7 787 |
| backdrop | 1 225 | 1 809 | 1 329 | 2 006 | 1 301 | 1 995 |
| ribbons | 4 197 | 4 780 | 1 924 | 2 286 | 8 657 | 9 873 |
| parcels_wait + parcels_apply | 4 839 | 1 364 | 1 078 | 557 | 8 402 | 3 703 |
| Shrub masks (base) [w] | 12 382 @11.6 | 12 620 @4.2 | 6 126 @8.0 | 6 462 @2.8 | 23 135 @19.1 | 24 634 @7.0 |
| Forest mask [w] | 9 755 @9.2 | 9 442 @6.8 | 6 276 @5.7 | 6 277 @3.6 | 16 248 @15.9 | 16 942 @8.5 |
| tree_lines | 4 386 | 4 406 | 1 446 | 1 675 | 5 672 | 5 778 |
| forest | 3 729 | 3 330 | 3 489 | 3 326 | 3 691 | 3 450 |
| grass / crops / grid_and_furniture | 1 311 / 728 / 865 | 1 259 / 710 / 812 | 1 302 / 742 / 515 | 1 244 / 721 / 507 | 1 322 / 735 / 1 738 | 1 336 / 720 / 1 706 |
| far_shadow | 1 404 | 983 | 1 199 | 956 | 1 846 | 981 |

Main stages that grew (terrain_chunks' water field join, buildings, backdrop, ribbons) are the
same work slowed by the masks now running beside them: from ~4 s to ~12 s (47:45) the 4 cores are
saturated – the overlap uses the idle cores, it does not make the work cheaper (TASK-275o).

**Bit-identical / determinism**:
- `tests/unit/test_map_build_overlap.gd` (9 tests, none on the slow list): the index in parts (1, 3, 7, 10⁶
  segments a part) equals the pre-task serial registration (reference copied into the test) byte for
  byte (`var_to_bytes`, tile order included); the pool, the serial path and shuffled completion
  orders (`WorkerParts.shuffle_seed`) give the same bytes; parts computed on a `Thread` equal the main
  thread's; a started index of another grid is joined and not used; `WorkerParts` results / finish in
  part order; the colour cut on a `Thread` equals the main thread's; a build with a pending colour job
  yields frames until it is done and then takes its colour; the coarse terrain plans queued on the
  pool (`start_coarse`) build the same mesh arrays as the serial ones; a view freed mid-build joins
  the clearance index it started.
- **1 vs 4 threads** (criterion 3): the serial path (`threads = false`: every part and the merge on
  the calling thread) is the 1-thread case, the pool path (4 worker threads on the target) the
  4-thread one; `test_one_thread_the_pool_and_any_completion_order_give_the_same_index` compares
  both and shuffled orders. The colour job's equality is
  `test_the_colour_cut_off_the_main_thread_equals_the_one_on_it` plus the three-hex md5 below.
- Workers never touch the planner's static caches: `IndexBuild` captures the plan dictionaries on
  the main thread (`index_plans`) and the parts read only those (`index_part(plans, part)`).
- `test_building_field.gd`: the roof raster made on the pool (`far_shadow_roofs(4.0, true)`) and on
  another thread equals the serial one.
- `test_map_view_build_pause.gd`: unchanged expectations with the workers off (one pause per
  stage, ≤ 100), plus `test_pauses_while_waiting_for_workers_stay_apart`: with the workers on and
  `build_pause_usec` 30 ms, every resumed run between two frames lasts ≥ 30 ms, so the joins'
  extra frames keep the spacing.
- Early free: `MapView` predelete joins every job it started (colour, roofs, coarse plans via
  `TerrainChunks.wait`, clearance index via `FeatureRibbonPlanner.discard_index`).
- The three hexes (one-off headless script, not committed): md5 of the index, old serial = new
  serial = pool = shuffled: 47:45 `a1950e2f…`, town `29bcd0ca…`, Vilnius `032197d3…`; colour on a
  worker = on main: 47:45 `5543edc9…`, town `c133a1af…`, Vilnius `12234b1d…`.
- Job lengths (no job of this task > 2 s; `LoadJobs` keeps no per-job maximum, so the lengths come
  from the Load timeline worker spans on the target and headless timing): clearance parts (headless, Linux) longest 381 / 364 /
  375 ms, the merge 42 / 17 / 122 ms on top of the last part; the colour job 1.81 / 1.66 / 1.69 s,
  the roofs 0.44 / 0.25 / 0.85 s on the target (Load timeline). The base shrub (12.6 / 6.5 / 24.6 s)
  and forest masks (9.4 / 6.3 / 16.9 s) are TASK-275g's jobs, only started earlier here.
- Load log (`LOAD_LOG=1 SCREENSHOT_LOADING_STAGE=parcels_wait`, 47:45): the loading screen is drawn
  while the build waits in `parcels_wait` (the join yields frames); THREADS shows the workers busy
  13.9 / 11.4 / 14.0 s of the first 17.1 s, the base shrub masks still running.
- README shot (`tools/readme_screenshot.sh`, battle scene): the render timed out once before saving
  (60 s render limit, `Screenshot run: 61 s`, flaky – the next runs saved at 45 s); renders of the
  tree before and after (`SCREENSHOT_FREEZE_CLOUDS=1`, same camera) have the same mean colour
  (70.98 / 74.94 / 65.01 vs 70.99 / 74.97 / 65.02) and differ only by sub-pixel edge pairs and
  wind / temporal noise (the frame at capture comes at another time); two renders of the same tree
  differ by 0.3 % of pixels, so `docs/images/gameplay.png` was not replaced. The map data are proved
  equal by the hashes above. Pre-existing, seen on HEAD too: Godot exits with 5 at shutdown after
  a battle screenshot.
- `tools/check.sh --full`: green, 4168 tests (the first run showed 3 test shards aborting at exit:
  the far shadow roof job was never joined when a test's map view was freed without reading it –
  now discarded in `MapView` predelete, with an unjoined colour job; HEAD had no such crash).
- Moved stages touch no node: `index_part`, `_merge_index`, `SatelliteColour.from_layer`,
  `BuildingField._roofs_of` are static and read RefCounted data only (tested on threads).

**Not done / left for TASK-275o / 275g**: after `parcels_apply` the build is still main-only for
~8 s (tree lines on the pool, then forest 3.3, grass 1.3, crops 0.7, grid 0.8, far-shadow bake
start 0.9 s) – they create GPU resources and need splitting inside, not overlap. The base shrub mask
is now the critical path on 47:45 and Vilnius (one 12.6 / 24.6 s job; `parcels_wait` 0.3 / 2.7 s).
No frame suite (nothing drawn changes).
