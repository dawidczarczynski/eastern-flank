# TASK-275d: Terrain load time (4/n) – near terrain first, far rings and bakes fade in after the loading screen

- **Status**: idea
- **Layers**: presentation (`BattleController` loading, `ChunkManager`, `ChunkRings`, `TerrainMacro`, `FarSunShadow`, the chunk layers' materials)
- **Depends on**: TASK-275a
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; Implementation notes of TASK-275a
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The loading screen goes as soon as the near terrain around the start camera is complete; the far rings (terrain, buildings, foliage chunks), the terrain macro bakes and the far shadow finish in the background and fade in within a few seconds instead of popping (the human's decision of 2026-12-17 for TASK-275).

## Context

Measured by the TASK-275a load timeline (Windows, RX 580, i5-2500K 4 cores, median of 3 runs). Everything the rings ask for is built behind the loading screen today (`BattleController._prebuild_chunks`, `ChunkManager.loading`: one unlimited batch on all cores), then the terrain macro bakes run (up to 240 frames) and the renderer warms up:

| ms | Suwalki 47:45 | Suwalki town | Vilnius 64:17 |
|---|---|---|---|
| chunk_prebuild (wall; worker-bound) | 18 194 | 11 466 | 48 189 |
| · of it plan buildings + buildings_far (worker, summed) | 9 277 | 5 262 | 46 864 |
| · plan terrain (worker, summed) | 12 758 | 9 340 | 15 466 |
| terrain_macro (deferrable) | 1 364 | 1 393 | 1 364 |
| far_shadow | 1 463 | 1 191 | 1 829 |
| warm_up | 132 | 132 | 132 |

`terrain_macro` hit its 240-frame cap in 6 of 35 runs (16.4–16.6 s instead of 1.4 s, with a 1.8 s `warm_up`): a frame stall during the bakes; it never changes the picture (an unbaked chunk draws the full ground material).

## Expected saving

The far part of the prebuild (most chunks of every ring lie beyond the start view) plus the macro bakes: −10 s / −6 s / −35 s, more with TASK-275c. Can move behind the first frame: that is the task.

## Acceptance criteria (testable)

- [ ] (to be refined) The loading screen goes when the chunks within the start camera's view are built; the load timeline shows the far rings / macro bakes as stages after the "scene built" marker (or as deferrable stages).
- [ ] Far chunks appear by a fade (dither / alpha over ~0.5 s), never a pop; near terrain is complete on the first frame.
- [ ] The 240-frame macro wait no longer blocks the loading screen.
- [ ] (Only if the task changes what the battle scene draws – keep this line, add the layer's own budget in ms above it) Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Open the terrain viewer at the three reference hexes.
2. Expect the picture much sooner, the near terrain complete at once, the far distance filling in within a few seconds by a gentle fade.

## Player manual

None (load time only).

## Out of scope

- Making the plans themselves cheaper (TASK-275c, TASK-275e).

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations._
