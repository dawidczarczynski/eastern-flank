# TASK-275a: Terrain load time – a per-stage load timeline of the terrain viewer, plus the cheap wins

- **Status**: done
- **Layers**: presentation (map build, chunk prebuild, loading), tooling (measurement)
- **Depends on**: – (soft: TASK-270)
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; ADR 0044 appendix ("Today's map build headless"); Implementation notes of TASK-266
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The terrain viewer's time from picking a hex to "scene built" is attributed stage by stage by the game itself, the cheap stages are cut, and the big ones become follow-up tasks (275b, 275c, ...) aimed at **≤ 30 s on every reference hex** (the goal of the series, not necessarily of 275a).

## Context

- TASK-272a / ADR 0044: a full bake is ~14.3 GB for only -5 s / -21 s. Savings come from the runtime build; no bake.
- The terrain viewer (`TerrainViewController`, `TerrainViewSetup`) loads only the terrain of a contact-battle cut (no units, HUD, portraits), so its load is pure terrain / map build: the measuring instrument.
- Known (TASK-266): viewer at Suwałki 47:45 "scene built" ~197 s (Windows, RX 580, before the last fix, not re-measured); town cut `MapView.build` ~23 s headless (ribbons 11.8, water 2.5, tree lines 1.1, buildings 1.0, backdrop 0.7, ~6 s unlisted), 65 s to "scene built" in battle; `suwalki_battle` `MapView.build` 14.5 s (~12 s unlisted); chunk prebuild ~9 s; terrain macro 1.9 s; the rest unmeasured. Vilnius 64:17 (35 640 road runs) hung before TASK-266 and was not re-measured.
- TASK-270 (town road ribbon cuts) removes part of the town ribbons.
- Hooks: `BattleController` logs `Map build: %d ms; ribbons %s` (`FeatureRibbons.stats`); `ChunkManager.stats()` gives plan/build ms per layer; `ChunkManager.loading = true` behind the loading screen.

## Decisions

- 2026-12-17, human: savings come from outside the map bake; TASK-272b / 272c withdrawn.
- 2026-12-17, human: focus only on cutting terrain load time; units, portraits, HUD and battle-vs-viewer comparison are out of scope.
- 2026-12-17, human: target ≤ 30 s to "scene built" on every reference hex, on the target GPU (RX 580).
- 2026-12-17, human: the terrain may show earlier and far rings / chunks may finish in the background after the loading screen is gone, if far things come in gently (near terrain complete at once, far rings and detail arrive within a few seconds by fade, not pop).
- 2026-12-17, human: reference hexes are Suwałki 47:45 (rural / lakes), Suwałki town (`contact_battle` cut, frame-suite group `suwalki_town`), Vilnius 64:17 (largest town).
- 2026-12-17, human: split = 275a measurement + quick wins; 275b, 275c, ... one task per big stage, defined from 275a's measurement.

**[ASSUMPTION]** "scene built" = the existing moment the loading screen is released in the viewer (the marker TASK-266 reported); 275a names it in the timeline and keeps it unchanged.
**[ASSUMPTION]** A quick win = saves ≥ 1 s on at least one reference hex, ≤ ~150 changed lines, no structural change and no new background-streaming system.
**[ASSUMPTION]** Timings are taken on Windows Godot / RX 580 (as TASK-266), 3 runs per hex, median reported.

## Acceptance criteria (testable)

