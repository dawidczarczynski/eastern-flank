# TASK-252: Tall meadow grass up close – dense, mixed, seed heads, light through blades

- **Status**: idea
- **Layers**: presentation (`grass_gpu.gdshader`, `GrassTexture`, `GrassMesh`, `GrassRules` kinds / heights, `LookPreset`)
- **Depends on**: TASK-217b (soft: TASK-249)
- **Sections**: look targets per camera height docs/design/look_references.md (human references 2026-12-05); TASK-217b / TASK-244 notes; code: `GpuGrassField`, `GrassRules`, `GrassTexture`, `GrassMesh`, `Wind`
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

The human gave a reference shot (2026-12-05) of a modern military game: tanks and helicopters standing in an unmown meadow, camera at ground level. Our near grass is far from it. In the reference:

- the grass is **knee to hip high (0.6–1.2 m)** and dense enough to hide a tank's road wheels;
- it **mixes** fresh green and dry straw-coloured blades;
- it has **seed heads / panicles** standing above the blades;
- light **passes through** the blades (backlit translucency);
- the base is darker (occlusion);
- the tops wave in the wind.

From a distance the same meadow reads as a soft, slightly uneven ochre-green surface with no visible cards.

## Direction (to refine)

- **New "tall meadow" kind** (unmown grassland, fallow, field margins) with real heights from data. The current lawn / tall / straw kinds stay for mown or grazed grass.
- **Better textures:**
  - blade card texture with many thin blades and seed heads;
  - 2–3 variants per kind;
  - per-clump hue / dryness mix.
- **Lighting:**
  - normals bent towards up (no per-card shading seams);
  - subsurface / back-light term;
  - base AO by height;
  - sheen in the wind.
- **Units in grass:** models partly hidden (as in the reference), with no rule change. Check line-of-sight readability with the human.
- **Budget:** density vs. cost measured on the RX 580; the frame suite gate applies.

## Acceptance criteria (draft)

- [ ] Tall meadow kind with height range in data, assigned by habitat rules (test of the reference).
- [ ] Frame suite gate passes; cost in Implementation notes.

## Playtest (for the human)

1. Camera at 2–5 m in a fallow meadow next to a tank: compare with the reference shot.
2. Pull up to 100 m: the meadow reads as a soft uneven surface, no cards visible.
