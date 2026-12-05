# TASK-251: Crop and grass volume at 40–150 m (cheap mid-range LOD)

- **Status**: idea
- **Layers**: presentation (`GpuVegetationLayer` mid band or terrain shader parallax / row shadowing)
- **Depends on**: TASK-249, TASK-250c
- **Sections**: look targets per camera height docs/design/look_references.md (human references 2026-12-05); docs/GPU_SCATTER_PATTERNS.md (read first), ADR 0033; code: `CropPlantField`, `GpuGrassField`, `GrassFar`
- **Model**: opus
- **Tags**: battle-look

## Goal

Human playtest 2026-12-05: crops and grass must look natural from every camera height. Between the near plant ring (~40 m) and the distance where texture alone reads well (~150 m), crops and tall grass look flat: no height, no row shadow, no silhouette against the sky at low camera angles.

## Direction (to refine after TASK-250c)

Decide by measurement which is enough:

- **(a) Terrain-only:** row self-shadowing / parallax occlusion in the crop material of TASK-250c, which may cover 40–150 m with zero geometry.
- **(b) Mid band of geometry:** coarse cards (1 card per 2–3 m cell, about 1/9 of the near density), compacted on the GPU like `GrassFar`, with the TASK-249 hand-over at both ends.

The frame budget is tight (`in_forest` is already over 16.6 ms, TASK-248): (b) only on HIGH, with a measured cost ≤ 0.4 ms.

## Acceptance criteria (draft)

- [ ] Measured comparison of (a) and (b) in Implementation notes (shots at 10, 40, 100 and 200 m camera height, frame suite rows).
- [ ] The chosen option: no visible band edge, frame suite gate passes.