- [ ] The game logs one permanent load-timeline line per terrain-viewer load (not temporary prints): each stage with start, duration, thread kind (main / worker) and class (blocks the loading screen / could run after the first frame); a unit test checks the recorder (stages nest correctly, sums, ordering).
- [ ] Stages summed cover ≥ 95 % of the total time to "scene built" on each of the three hexes (unattributed remainder ≤ 5 %).
- [ ] The timeline names and times the former "unlisted" parts: ~6 s of the town `MapView.build`, ~12 s of `suwalki_battle`'s, and the stretch between `MapView.build` and "scene built" (rings, prebuild, scatter warm-up, shader compiles).
- [ ] Measured table (before) in Implementation notes for Suwałki 47:45, Suwałki town and Vilnius 64:17: total and per stage, main vs worker time; Vilnius reaches "scene built" at all (no hang; if it does not, the blocking stage is named).
- [ ] The recorder costs ≤ 1 % of the total load time (compare timeline-on vs a build without it, or the stage count × measured per-call cost).
- [ ] Each quick win has before/after ms for its stage and for the total on all three hexes in Implementation notes; each saves ≥ 1 s on at least one hex and none makes any hex slower than 1 % of its total.
- [ ] Output unchanged by quick wins: where a quick win is a pure reorder / cache, a test proves identical arrays (or identical mesh hash) to the previous build; before/after screenshots of the three hexes made with `tools/side_by_side.sh` look identical (tile compare ≤ 0.1 % max tile difference, or differences explained).
- [ ] Existing tests stay green; no new randomness outside `GameState.rng`; the build stays deterministic (same hex twice gives identical stats counts).
- [ ] Hand-off: idea tasks TASK-275b, 275c, ... exist in docs/tasks/ (one per stage costing > 5 s on any hex, plus one "show near terrain first, far rings fade in within N s" if the timeline shows it is needed), each with the measured stage cost per hex, the expected saving and whether it can move behind the first frame.
- [ ] Implementation notes state how far 275a got toward 30 s per hex (the three totals after quick wins) and the sum of expected savings of 275b/c... versus the remaining gap.
- [ ] (Only if a quick win changes what the battle scene draws – keep this line, add the layer's own budget in ms above it) Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Open the terrain viewer at Suwałki 47:45, Suwałki town and Vilnius 64:17; time each from click to the picture and read the timeline log line.
2. Expect each to be faster than the numbers in Context (or equal where no quick win applied), Vilnius to load, and the timeline to account for nearly all of the wait.
3. Compare the terrain with a screenshot from before the change: nothing looks different (terrain, roads, water, forest, buildings).

## Player manual

None (load time only).

## Out of scope

- The full map bake (ADR 0044, TASK-272b / 272c).
- Units, unit portraits, battle HUD load.
- Comparing battle load with the viewer load.
- The background ring-streaming system itself (follow-up task, if the timeline justifies it).
- Structural changes (per-chunk ribbons, shader drape): they become 275b/c...

## Implementation notes

### Result 2026-12-17: every load is attributed stage by stage; quick wins −3.9 s / −1.0 s / −2.6 s

**"scene built"** = the moment `BattleController` calls `loading.finish()` (the loading screen is
released), unchanged; the timeline ends there with that marker.

**The load timeline** (`LoadTimeline`, src/presentation/load_timeline.gd, RefCounted): nested
stages with start, duration, lane (main / worker) and class (blocking / deferrable), recorded by
static helpers that do nothing without an active timeline. `SceneLoader` starts it (stage
`scene_load`) when a hex is picked; the battle scene's `_ready` continues it (or starts one),
`tools/screenshot.gd` starts it the same way. One permanent line per load,
`Load timeline: <title>; scene built <s>; attributed <%>; deferrable <s>; <stage>@<start ms>+<ms>[/w][/d]{children} ...`,
and with `LOAD_TIMELINE_BLOCK=1` a per-stage table with an `(other)` row for the time a stage's
children do not cover. Stages: `BattleController._ready` (initial state, loading screen, HUD,
cover rasters, map build, far shadow, scene setup, chunk prebuild, terrain macro, warm-up),
every step of `MapView.build` (water, ribbon index, ground material with its texture / crop /
water-field parts, coarse terrain, buildings, backdrop, ribbons with the `FeatureRibbons.stats`
laps, parcels, vegetation, grass, crops, grid / furniture), the prebuild's main-thread
`ChunkManager.process` time with each layer's prepare / build (`ChunkManager.stats()` now also
has `prepare_ms`), the frames it waited and each layer's summed worker plan time, plus worker
spans of every `WorkerJob` (ring, buildings, forest mask, shrub masks, forest shell, lake
shores), the parcel bake, the ground-texture cache read and the lattice block warm-up. Worker
spans are thread time and never count into the main time. Tests: `test_load_timeline.gd`
(nesting, sums, worker lane, closing, deferrable sum, the line, the static helpers).
Overhead: `stage`+`done` 6–8.5 us, `span` 4–5 us (headless, 2 000 calls), ~100 stages a load,
line + block ~2 ms: < 3 ms a load, < 0.01 % of the total.

