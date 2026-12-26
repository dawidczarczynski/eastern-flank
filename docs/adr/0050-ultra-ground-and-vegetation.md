# ADR 0050: Ground and vegetation of the ULTRA level

- **Status**: accepted (2026-12-26, decided during TASK-317c; the human delegated the choices)
- **Date**: 2026-12-26
- **Task**: TASK-317c. Extends ADR 0049, 0048, 0041 and 0030.

## Context

Next to the reference stills the ULTRA picture of TASK-317b had ground that was too bright, yellow and even, trees that were smooth and too few, and no trace of people between the blocks. HIGH may change neither in picture nor in cost.

## Decision

1. **One tone function over finished ground colours** (`scene_ground.gdshaderinc`, global uniforms, off by default) instead of new textures or new layer tints. Terrain, baked far terrain, land to the horizon, verges, grass, crops and canopy all pass through it, so there is no seam between near and far. The baked macro textures stay HIGH's; the tone is applied when they are read.
2. **All values are one resource**, `SceneLook`. HIGH never loads it. `MoodAir.prepare` / `release` switch it with the mood.
3. **Trees stay procedural in form, photographed in leaf.** Ready-made models were measured by their published size: the Poly Haven pine and fir have 17.4 and 7.9 million triangles as sources, so only their twig pictures are used, together with ambientCG leaf sets. A tree is at most 1400 triangles.
4. **Extra greenery is a second planting table**, not a second rule: map data (parks, forest, tree rows) stays the base, and the tests that keep plants off buildings, streets and paving hold for both.
5. **Worn paths are planned once on a worker** (buildings and roads are CPU geometry) and handed to the GPU as a grid and a list; every per-pixel and per-tuft question is answered there. This is not a per-chunk plan.
6. **Lawn grass is a source of the town plants' compute pass**, not a new layer. It is single blades in the ground's colour: crossed cards showed as stars from above.
7. **Leaves mirror less sky on ULTRA** (`scene_leaf_specular`, one global for full trees, impostors and the canopy shell), because the reflection turned shaded crowns blue.

## Consequences

- The impostor atlas of ULTRA has its own version number, to be raised by hand with every change of meshes or cards.
- `scene_ground_tone.w` is one uniform branch for HIGH: not measurable in the terrain and grass shaders, but 0.3 ms in the standing crops' vertex shader, so ULTRA compiles its own variant of those (`SceneGround.shader_of`).
- Moving a part to HIGH later means giving HIGH its own `SceneLook` values, no new shader.
