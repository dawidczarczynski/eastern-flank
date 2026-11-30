# TASK-234: Baked far sun shadow – cascades only near the camera, relief, forest and towns shadowed from a baked sun-visibility map beyond

- **Status**: blocked
- **Layers**: presentation (`GraphicsQuality` shadow settings, a new sun-visibility baker on the GPU, terrain / canopy / impostor / building shaders)
- **Depends on**: TASK-230
- **Sections**: ADR 0036 (decision 4); ADR 0030 (real-scale shadows, option B measured); docs/GPU_SCATTER_PATTERNS.md
- **Model**: opus (GPU bake, hand-over band between real and baked shadow, ADR amendment)
- **Tags**: battle-look, perf-scale

## Goal

Shadows as rich as today at every zoom for far less: on 2026-11-30 the `mid` view spent 4.2 ms on sun shadows, drawing 3 M triangles into four cascades that reach 14 km. Every future town, railway and roadside object would add to that.

## Acceptance criteria (testable)

- [ ] The sun is fixed for a battle (ADR 0030 §5), so a sun-visibility map (R8, ~4 m real per texel near the map, coarser in the ring) is baked once per battle on the GPU (compute, no CPU per-texel loop) from the drawn heights, the forest stand mask with canopy height and, when TASK-195 exists, building heights; ray-march along the sun direction; bake time recorded (budget ≤ 1 s for Suwałki behind the loading screen).
- [ ] Terrain, canopy shell, impostors (and later buildings) sample it beyond a hand-over band; the real cascades cover only the near range (`shadow_max_distance_true_m` data, start value 1500 m, 3 splits). In the band the two blend by distance (per-pixel, no visible line); a test checks both shaders use the same band expression.
- [ ] GDScript reference of the bake for one small fixture (a ridge and a forest edge) matches the shader result within 1 texel (tested via the reference; the compute itself checked on the GPU).
- [ ] No GPU (headless / Compatibility): the real cascades keep today's range, nothing else changes.
- [ ] `tools/perf.sh --suite`: shadow cost at `mid` and `overview` before / after; target ≥ 1.5 ms saved at `mid`.
- [ ] Screenshots `overview`, `mid`, a hill with lee slope, a forest edge at 1 / 3 km: shadows read the same (before / after pairs in the notes).
- [ ] ADR 0030 gets an amendment (option B became the far shadow).

## Playtest (for the human)

1. Suwałki, `true`: zoom from the closest level to the widest over a forest edge and a hill – shadows never jump, no line where they change from real to baked.
2. Rotate the camera: far shadows stay put (they belong to the sun, not the camera).

## Player manual

none

## Out of scope

- A moving sun / time of day (would need a rebake; record the cost only).

## Implementation notes

_Filled in by the agent when done._