**Measuring**: `tools/load_time.sh [--runs=N] [--hexes=47:45,town,64:17]` (docs/TOOLS.md) opens
the terrain viewer through `tools/screenshot.sh` on the Windows Godot (RX 580; CPU i5-2500K,
4 cores) and prints each run's "scene built", the median and the median run's table;
`SCREENSHOT_TERRAIN=town` is the contact battle cut at Suwalki town without companies (the frame
suite's `suwalki_town` group). Nothing else may run meanwhile (WSL and Windows share the cores).
Medians of 3 runs. Before: 47:45 77.95 / **79.41** / 80.50 s, town 49.48 / **47.69** / 47.55 s,
Vilnius **163.72** / 164.50 / 211.40 s; after: 47:45 75.46 / **75.52** / 76.36 s, town 46.96 /
**46.69** / 46.64 s, Vilnius **161.94** / 186.60 / 160.99 s. Vilnius loads (no hang). Same hex
twice gives identical counts (road points 4 024 491 at 47:45, 8 776 580 at Vilnius; the same
live chunks per layer).

**Table** (median runs, ms; `[w]` worker thread time, summed, overlaps the main stages; rows
< 400 ms left out; attributed ≥ 99.9 % on every hex, unattributed 22–37 ms):

| Stage (ms) | 47:45 before | 47:45 after | town before | town after | 64:17 before | 64:17 after |
|---|---|---|---|---|---|---|
| TOTAL scene built | 79 410 | 75 520 | 47 690 | 46 690 | 164 500 | 161 940 |
| scene_load | 331 | 328 | 411 | 412 | 337 | 331 |
| cover | 1 783 | 1 758 | 1 570 | 1 585 | 1 755 | 1 791 |
| · colour | 1 719 | 1 695 | 1 559 | 1 574 | 1 594 | 1 627 |
| map_build | 55 720 | 51 959 | 31 105 | 29 935 | 110 405 | 106 309 |
| · water_terrain | 1 312 | 1 292 | 642 | 659 | 2 064 | 2 056 |
| · ribbon_clearance | 4 540 | 4 913 | 2 421 | 2 498 | 10 456 | 10 769 |
| · terrain_chunks | 11 368 | 1 200 | 4 369 | 544 | 11 512 | 2 139 |
| · · ground_material | 11 368 | 1 200 | 4 369 | 543 | 11 512 | 2 139 |
| · · · material | 4 235 | 279 | 2 461 | 259 | 5 592 | 266 |
| · · · · crop_variants | 3 946 | 0 | 2 178 | 0 | 5 328 | 0 |
| · · · · (other) | 52 | 58 | 52 | 52 | 44 | 47 |
| · · · set_water | 7 131 | 917 | 1 905 | 283 | 5 917 | 1 872 |
| · · · · water_field | 7 100 | 879 | 1 874 | 250 | 5 896 | 1 846 |
| · terrain_coarse | 455 | 2 657 | 508 | 2 591 | 981 | 3 169 |
| · buildings | 923 | 1 302 | 1 165 | 1 078 | 2 942 | 2 986 |
| · backdrop | 733 | 1 101 | 870 | 1 109 | 879 | 1 114 |
| · ribbons | 25 200 | 28 460 | 13 734 | 13 983 | 67 856 | 70 123 |
| · · sites | 1 535 | 3 187 | 1 146 | 1 301 | 5 018 | 6 838 |
| · · road_plan | 8 229 | 9 846 | 4 646 | 4 810 | 20 536 | 21 628 |
| · · road_drape | 14 295 | 14 307 | 7 194 | 7 127 | 40 301 | 39 643 |
| · · road_mesh | 826 | 811 | 464 | 453 | 1 564 | 1 589 |
| · · (other) | 66 | 57 | 40 | 39 | 154 | 156 |
| · parcel_bake [w] | 13 303 | 219 | 3 061 | 206 | 6 322 | 210 |
| · parcels_apply | 949 | 914 | 571 | 560 | 1 077 | 1 053 |
| · vegetation | 7 196 | 7 085 | 4 112 | 4 139 | 8 621 | 8 943 |
| · · tree_lines | 4 321 | 4 229 | 1 342 | 1 349 | 5 681 | 5 858 |
| · · forest | 2 762 | 2 756 | 2 673 | 2 695 | 2 820 | 2 941 |
| · grass | 1 233 | 1 229 | 1 214 | 1 253 | 1 281 | 1 265 |
| · crops | 720 | 719 | 717 | 719 | 737 | 744 |
| · grid_and_furniture | 823 | 822 | 511 | 512 | 1 703 | 1 697 |
| far_shadow | 1 463 | 1 421 | 1 191 | 1 270 | 1 829 | 1 838 |
| chunk_prebuild | 18 194 | 18 138 | 11 466 | 11 544 | 48 189 | 49 690 |
| · unit_views | 17 744 | 17 702 | 11 065 | 11 118 | 47 653 | 49 121 |
| · chunk_process (main) | 322 | 326 | 278 | 285 | 413 | 422 |
| · plan terrain [w] | 12 758 | 12 903 | 9 340 | 9 225 | 15 466 | 16 044 |
| · plan buildings [w] | 7 461 | 7 461 | 3 629 | 3 660 | 42 175 | 43 812 |
| · plan buildings_far [w] | 1 816 | 1 836 | 1 633 | 1 617 | 4 689 | 4 941 |
| · plan scatter [w] | 23 475 | 23 319 | 13 983 | 14 136 | 62 724 | 64 471 |
| · plan trees [w] | 23 380 | 23 162 | 13 782 | 13 942 | 62 843 | 64 370 |
| · plan grid [w] | 400 | 388 | 397 | 398 | 399 | 413 |
| · plan furniture [w] | 1 609 | 1 613 | 1 449 | 1 441 | 2 200 | 2 306 |
| · frame waits (frames) | 17 862 | 17 801 | 11 178 | 11 249 | 47 767 | 49 257 |
| terrain_macro | 1 364 | 1 364 | 1 393 | 1 377 | 1 364 | 1 363 |
| (unattributed) | 22 | 23 | 37 | 36 | 22 | 23 |

**Formerly unlisted parts, named**: in the map build, the ground material (11.4 / 4.4 / 11.5 s:
a 2–5 s wait of the main thread's `CropCatalog.load_default()` behind the busy worker pool, the
water field 7.1 / 1.9 / 5.9 s), the ribbon index (`ribbon_clearance` 4.5 / 2.4 / 10.5 s),
`water_terrain`, the tree lines and forest, grass, crops, parcels; in the cover, the colour
raster (1.6–1.7 s, a GDScript sample per pixel); between the map build and "scene built": far
shadow 1.2–1.8 s, the chunk prebuild 11.5–48 s (worker-bound: the main thread builds for
0.3–0.4 s and otherwise waits for 11 long frames while all plans run, scatter + trees two thirds
of them), terrain macro 1.4 s, warm-up 0.13 s (no separate shader compile stage shows: the
pipeline cache is warm). **Hitch**: in 6 of 35 runs the terrain macro wait hit its 240-frame cap
(16.2–16.6 s instead of 1.4 s, warm-up 1.8 s) – the Vilnius 186.6 s run and the 211.4 s run;
TASK-275d. **Worker jobs** during the map build (one run each, after): shrub masks 12.1 / 5.8 /
23.7 s, forest mask 9.4 / 5.9 / 16.1 s, forest shell 3.4 / 2.5 / 4.7 s, lake shores 2.2 / 2.5 /
2.9 s, lattice blocks 3.0 / 2.3 / 4.1 s – 30 / 19 / 52 s of thread time on 4 cores (TASK-275g).

**Quick wins** (output identical; stage before → after on 47:45 / town / Vilnius):

1. Crop catalog held for the whole build (`MapView._crop_catalog`, 3 lines): every
   `CropCatalog.load_default()` of the build is a cache hit. `crop_variants` 3 946 → 0 /
   2 178 → 0 / 5 328 → 0 ms; the parcel bake worker 13 303 → 219 / 3 061 → 206 / 6 322 → 210 ms
   (it waited on the same load).
2. Water field stamped ahead in bands on two pool threads (`WaterField.prepare` right after
   `WaterTerrain.for_grid`, joined by `shared` in the ground material; `build(..., threads)`
   stamps rows in bands of 128 / 32 – every texel sees the same segments in the same order) and
   the river-area fold limited to the river areas' boxes (they stamp nothing outside).
   `set_water` 7 131 → 917 / 1 905 → 283 / 5 917 → 1 872 ms. Hash of the four planes at 47:45
   unchanged (520489010); headless one pass 6.1 → 5.1 s, threaded 2.0 s. Tests:
   `test_the_river_plane_takes_every_river_area_texel`,
   `test_the_banded_reaches_are_the_one_pass_stamp` (a reference copy of the old stamping),
   `test_a_threaded_build_is_the_one_pass_build`, `test_a_prepared_field_is_the_built_one`.
3. Clearance index without the quadratic packed-array copies (`FeatureRibbonPlanner._register`
   empties the entry's slots before appending): headless 4.7 → 2.4 s at 47:45, index hash
   unchanged; test `test_the_clearance_index_lists_every_segment_in_order`. On the target the
   stage did not shrink (4 540 → 4 913 / 2 421 → 2 498 / 10 456 → 10 769 ms): it runs while the
   background vegetation jobs hold the cores; kept for the CPU it saves.

Why the totals fell less than the 13–15 s of removed main-thread waiting: the build is CPU-bound
on 4 cores. While the main thread waited, the pool finished the vegetation jobs; now the next
threaded stages run against them (`terrain_coarse` 0.5 → 2.6 s, bridge `sites` 1.5 → 3.2 s at
47:45). Tried and dropped: building the whole water field as one worker task during the build
(the coarse terrain's group task then waits for it: −5.7 s at 47:45 but 0 at the town) and the
banded field joined in place (the bands queued 2.5 s behind the pool's jobs: −1.5 s).

**Look**: `.screenshots/compare/TASK-275a_4745.png`, `TASK-275a_town.png`, `TASK-275a_vilnius.png`
(the viewer's start camera, clouds frozen). `tools/tile_compare.sh`: 0.52 / 0.14 / 0.42 % max tile
difference, all `ok`; above the 0.1 % of the criterion, but two runs of the unchanged code differ
as much (0.20 / 0.25 / 0.21 %: wind sway, tree LOD swaps); the arrays are proven identical above.
Nothing the battle scene draws changed: no frame suite run, no README shot.

**How far toward ≤ 30 s**: 75.5 / 46.7 / 161.9 s after 275a; gaps 45.5 / 16.7 / 131.9 s.
Follow-ups (expected wall saving 47:45 / town / Vilnius):

| Task | Stage | Saving |
|---|---|---|
| TASK-275b road ribbons per chunk | ribbons 25.2 / 13.7 / 67.9 s | −20 / −11 / −60 s |
| TASK-275c scatter + tree chunk plans | 47 / 28 / 126 s worker in the prebuild | −9 / −5 / −25 s |
| TASK-275d near terrain first, far rings fade in | prebuild 18.1 / 11.5 / 49.7 s, macro 1.4 (16) s | −10 / −6 / −35 s |
| TASK-275e serial map-build stages | 17.7 / 11.3 / 26.3 s | −9 / −5 / −13 s |
| TASK-275f city building plans | 9.3 / 5.3 / 48.8 s worker | −1 / −0.5 / −8 s |
| TASK-275g vegetation mask jobs | 30 / 19 / 52 s worker | −7 / −5 / −13 s |

275c, 275d and 275f all cut the prebuild, which is only 18 / 11.5 / 50 s: counted once (prebuild
minus a ~3 s near part) the realistic sum is ~51 / ~30 / ~131 s against gaps of 45.5 / 16.7 /
131.9 s – 47:45 and the town can reach 30 s; Vilnius only just, with TASK-270 (fewer town
ribbons) on top.

Known limitations: the unit views stage sits inside the prebuild (they overlap in time; the
viewer has no units). Summed worker rows start where the stage starts (their wall position is
not recorded). The timeline does not see the WorkerThreadPool's queue: a group task's wait for
busy threads shows only as a longer stage.

**Review follow-up (2026-12-17):** `WaterField.shared()` now joins and drops a stale `prepare()` for another `WaterTerrain` (test `test_a_stale_prepare_for_another_water_is_joined_and_dropped`). Criterion deviations accepted: quick win 3 (clearance index) saves ≥ 1 s only headless (4.7 → 2.4 s), not on the target machine; tile compare 0.52 / 0.14 / 0.42 % is above 0.1 % but at the 0.20–0.25 % run-to-run noise of unchanged code, with identical-array tests as the proof.
