# TASK-275e: Terrain load time (5/n) – the single-threaded stages of the map build

- **Status**: idea
- **Layers**: presentation (`FeatureRibbonPlanner.clearance_index`, `TreeLines`, `RealScaleVegetation.build_forest`, `SatelliteColour.from_layer`, `WaterTerrain.for_grid`, `MapView.build` order)
- **Depends on**: TASK-275a
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; Implementation notes of TASK-275a
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The main thread's serial steps of the map build (GDScript loops that run while worker cores idle) get cheaper or move to workers, so the map build is no longer a chain of single-core stages.

## Context

Measured by the TASK-275a load timeline (Windows, RX 580, i5-2500K 4 cores, median of 3 runs, after 275a's quick wins). Main-thread stages that are single-threaded, each ≥ ~1 s somewhere:

| ms | Suwalki 47:45 | Suwalki town | Vilnius 64:17 |
|---|---|---|---|
| ribbon_clearance (FeatureRibbonPlanner lines + clearance index) | 4 913 | 2 498 | 10 769 |
| vegetation/tree_lines | 4 229 | 1 349 | 5 858 |
| vegetation/forest | 2 756 | 2 695 | 2 941 |
| cover/colour (SatelliteColour.from_layer: a GDScript `layer.sample` per pixel) | 1 695 | 1 574 | 1 627 |
| water_terrain | 1 292 | 659 | 2 056 |
| grass | 1 229 | 1 253 | 1 265 |
| parcels_apply | 914 | 560 | 1 053 |
| crops | 719 | 719 | 744 |
| sum | 17 747 | 11 307 | 26 313 |

Notes from 275a: the clearance index's quadratic packed-array copies are fixed (headless 4.7 → 2.4 s at 47:45, but on Windows the stage did not shrink: it runs while the build's background jobs hold the cores, TASK-275g); what remains is ~1 M segment entries registered one by one in GDScript and the ribbon lines' plan. The colour crop samples the layer's own pixel centres, so it is probably an image crop (prove equality first). The worker pool is shared and the build is CPU-bound on 4 cores: moving a serial stage to a worker only pays where cores really idle (a group task waits until every thread it asked for is free, so a long single worker task delays every group task queued after it).

## Expected saving

−9 s / −5 s / −13 s (half of the listed sum by threading or cheaper algorithms). Can move behind the first frame: no (the build needs them), except the far parts of the tree lines.

## Acceptance criteria (testable)

- [ ] (to be refined) Each listed stage ≤ half of today's on each reference hex; identical output (arrays / hash tests as in 275a).

## Playtest (for the human)

1. Open the terrain viewer at the three reference hexes; read the `Load timeline:` line.
2. Expect the listed stages shorter and the terrain unchanged.

## Player manual

None (load time only).

## Out of scope

- The road ribbons (TASK-275b), the chunk plans (TASK-275c, TASK-275f).

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations._
