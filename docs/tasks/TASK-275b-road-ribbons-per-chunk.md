# TASK-275b: Terrain load time (2/n) – real road ribbons built per chunk around the camera, not for the whole cut up front

- **Status**: idea
- **Layers**: presentation (`FeatureRibbons`, `RoadRibbons`, `RoadJunctions`, `LatticeDrape`, `WaterBridges`, `ChunkManager`)
- **Depends on**: TASK-275a (soft: TASK-270)
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; Implementation notes of TASK-266 and TASK-275a
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The terrain viewer (and the battle) no longer waits for the road ribbons of the whole cut: only the ribbons near the camera are built before the loading screen goes, the rest follow per chunk.

## Context

Measured by the TASK-275a load timeline (Windows, RX 580, i5-2500K 4 cores, median of 3 runs, `tools/load_time.sh`), stage `map_build/ribbons` – the largest single stage on every reference hex, all of it on the main thread's critical path:

| ms | Suwalki 47:45 | Suwalki town | Vilnius 64:17 |
|---|---|---|---|
| ribbons (FeatureRibbons.add_to) | 25 200 | 13 734 | 67 856 |
| · bridge sites (WaterBridges.sites) | 1 535 | 1 146 | 5 018 |
| · road plan (RoadRibbons.mesh, threaded) | 8 229 | 4 646 | 20 536 |
| · road drape (LatticeDrape, threaded) | 14 295 | 7 194 | 40 301 |
| · road mesh (ArrayMesh) | 826 | 464 | 1 564 |
| share of "scene built" | 32 % | 29 % | 41 % |

TASK-266 already threaded the plan and the drape and named the directions: per-chunk ribbons (ChunkManager layer, coarser step far away) and / or a drape in the vertex shader from the terrain height texture (the flat ribbon then no longer depends on the terrain). TASK-270 (fewer town ribbons) is independent and cuts the input.

## Expected saving

Most of the stage before the first frame: −20 s / −11 s / −60 s if the near chunks (the camera's start view) are planned and draped first and the far ones follow behind the loading screen or after it (they fade in, as decided for TASK-275). Can move behind the first frame: yes, except the near ring.

## Acceptance criteria (testable)

- [ ] (to be refined) `map_build/ribbons` in the load timeline ≤ 3 s on each reference hex; the far ribbon chunks arrive within a few seconds after the first frame without a pop.
- [ ] The look of the roads is unchanged (before / after shots, `tools/tile_compare.sh`).
- [ ] (Only if the task changes what the battle scene draws – keep this line, add the layer's own budget in ms above it) Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Open the terrain viewer at the three reference hexes; read the `Load timeline:` line.
2. Expect the ribbons stage near zero and the roads complete around the camera on the first frame.

## Player manual

None (load time only).

## Out of scope

- Fewer town ribbons (TASK-270).

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations._
