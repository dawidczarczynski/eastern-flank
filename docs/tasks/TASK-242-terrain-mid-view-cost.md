# TASK-242: Terrain cost at the `mid` view – lake bed, coarser far texels, every chunk baked

- **Status**: idea
- **Layers**: presentation (`TerrainMacro`, `terrain.gdshader`, water / lake-bed shading)
- **Depends on**: TASK-235
- **Sections**: ADR 0036 (decision 5); ADR 0038 (terrain macro bake)
- **Model**: opus
- **Tags**: battle-look, perf-scale

## Goal

Finish TASK-235's target of ≥ 1 ms terrain saving at `mid` (not met: terrain row 2.55 -> 2.48 ms, human accepted the same pattern for TASK-234 on 2026-12-03). TASK-235 measured why: at `mid` the ground beyond the 450–600 m band is a small part of the screen; most of the cost is near ground and the lake bed seen through transparent water, both on the full material. Only 32 of 63 Suwałki chunks fit the 128 MB budget at 2 m per texel.

## Ideas to refine (measured in TASK-235, see its notes)

- The lake bed under deep water reads the macro texture (or a cheaper bed material) – not tried yet.
- Coarser texels for the farthest chunks (e.g. 4–8 m) so every chunk gets a bake within the budget.
- A closer band (300–400 m) gave only −0.19 ms more and risked softness in motion – probably not worth it.
- Cheaper near material where sub-pixel detail is lost (per-pixel LOD of anti-tiling / crop rows by screen-space derivative).

## Acceptance criteria (testable)

_To be written by /refine-task._

## Implementation notes

_Filled in by the agent when done._
