# TASK-275e: Terrain load time (5/n) – overlap the single-threaded stages of the map build

- **Status**: ready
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

- [ ] Before any change: a throwaway switch (not committed) runs the independent stages as concurrent jobs / starts the masks early (output may differ); time 47:45, town and Vilnius (median of 3) and record the bound and the base. If the bound is < half of the estimate above (−3 / −1.5 / −4 s), stop and ask the human.
- [ ] Per stage in the table above that moves (>= 0.7 s): hash of its output (arrays / meshes) with workers == run serially == value before this task, on all three hexes' data (test; a small fixture hex in unit tests).
- [ ] Determinism: the same hashes with the pool forced to 1 thread and to 4 threads, and with job completion order shuffled (test hook).
- [ ] The background masks (forest, shrub, lattice blocks) start no later than the end of ribbon_clearance's own inputs; the `Load timeline` / `LoadJobs` log shows their start earlier than the 8.7 s of today at 47:45 (read from the log, recorded in the notes).
- [ ] Main-thread code of a moved stage touches no `Node`, scene tree or `RenderingServer` (planner functions are static / pure; test calls them off the main thread).
- [ ] A stage waiting for a worker yields frames (`_pause()` / `build_pause` still fires >= 250 ms apart); with the load log on, the log keeps updating during map_build.
- [ ] No group task starves: no worker job of this task runs > 2 s as one task (long jobs are split in chunks), checked on `LoadJobs` records.
- [ ] Load gate: "scene built" drops by >= 70 % of the measured bound at 47:45, town and Vilnius (median of 3, RX 580 / i5-2500K); per-stage main and worker ms before / after in the notes.
- [ ] `tools/readme_screenshot.sh` image unchanged (or a map hash equal to before).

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

_Filled in by the agent when done: what was done, decisions, known limitations._
