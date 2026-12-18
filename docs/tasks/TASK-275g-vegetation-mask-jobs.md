# TASK-275g: Terrain load time (7/n) – the vegetation mask jobs that fill the worker pool during the map build

- **Status**: idea
- **Layers**: presentation (`RealScaleVegetation.prepare` jobs: forest mask, shrub masks, forest shell, lake shores; `TerrainLattice.warm_blocks_async`)
- **Depends on**: TASK-275a
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; docs/GPU_SCATTER_PATTERNS.md; Implementation notes of TASK-275a
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The background jobs `RealScaleVegetation.prepare` starts at the beginning of the map build stop taking the cores the build's own threaded stages need, so those stages (coarse terrain, bridge sites, road plan / drape) run at full speed.

## Context

Measured by the TASK-275a load timeline (Windows, RX 580, i5-2500K 4 cores, one run each, worker spans recorded by `WorkerJob` and `TerrainLattice.wait_blocks`). They start at `vegetation_prepare` (~8.7 s into the load at 47:45) and run during `terrain_coarse`, `buildings`, `backdrop` and `ribbons`:

| worker ms | Suwalki 47:45 | Suwalki town | Vilnius 64:17 |
|---|---|---|---|
| Shrub masks | 12 100 | 5 821 | 23 745 |
| Forest mask | 9 424 | 5 885 | 16 149 |
| Forest shell | 3 398 | 2 540 | 4 742 |
| Lake shores | 2 150 | 2 534 | 2 947 |
| lattice blocks (low priority, one thread) | 2 988 | 2 311 | 4 141 |
| sum | 30 060 | 19 091 | 51 724 |

The map build is CPU-bound on the 4-core target: 275a's quick wins removed 13–15 s of main-thread waiting (ground material), but the totals dropped only by 1–4 s, because the next threaded stages then ran against these jobs (`terrain_coarse` 0.5 → 2.6 s, `sites` 1.5 → 3.2 s at 47:45). A WorkerThreadPool group task (`-1` = all threads) finishes only when every thread it asked for has run its share, so one long single job delays it until that job ends.

## Expected saving

Halving the jobs' CPU (GPU masks, coarser rasters, or computing them per chunk later) is worth about a quarter of their sum in wall time: −7 s / −5 s / −13 s. Can move behind the first frame: partly (masks beyond the near rings).

## Acceptance criteria (testable)

- [ ] (to be refined) The summed worker time of the listed jobs ≤ half of today's on each reference hex; identical masks where the algorithm stays (array / hash tests).
- [ ] (Only if the task changes what the battle scene draws – keep this line, add the layer's own budget in ms above it) Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Open the terrain viewer at the three reference hexes; read the `Load timeline:` line (`LOAD_TIMELINE_BLOCK=1` for the worker rows).
2. Expect shorter `terrain_coarse` / `ribbons` stages, the forest and bushes unchanged.

## Player manual

None (load time only).

## Out of scope

- The chunk plans of scatter / trees (TASK-275k/275l).

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations._
