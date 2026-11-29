# TASK-223k: Lake shores: reed belts standing in the water, water lilies, alder carr – GPU-placed

- **Status**: blocked
- **Layers**: presentation (GPU vegetation layers, masks)
- **Depends on**: TASK-223g
- **Sections**: ADR 0033; docs/GPU_SCATTER_PATTERNS.md
- **Model**: sonnet
- **Tags**: battle-look

## Goal

Lake shores look like the real Suwałki lakes: a reed belt in the shallows, lilies in sheltered bays, wet alder woods on flat shores – the shoreline stops being a clean cut between water and field.

## Acceptance criteria (testable)

- [ ] Reeds in the water: GPU-placed reed clumps on lake bed depth 0-1.2 m (from `WaterTerrain`), density highest at 0.2-0.8 m, belt broken by noise (gaps, bays); none on steep (> 15°) shores, on bridges or in front of built-up land.
- [ ] Water lilies: flat leaf cards on the surface at depth 0.5-2 m in sheltered spots (distance from the open water / shore curvature), sparse.
- [ ] Alder carr: on flat, wet lake shores (slope ≤ 5°, within 30 m of the water) where the cover is not forest, the 223g belt becomes denser alder (data in the belt rules).
- [ ] GDScript reference of the placement rules with tests (depth bands, nothing on dry land / deep water / bridges); no CPU per-chunk plan.
- [ ] 60 FPS on HIGH kept; close screenshots at `lake31_inlet` and `lake_shore_close` (focus in TASK-223e findings) Read and described in the notes.

## Playtest (for the human)

1. Battle on Suwałki, zoom to a lake: a reed belt stands in the shallow water along flat shores, lilies in a bay, alders behind the reeds.

## Player manual

None.

## Out of scope

- Movement rules in reeds / marsh.

## Implementation notes

_Filled in by the agent when done._
