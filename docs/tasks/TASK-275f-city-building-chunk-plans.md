# TASK-275f: Terrain load time (6/n) – building chunk plans in cities

- **Status**: idea
- **Layers**: presentation (`BuildingField` layers `buildings` / `buildings_far`, `BuildingMass`, `BuildingMask`)
- **Depends on**: TASK-275a
- **Sections**: ARCHITECTURE "Chunked world"; Implementation notes of TASK-195a, TASK-275a; ADR 0044 appendix (the LOD1 spike)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

A city cut (Vilnius) does not spend tens of seconds of worker time planning the LOD1 and far building tiles before the first frame.

## Context

Measured by the TASK-275a load timeline (Windows, RX 580, i5-2500K 4 cores, median of 3 runs), summed worker plan time inside `chunk_prebuild` (wall ≈ sum / 4 cores):

| ms | Suwalki 47:45 | Suwalki town | Vilnius 64:17 |
|---|---|---|---|
| plan buildings (LOD1 tiles, worker) | 7 461 | 3 629 | 42 175 |
| plan buildings_far (worker) | 1 816 | 1 633 | 4 689 |
| ≈ wall share of chunk_prebuild | ~2.3 s | ~1.3 s | ~11.7 s |
| map_build/buildings (main: field setup) | 923 | 1 165 | 2 942 |

ADR 0044's spike: one LOD1 tile plan ~270–330 ms for 278 buildings. A bake was rejected (TASK-272a); the runtime plan has to get cheaper (shared roof / wall templates, coarser LOD1 far from the camera, fewer tiles before the first frame with TASK-275d).

## Expected saving

−1 s / −0.5 s / −8 s of wall time. Can move behind the first frame: the far tiles (with TASK-275d).

## Acceptance criteria (testable)

- [ ] (to be refined) `plan buildings` + `plan buildings_far` at Vilnius ≤ 15 s summed worker time; the buildings look the same (before / after shots).
- [ ] (Only if the task changes what the battle scene draws – keep this line, add the layer's own budget in ms above it) Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Open the terrain viewer at Vilnius 64:17; read the `Load timeline:` line.
2. Expect a shorter `chunk_prebuild`, the same buildings.

## Player manual

None (load time only).

## Out of scope

- The near-first loading (TASK-275d).

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations._
