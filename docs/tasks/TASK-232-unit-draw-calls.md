# TASK-232: Unit models in a few draws – merged static parts, shadow proxy, far group LOD

- **Status**: ready
- **Layers**: presentation (`ModelParts.cached`, `MeshLods`, `UnitView`, `UnitRenderRules`, models contract test)
- **Depends on**: TASK-230
- **Sections**: ADR 0036 (decision 3); ADR 0023 §4 (unit render rules); ADR 0010 (model budgets)
- **Model**: opus (keeps every model's animation and look, touches the shared model pipeline)
- **Tags**: battle-look, perf-scale

## Goal

Many more units on the map – company groups of 3–4 models (TASK-136) and larger battles – without the CPU drowning in draw calls. On 2026-11-30 the `mid` view drew 728 of its 1711 draw calls for units (620 of them in the shadow pass) for only 77 k triangles and 0.15 ms of GPU.

## Acceptance criteria (testable)

- [ ] When a prototype is built (`ModelParts.cached`) every rigid sub-tree that never moves relative to its parent is merged into one mesh per material (vertex colours / camo masks kept); only articulated parts stay separate nodes (turret, gun, wheels / track groups, rotor, launcher). The LODs (`MeshLods`) are generated from the merged meshes.
- [ ] Each model also gets one shadow proxy (merged, its coarsest LOD, `SHADOWS_ONLY`); the visible parts do not cast. A turret turn still moves the shadow (the proxy is split at the turret if needed).
- [ ] `UnitRenderRules` gains `max_draws` (visible + shadow): ≤ 8 per model; the contract test (`test_unit_model_contract.gd`) fails a model that breaks it and prints the count for every model.
- [ ] Unit renders (`tools/render_unit.sh`) before / after per model in the notes: no visible difference (silhouette compare where available).
- [ ] Stress view (TASK-230): draws of units at least 70 % fewer, render-CPU ms recorded before / after.
- [ ] Shader instance uniforms per model counted and printed by `UnitRenderRules`: today every part carries camo's `part_origin` / `wear_seed` / `burnt`, and ~190 models overflowed Godot's default global instance-uniform buffer (65 536; found by TASK-230's stress view, which raised `rendering/limits/global_shader_variables/buffer_size` to 262 144 as a stop-gap). After the merge a battle of 600 models fits the default buffer, or the notes say why the raised one stays.
- [ ] Death playback, wrecks (`WreckView` reuses the body), selection and muzzle positions still work (existing tests green, `tools/screenshot.sh` result states checked).

## Playtest (for the human)

1. Arena (`tools/run.sh --scene=arena`): place every unit type, drive, turn turrets, fire, destroy – everything moves as before, shadows follow the turret.
2. A battle zoomed in on a group: models look exactly as before.

## Player manual

none

## Out of scope

- Many identical units as one MultiMesh (a later step if the stress view still needs it).
- Wreck smoke and lights (TASK-233).

## Implementation notes

_Filled in by the agent when done._
