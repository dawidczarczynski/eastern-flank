# TASK-236: One reusable compute-compacted scatter layer – shrubs and reeds move onto it, ready for fences, road furniture and rubble

- **Status**: blocked
- **Layers**: presentation (`ForestFullTrees` generalised, `ShrubField`, lake-shore / riparian reed layers, `assets/shaders/*.glsl`)
- **Depends on**: TASK-230
- **Sections**: ADR 0036 (decision 6); docs/GPU_SCATTER_PATTERNS.md (§2 trap, §3 compaction, §7 culling – read first); ADR 0027 amendment 2, ADR 0033
- **Model**: opus (compute, capacities, LOD hand-over, determinism vs the GDScript reference)
- **Tags**: battle-look, perf-scale

## Goal

Heavy repeated objects cost only the ones really standing in view. Today shrubs and reeds are vertex-derived: every cell runs the vertices of all their models (~350–760 per cell, most collapsed) – close shore views ran 16–22 ms (TASK-223k, TASK-224). Fences, road furniture (TASK-218a), railway gear (TASK-219c), settlement props (TASK-198) and rubble (TASK-238) need the same machinery; without a shared one every task builds its own.

## Acceptance criteria (testable)

- [ ] A `CompactedScatterLayer` (name free) extracted from `ForestFullTrees`: a cell function (compute include) + per-model lists + capacities + async count readback + `visible_instance_count`, configured by data (models, capacities, range, band). The forest full trees run on it with no visible change (screenshot pair) and no extra cost (suite row).
- [ ] Frustum rejection in the compute pass with a margin towards the sun (shadows do not pop when the camera turns); a test of the pure rejection function.
- [ ] Items placed along a polyline (cell = distance along the line, GPU_SCATTER_PATTERNS §8) supported, with one sample type in a test fixture (no real road furniture yet).
- [ ] Shrubs and the reed / lake-shore layers move to it where `cells × sum(model vertices)` says so (the count before / after in the notes); their look and hand-over unchanged (screenshot pairs `shore`, `mid`).
- [ ] `tools/perf.sh --suite`: `shore` and `in_forest` before / after; target: `shore` ≤ 16.6 ms on its own (with TASK-231 off).
- [ ] GPU_SCATTER_PATTERNS.md updated: "copy X" points at the new layer.

## Playtest (for the human)

1. Suwałki, `true`, close to a lake shore and a stream belt: reeds, shrubs and trees look as before, nothing pops while turning the camera or panning.

## Player manual

none

## Out of scope

- New object types (their own tasks).

## Implementation notes

_Filled in by the agent when done._
