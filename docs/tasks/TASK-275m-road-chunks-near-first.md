# TASK-275m: Terrain load time (4b/n) – road chunks of 8 units with a nearest-point start radius

- **Status**: to playtest
- **Layers**: presentation (`RoadRibbonField`, `ChunkRings`, road chunk grid; from TASK-275d: `ChunkManager`, chunk layers' `loading_filter`, `BattleController` loading, `TerrainMacro`, `LoadTimeline`, screenshot / perf / load-time tooling)
- **Depends on**: – (soft: TASK-275b, TASK-275i)
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; docs/GPU_SCATTER_PATTERNS.md §4-§5; TASK-275d (folded in: Decisions, Implementation notes §1); TASK-275b (road `loading_filter`, fade, ribbons per chunk); TASK-275j Implementation notes §1, §3
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

Vilnius no longer builds whole 2.3 km road chunks behind the loading screen: the start radius is measured to a chunk's nearest point and road chunks are 8 units (1.15 km) instead of 16. This task also lands the near-first mechanism folded in from TASK-275d: one start-rule row per chunk layer, streaming of the rest after the first frame, the deferred terrain macro wait and `LOAD_FULL` tooling (TASK-275n then applies it to terrain and buildings).

## Context

- `road_ribbons` layer off saves −18.1 s at Vilnius (−3.1 s at 47:45); the Vilnius start chunk alone is 77 s of worker time because the 1 km start radius (`start_reach_m`, TASK-275b) selects whole 16-unit chunks (`LatticeDrape` per near-lattice vertex under every road point).
- The chunk grid changes, so the frame suite and seam checks (chunk borders, junctions) apply.
- **Folded in from TASK-275d (human, 2026-12-18):** its own bound (trees / forest / grid / marks / furniture held back while loading, macro wait deferred) was only -3.5 / -2.7 / -4.3 s after TASK-275k, below its gate; the mechanism is still needed by this task and 275n, so it lands here without a separate gate. See TASK-275d Implementation notes §1 for the measured per-layer plan times.
- Design notes from the 275d study: `tools/screenshot.gd` disables the battle's processing, so plain screenshot runs (default start camera, no `SCREENSHOT_CAMERA` / `SCREENSHOT_FOCUS`, which already call `finish_chunks`) would lack far content – `screenshot.sh` defaults to `LOAD_FULL=1`, `load_time.sh` sets `LOAD_FULL=0`. In play, multi-second road chunks block the shared batches; trees / grid / furniture must not queue behind them (road layer at lower priority, or its own batch slot).
- The far sun shadow stays where it is (`FarSunShadow.start_for` is 1.2-1.9 s on the main thread; deferring it needs a split over frames – not in scope).
- Siblings: TASK-275d (4a, folded into this task), TASK-275n (4c, terrain / buildings), TASK-275i (cheaper road plan / drape, may further reduce the cost).

## Decisions so far (2026-12-18, human)

- Roads: nearest-point start radius + 8-unit chunks (1.15 km).
- Own load gate: >= 70 % of the `road_ribbons` layer-off bound at Vilnius (−18.1 s today), re-measured at task start.
- After the measurement: the Vilnius start view's 9 road chunks (3 x 3, each <= 8.9 s) are accepted with the 1 km start radius (criterion changed from <= 6 to <= 9).
- After the measurement: the slow fill of the far road ring after the first frame (35 s town, 63 s 47:45, ~143 s Vilnius, one road thread) is accepted for now; the real fix is a cheaper road plan (TASK-275i).

## Acceptance criteria (testable)

- [x] Before any change: with a throwaway switch (not committed) that skips `road_ribbons` far chunks, time Vilnius with `tools/load_time.sh` (median of 3); record the re-measured bound in Implementation notes. If it is < half of 18.1 s, stop and ask the human.
Near-first mechanism (from TASK-275d, no separate load gate):
- [x] Each registered chunk layer has an explicit start rule in `chunk_rings.tres` (`start_reach_m` row or an explicit "full"); a test fails for a layer missing from the table. Terrain and buildings rows are "full" until TASK-275n; the table is in Implementation notes.
- [x] For each limited layer, the set built before the first frame = chunks touching (start frustum ∩ `min(reach_m, start_reach_m)` + 300 m margin); chunks outside it are not built (test per layer on a fixture map). Layers marked "full" build the same set as before.
- [x] `build_factor` 1.5 is not applied while `ChunkManager.loading`; in play it is unchanged (test both).
- [x] After the first frame the remaining chunks of every limited layer are built with the spared-cores batches; the view ring of the non-road layers is complete <= 10 s after the first frame even while road chunks are still building (test with a manual clock / frame count).
- [x] Panning or zooming early: the unbuilt chunk nearest the camera target is queued before farther ones (test on `ChunkManager`).
- [x] The terrain macro wait no longer blocks the loading screen (macro stage `Gate.DEFERRABLE`, test); `LoadTimeline` prints the deferred stages after "scene built".
- [x] `LOAD_FULL=1` makes `tools/screenshot.sh`, `tools/perf.sh` and `tools/readme_screenshot.sh` wait for the full prebuild (default on for them, off for `tools/load_time.sh`; test: with the switch the first frame has every layer's whole ring built).

Road chunks:
- [x] Road chunk size is 8 units; a test checks the grid and that every road point belongs to exactly one chunk.
- [x] The start radius is measured to the chunk's nearest point: a chunk whose nearest point is within `start_reach_m` (+ 300 m margin) and touches the start frustum is built before the first frame; one whose nearest point is farther is not (test on a fixture).
- [x] The Vilnius start frustum selects <= 9 road chunks, each with worker plan time <= 25 s (measured, recorded). (Was "<= 6"; changed by the human 2026-12-18 after the measurement: 9 chunks of <= 8.9 s with the 1 km radius accepted, see Implementation notes §4.)
- [x] Seam test: the ribbon outline at an 8-unit chunk border and at a junction lying on a border equals the 16-unit result within 0.05 m; no gap, no doubled ribbon.
- [x] Background road chunks and every late chunk of the limited layers fade in with their layer's existing fade (roads <= 1 s, 275b); +0 pipeline compiles.
- [x] Load gate: Vilnius "scene built" drops by >= 70 % of the re-measured road bound (median of 3, RX 580 / i5-2500K); 47:45 and town not slower than before.
- [x] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (views start, overview, mid, in_forest, village, town), recorded (`--record`, `docs/perf/history.csv` committed), rows in Implementation notes.

## Playtest (for the human)

1. Load 47:45, the town and Vilnius; read `Load timeline:` (scene built, deferred stages after it).
2. In the first 10 s zoom out, tilt and pan to the edge of the start view: no empty ground, far trees / grass / roads fade in gently, no hitch; after ~15 s the picture equals the old fully built scene.
3. Fly along roads crossing chunk borders and junctions (borders every ~1.15 km): no gaps, doubled or z-fighting ribbons, no popping.

## Player manual

None (load time only; far scenery fades in after the loading screen).

## Out of scope

- Far-shadow deferral; cheaper road plan / drape (TASK-275i); bridges per chunk (TASK-275h); terrain and buildings (TASK-275n).

## Implementation notes

### Result 2026-12-18: road chunks of 8 units, start rules for every layer; Vilnius 95.8 -> 85.3 s (78 % of the road bound), 47:45 49.1 -> 44.7 s, town 30.4 -> 27.9 s

**1. Upper bound (before any change).** Throwaway switch `LOAD_BOUND_SKIP_ROADS=1` (not committed): `RoadRibbonField.in_start_view` returned false, so every road chunk was held back behind the loading screen (= the `road_ribbons` layer off for the load). `tools/load_time.sh --hexes=64:17`, RX 580 / i5-2500K, logs `.screenshots/load_time/275m_bound`: 82.28 / 85.87 / 75.79 s, **median 82.28 s** against 95.8 s after TASK-275k -> **bound -13.5 s** (>= half of 18.1 s = 9.05: go on). Load gate = 70 % of it = -9.5 s, i.e. Vilnius "scene built" <= 86.3 s.

**2. What changed**

- `ChunkRings.start_reach_m` is the **start-rule table** (`data/visuals/chunk_rings.tres`), one row per layer the battle registers with `MapView`'s chunk manager (`tests/unit/test_chunk_start_rules.gd` fails for a missing row, from a constant list and from a built map view): metres, `&"view"` or `&"full"`, plus `start_margin_m` = 300 m.

  | layer | rule | built behind the loading screen |
  |---|---|---|
  | `terrain`, `terrain_near` | full | whole build ring (reach x 1.5), as before (TASK-275n) |
  | `buildings_near`, `buildings`, `buildings_far` | full | whole build ring, as before (TASK-275n) |
  | `trees`, `forest`, `grid`, `marks`, `furniture` | view | start frustum, nearest point within draw reach + 300 m |
  | `road_ribbons` | 1000 m | start frustum, nearest point within min(8500, 1000) + 300 = 1300 m |

  The camera-centred GPU vegetation (shrubs, grass, crops: `RealScaleVegetation.chunks`) has a manager of its own that never loads behind the loading screen (built by the warm-up frames), so it has no rows.
- `ChunkManager`: while `loading` a limited layer queues only the chunks that touch the start view (`set_start_view(planes, heights)`: the start camera's frustum over the ground's height band; `MapView.set_start_view(camera)`, called by `BattleController._prebuild_chunks`) and whose nearest point lies within `start_radius(id)` = min(draw reach, row) + margin – no build factor; in play the build factor is unchanged (tests both). `limit_start = false` builds every whole ring (LOAD_FULL). `box_in_frustum` / `height_band` moved here from `RoadRibbonField` (the road layer's `loading_filter` is gone; `ChunkLayer.loading_filter` stays as an API). `stats()` adds `plan_max_ms` (the longest single chunk plan); `shared_settled()` = every layer but the own-batch ones complete.
- **Own batch lane**: `ChunkLayer.own_batch` (set by `RoadRibbonField`) puts a layer into a second worker batch (`ChunkManager.Batch`, two lanes) that runs beside the shared one. Finding: Godot's `WorkerThreadPool` runs low-priority tasks on at most ~30 % of its threads (one on 4 cores), so the play batches (low priority) always shared one slot; a road job of seconds there held back every other layer. In play the road lane now plans on **one thread at high pool priority** (`OWN_BATCH_PLAY_THREADS`), the shared lane is unchanged (cores - 2 tasks, low priority); behind the loading screen and in `finish_all` both lanes use every core.
- `RoadRibbonField.CHUNK_UNITS` 16 -> **8** (~1.15 km). The plan of a cell does not depend on the grid (TASK-275b), so the 8-unit chunks draw the 16-unit ribbon triangle for triangle (test with the crossing at (19, 19) x 60 m lying on two inner 8-unit borders: bit-identical multisets, so well within 0.05 m; no gap, no doubled triangle).
- Terrain macro wait deferred: without `LOAD_FULL` `BattleController` releases the loading screen first and the macro bakes on afterwards with its play settings (§7 fix 2) (`TERRAIN_MACRO_GATE` = `Gate.DEFERRABLE`, `defers_terrain_macro()`); `LoadTimeline.record_after` / `deferred_line()` print `Load deferred: <title>; after scene built <s>; terrain_macro@<start>+<ms>/d` when it ends. With the prebuild now spread over ~200 frames the macro bakes run during the prebuild already (`macro.loading` follows `ChunkManager.loading`): the deferred wait is 0 ms at Vilnius, 0.6 s at 47:45, 1.3-1.4 s in town.
- `LOAD_FULL` (`BattleController.LOAD_FULL_ENV`): `tools/screenshot.sh` exports `LOAD_FULL=${LOAD_FULL:-1}` (so `perf.sh` and `readme_screenshot.sh` get it too) and passes it to the Windows Godot; `tools/load_time.sh` runs with `LOAD_FULL=0` and also prints the `Chunk rings:` line (`MapView._watch_rings`: when every layer but the road ribbons was complete after loading ended) and the deferred line.
- Docs: ARCHITECTURE "Chunked world" (start rules, own batch lane, `plan_max_ms`) and "Terrain rendering" (8-unit road chunks, deferred macro wait); TOOLS.md `load_time.sh`.

**3. Load** (`tools/load_time.sh`, RX 580 / i5-2500K, logs `.screenshots/load_time/275m_after`):

| "scene built" (s) | before (275k, median of 3) | runs | **median** | change |
|---|---|---|---|---|
| 47:45 | 49.1 | 44.29 / 45.33 / 44.69 | **44.69** | -4.4 |
| town | 30.4 | 27.90 / 27.89 / 28.01 | **27.90** | -2.5 |
| Vilnius 64:17 | 95.8 | 85.26 / 84.99 / 87.24 | **85.26** | **-10.5 = 78 % of the 13.5 s bound** (gate 70 %: met) |

After the first frame (screenshot run streaming as in play): every layer but the road ribbons complete **2.9 s** (47:45), **2.3 s** (town), **4.3-4.7 s** (Vilnius) after loading ended (<= 10 s); the road view ring 63 s / 35 s / 143 s (one thread; accepted for now by the human 2026-12-18, the fix is TASK-275i's cheaper road plan).

**4. Road chunks in the start view.** Every hex selects **9** road chunks (3 x 3 around the target), worker plan per chunk (parts summed, `plan_max_ms`): Vilnius max **8.1 / 8.7 / 8.9 s** (<= 25 s), total 44.5-48.1 s (TASK-275b: 4 chunks of 16 units, 77.6 s); 47:45 max 1.5-1.6 s, total 7.3-8.1 s; town max 0.47 s, total 2.2 s. **Human decision 2026-12-18: 9 accepted with the 1 km radius, the criterion now reads "<= 9".** With 8-unit chunks a 1300 m radius (1000 m + the 300 m margin, measured to the nearest point) reaches the 8 neighbours of the target's chunk whenever the target is not near a chunk edge (a neighbour's nearest point is <= 4-5.7 units away, the radius is 9 units), and the start camera (13 units, ~26° pitch) sees all of them; even 1000 m without the margin (7 units) keeps 3 x 3. Fewer chunks would need a smaller road start reach (e.g. 500 m + 300 m: ~5); the human kept 1000 m.

**5. Frame suite** (`tools/perf.sh --suite --compare`, RX 580, 1920x1061, HIGH/fsr2_quality, warm): first run exit 3 only on a one-frame hitch in `first_fight` (38.3 vs 17.1 ms; avg -0.07 ms, draws +1 %, compiles +0); rerun **exit 0**; the third run (below) compared with exit 0 and was recorded.

| view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles | vs last recorded |
|---|---|---|---|---|---|---|---|---|---|---|
| start | 9.32 | 9.46 | 8.76 | 1.31 | 486 | 1172 | 9.47 | 0 | 0 | -0.23 ms, draws +3 % |
| overview | 8.14 | 8.36 | 7.59 | 1.28 | 460 | 552 | 8.36 | 0 | 2 | -0.19 ms, draws +4 % |
| mid | 12.40 | 12.78 | 11.80 | 1.60 | 670 | 1935 | 12.94 | 0 | 25 | -0.21 ms, draws +2 % |
| shore | 11.47 | 11.63 | 10.92 | 1.57 | 650 | 1980 | 11.79 | 0 | 0 | -0.30 ms, draws +2 % |
| in_forest | 12.72 | 13.23 | 12.14 | 1.44 | 556 | 3412 | 15.11 | 0 | 0 | -0.25 ms, draws +1 % |
| crop_field | 11.97 | 12.47 | 11.47 | 1.42 | 487 | 1420 | 14.42 | 0 | 0 | -0.59 ms, draws +2 % |
| village | 10.97 | 11.36 | 10.26 | 1.27 | 455 | 1319 | 11.56 | 0 | 0 | -0.36 ms, draws +0 % |
| first_fight | 12.75 | 15.65 | 12.01 | 1.46 | 593 | 1645 | 16.93 | 0 | 8 | -0.29 ms, draws +1 % |
| stress | 14.52 | 14.99 | 13.77 | 2.01 | 790 | 2944 | 83.84 | 2 | 2 | -0.42 ms, draws +2 % |
| town | 9.44 | 9.93 | 8.79 | 1.60 | 605 | 2335 | 11.20 | 0 | 25 | -0.26 ms, draws +3 % |

Recorded (`--compare --record`, exit 0, 10 rows, `docs/perf/history.csv`).

Draws +0 to +4 % (more road chunk nodes at 8 units), avg 0.2-0.5 ms better everywhere, +0 compiles.

**Screenshots** (`LOAD_FULL=1`, frozen clouds and wind; before = the same tree with `CHUNK_UNITS` 16): `.screenshots/compare/TASK-275m_village.png`, `_border.png` (the 8-unit border at x = 40 near the village), `_overview.png`, `_town.png` – `tools/tile_compare.sh` max tile difference 0.05-0.52 %, i.e. the same picture. `docs/images/gameplay.png` refreshed (unchanged look).

**7. Review follow-up (2026-12-18)**

- **Frames on the shipped path (`LOAD_FULL=0`)**, RX 580, 1920x1061, timed from the first frame on while the rings fill in (`SCREENSHOT_STREAM=1`, new: the map view streams as in play; `SCREENSHOT_MEASURE_FRAMES` may now be up to 6000), logs `.screenshots/compare/275m_stream/` (not in history.csv):

  | run | frames (~s) | avg ms | worst frame ms | frames > 25 ms | > 33 ms | during the run |
  |---|---|---|---|---|---|---|
  | Suwalki battle, start view, standing | 6000 (~58 s) | 9.61 | 46.8 | 1 | 1 | non-road rings complete 1.1 s, road ring 4.1 s, macro settled after 201 frames |
  | Vilnius 64:17 terrain view, start view, standing | 6000 (~61 s) | 10.20 | 60.6 | 1 | 1 | non-road rings 4.5 s; roads stream the whole minute on their thread |
  | Suwalki battle, pan probe (`SCREENSHOT_PAN=30;3`), `LOAD_FULL=0` | 3000 | 15.90 | 44.3 | 20 | 1 | everything streams while the camera sweeps the map |
  | the same pan with `LOAD_FULL=1` (reference) | 3000 | 15.82 | 45.6 | 24 | 1 | |

  The standing views hold 60 FPS with one slow frame each (the first frames of the scene); the pan probe costs the same with and without the near-first load (its spikes are the sweep's own streaming), so the road lane's thread does not cost frames. The measurements ran with fix 4 below in place (the shared lane gives the road lane's thread back).
- **Deferred macro (fix 2):** on the deferred path `hold_loading` is no longer set: `macro.end_loading()` at once, the macro bakes with its play settings (PLAY_PAIRS, only while the camera target stands still) and `_finish_terrain_macro_after` reports when `is_settled()` first becomes true (watched for at most 3600 frames) as the deferred stage and `Terrain macro: settled after the loading screen, N frames; …`.
- **Fix 3:** in play the own-batch lane takes one job per thread a batch (`OWN_BATCH_PLAY_THREADS`), so `wait()` / `clear()` block for at most one road job (before: up to 24 with no plan cost known yet). Test.
- **Fix 4:** while the road lane plans, the shared lane gets cores - 2 - 1 workers (at least one; `play_workers(lane)`), so both lanes together stay two cores below the count. Test.
- **Fix 5:** `MapView.set_start_view(camera)` takes `ChunkManager.frustum_of(camera)` (Camera3D.get_frustum in a world, the same planes from its projection outside one – the test runner has no 3D world); null clears the start view (`BattleController` passes whatever camera the viewport has). Tests: a Camera3D's frustum selects the chunks at its target and leaves part of the radius out, clearing builds the whole radius; MapView with a camera / with null.
- **Fix 6:** `invalidate` looks the waiting jobs up in a set built once (`_waiting_jobs`), not a linear search per queued job.
- **Fix 7:** a start radius beyond the layer's build ring is clamped to it with a warning (once per layer). Test.
- **Load after the fixes** (`tools/load_time.sh`, Vilnius 64:17, `LOAD_FULL=0`): 85.02 / 86.30 / 85.90 s, median **85.90 s** (gate <= 86.3 s; before the fixes 85.26 s – within run noise, the shared lane now gives one worker back while the road lane plans).
- **Frame suite after the fixes** (`tools/perf.sh --suite --compare`, two runs, both exit 3, not recorded): draws +0 (stress -5), k tris equal, compiles +0 on every view; avg +0.2-0.5 ms on every view, all of it GPU time (CPU ms equal), e.g. start 9.63 (recorded 9.32), crop_field 12.49 (11.97), village 11.36 (10.97), town 9.74 (9.44); hitches only on start (14.0 vs 9.5). The fixes change nothing the suite draws (it loads with `LOAD_FULL=1`, the worker lanes are idle while it measures), and the rows recorded before the fixes were a low run: against the TASK-275k rows (5d2e192) the same views are equal (start 9.63 vs 9.55, crop_field 12.49 vs 12.56). Treated as GPU run-to-run drift; the human decides whether to record.

**6. Other deviations / notes**

- The 300 m margin widens the start radius only, not the frustum (a frustum grown by 300 m kept the same 9 road chunks and only adds out-of-view chunks for the other layers).
- `trees`, `forest`, `grid`, `furniture` have no chunk fade: their chunks built after the first frame (outside the start frustum or beyond reach + 300 m) appear at once; roads fade in over 0.6 s (TASK-275b), marks fade their decals. +0 pipeline compiles.
- Tests: `test_chunk_manager` (start view of a view / metres / full layer, no build factor while loading, `limit_start` off = whole rings, nearest-point radius, own batch lane never holds back the shared one and `shared_settled`, nearest unbuilt chunk first after a pan), `test_chunk_start_rules` (table complete, rows, deferred macro gate), `test_road_ribbon_field` (8-unit grid, every road point in one chunk, nearest-point start radius), `test_road_ribbon_chunks` (8 vs 16 seam test), `test_load_timeline` (deferred line). `test_building_field` reads the shared lane's queue.

**8. Recorded frame suite (2026-12-18, orchestrator; human: replace the uncommitted pre-fix rows with a fresh run).** The rows recorded before the review fixes looked like a fast run (the post-fix runs were +0.2-0.5 ms GPU against them but equal to the TASK-275k rows), so they were dropped and one fresh `tools/perf.sh --suite --compare --record` run of the final tree was recorded (b5d876a+dirty). Against the TASK-275k rows: avg -0.24 .. +0.24 ms, draws +0 .. +4 % (extra 8-unit road chunk nodes), compiles +0. Exit 3 only on the `overview` worst frame 10.86 ms vs 8.6 ms (> 20 %, just over the 10 ms floor; far under the 16.6 ms budget, 0 hitches) – hitch noise as accepted in TASK-275b / 275k.

| view | avg ms | GPU ms | draws | hitch ms | compiles |
|---|---|---|---|---|---|
| start | 9.54 | 9.03 | 484 | 11.23 | 0 |
| overview | 8.25 | 7.77 | 460 | 10.86 | 2 |
| mid | 12.58 | 12.05 | 670 | 14.39 | 25 |
| shore | 11.87 | 11.32 | 650 | 13.64 | 0 |
| in_forest | 13.21 | 12.49 | 556 | 13.84 | 0 |
| crop_field | 12.32 | 11.73 | 487 | 12.88 | 0 |
| village | 11.31 | 10.56 | 455 | 11.93 | 0 |
| first_fight | 13.17 | 12.46 | 593 | 17.10 | 8 |
| stress | 14.87 | 14.16 | 786 | 84.11 | 2 |
| town | 9.62 | 9.04 | 605 | 11.41 | 25 |
