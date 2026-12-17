# TASK-275c: Terrain load time (3/n) – the scatter and tree chunk plans off the CPU

- **Status**: idea
- **Layers**: presentation (`FoliageChunks` scatter / tree layers, `TreeField`, `ChunkManager`), shaders
- **Depends on**: TASK-275a
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; docs/GPU_SCATTER_PATTERNS.md; Implementation notes of TASK-275a
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The chunk prebuild behind the loading screen stops being bound by the CPU planning of the scatter (rocks, bushes, small props) and the map trees, so the terrain shows much sooner.

## Context

Measured by the TASK-275a load timeline (Windows, RX 580, i5-2500K 4 cores, median of 3 runs). The prebuild (`chunk_prebuild`) is worker-bound: the main thread only builds (0.3–0.4 s) and waits for frames; the wall time is the summed plan time of all layers divided by the 4 cores. The `scatter` and `trees` layers (FoliageChunks, planned per chunk in GDScript on the WorkerThreadPool) are two thirds of it:

| ms | Suwalki 47:45 | Suwalki town | Vilnius 64:17 |
|---|---|---|---|
| chunk_prebuild (wall) | 18 194 | 11 466 | 48 189 |
| plan scatter (worker, summed) | 23 475 | 13 983 | 62 724 |
| plan trees (worker, summed) | 23 380 | 13 782 | 62 843 |
| plan terrain (worker) | 12 758 | 9 340 | 15 466 |
| plan buildings + buildings_far (worker) | 9 277 | 5 262 | 46 864 |
| all plans (worker) | 72 908 | 45 633 | 194 498 |

The scatter and tree plan times are equal to the millisecond on every hex: probably one shared plan (one layer's plan computes both, the other waits for it, or the time is counted twice) – check first. CLAUDE.md "Performance budget": per-instance placement belongs on the GPU (TASK-217 framework, docs/GPU_SCATTER_PATTERNS.md); a CPU plan above ~20 ms a chunk needs a justification.

## Expected saving

The two layers are ~64 % of the plan time: −9 s / −5 s / −25 s of wall time if they move to GPU placement (or a far cheaper plan). Can move behind the first frame: the far part (with TASK-275d).

## Acceptance criteria (testable)

- [ ] (to be refined) `plan scatter` + `plan trees` in the load timeline ≤ 10 % of today's on each reference hex, same placement rules (twin test of the shader hash, as the other GPU layers).
- [ ] (Only if the task changes what the battle scene draws – keep this line, add the layer's own budget in ms above it) Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Open the terrain viewer at the three reference hexes; read the `Load timeline:` line.
2. Expect a much shorter `chunk_prebuild`; bushes, rocks and map trees look as before.

## Player manual

None (load time only).

## Out of scope

- The near-first / fade-in loading itself (TASK-275d).

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations._
