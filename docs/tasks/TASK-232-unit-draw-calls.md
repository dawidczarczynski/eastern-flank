# TASK-232: Unit models in a few draws – merged static parts, shadow proxy, far group LOD

- **Status**: to playtest
- **Layers**: presentation (`ModelParts.cached`, `MeshLods`, `UnitView`, `UnitRenderRules`, models contract test)
- **Depends on**: TASK-230
- **Sections**: ADR 0036 (decision 3); ADR 0023 §4 (unit render rules); ADR 0010 (model budgets)
- **Model**: opus (keeps every model's animation and look, touches the shared model pipeline)
- **Tags**: battle-look, perf-scale

## Goal

Many more units on the map – company groups of 3–4 models (TASK-136) and larger battles – without the CPU drowning in draw calls. On 2026-11-30 the `mid` view drew 728 of its 1711 draw calls for units (620 of them in the shadow pass) for only 77 k triangles and 0.15 ms of GPU.

## Acceptance criteria (testable)

- [x] When a prototype is built (`ModelParts.cached`) every rigid sub-tree that never moves relative to its parent is merged into one mesh per material (vertex colours / camo masks kept); only articulated parts stay separate nodes (turret, gun, wheels / track groups, rotor, launcher). The LODs (`MeshLods`) are generated from the merged meshes. **Deviated (ADR 0037):** merged per pivot into one mesh with one uber paint material (paint slot per vertex) instead of one mesh per material, and every pivot's mesh holds its subtree (fold / detach); wheels and legs spin in the shader instead of staying separate nodes. The merged LODs are composed from the parts' `MeshLods` levels, not regenerated on the merged mesh: a new simplification would weld across parts and break the per-part vertex masks (far triangles +1–10 %, all under 20 000).
- [ ] ~~Each model also gets one shadow proxy (merged, its coarsest LOD, `SHADOWS_ONLY`); the visible parts do not cast. A turret turn still moves the shadow (the proxy is split at the turret if needed).~~ **Deviated (ADR 0037, decision 4):** no proxy; each merged mesh casts its own shadow. A proxy would only replace that shadow draw (no draws saved), and its shadow would be wrong under wheel spin, detach and the wreck's tilted turret. The shadow still turns with the turret (the turret's own mesh casts it).
- [x] `UnitRenderRules` gains `max_draws` (visible + shadow): ≤ 8 per model; the contract test (`test_unit_model_contract.gd`) fails a model that breaks it and prints the count for every model. (`MAX_DRAWS` 8 with the turret aimed; `MAX_DRAWS_POSED` 32 with every pivot posed at once.)
- [x] Unit renders (`tools/render_unit.sh`) before / after per model in the notes: no visible difference (silhouette compare where available).
- [x] Stress view (TASK-230): draws of units at least 70 % fewer, render-CPU ms recorded before / after.
- [x] Shader instance uniforms per model counted and printed by `UnitRenderRules`: today every part carries camo's `part_origin` / `wear_seed` / `burnt`, and ~190 models overflowed Godot's default global instance-uniform buffer (65 536; found by TASK-230's stress view, which raised `rendering/limits/global_shader_variables/buffer_size` to 262 144 as a stop-gap). After the merge a battle of 600 models fits the default buffer, or the notes say why the raised one stays.
- [x] Death playback, wrecks (`WreckView` reuses the body), selection and muzzle positions still work (existing tests green, `tools/screenshot.sh` result states checked).

## Playtest (for the human)

1. Arena (`tools/run.sh --scene=arena`): place every unit type, drive, turn turrets, fire, destroy – everything moves as before, shadows follow the turret.
2. A battle zoomed in on a group: models look exactly as before.

## Player manual

none

## Out of scope

- Many identical units as one MultiMesh (a later step if the stress view still needs it).
- Wreck smoke and lights (TASK-233).

## Implementation notes

Design: ADR 0037. `ModelMerge` (src/presentation/models/parts/model_merge.gd) folds every rigid part of a pivot's subtree into one `Merged` mesh with the uber paint shader `assets/shaders/unit_paint.gdshader` (camo / plain / skin slots per vertex, camo logic shared with `camo.gdshader` through `camo_paint.gdshaderinc`). Posed or hidden pivots detach (their own mesh shows, their vertices collapse in the ancestors); wheels and walking legs spin in the vertex shader. Every `UnitModels.pose_*` and the wreck pose end with `ModelMerge.sync`. `UnitRenderRules` gained `MAX_DRAWS` 8 and `MAX_INSTANCE_UNIFORMS` 96, both checked per model and faction in `test_unit_model_contract.gd`.

Draws per model (colour + shadow passes, from the contract test; "parts" = the old build):

| Model | Parts (before) | Rest | Turret aimed | All pivots posed |
|---|---|---|---|---|
| Tanks / SPGs (M1A2, T-72B3, K9, 2S19, ...) | 102–114 | 2 | 6 | 8 |
| Infantry squads | 130 | 2 | 2 | 12 (all soldiers walking) |
| Homar-K | 90 | 2 | 2 | 18 (volley) |
| BM-27 | 92 | 2 | 2 | 28 (volley) |

Instance uniforms (global shader-parameter slots) per model: squads 266 -> 40, tanks 72–81 -> 20, Homar-K 75 -> 45, BM-27 87 -> 70 (five per merged mesh: wear_seed, burnt, spin, detached, overlay). 600 × 70 = 42 k fits the default buffer of 65 536, so `rendering/limits/global_shader_variables/buffer_size` was removed from project.godot. The stress screenshot logs no "Too many instances using shader instance variables".

Stress view breakdown (`tools/perf.sh --only=units,unit`, Suwałki stress, focus 20,22,30,1.2): unit draws 2383 -> 169 (-93 %), unit shadow draws 1892 -> 74, units cost 4.08 -> 3.36 ms, total draws 3158 -> 944, render CPU 6.17 -> 2.63 ms.

Suite (`tools/perf.sh --suite`, RX 580, HIGH/fsr2_quality), before (9aa8589) -> after:

| View | avg ms | draws | CPU ms |
|---|---|---|---|
| default_battle overview | 7.58 -> 7.36 | 1335 -> 368 | – -> 1.06 |
| suwalki overview | 10.15 -> 9.95 | 1410 -> 571 | – -> 1.54 |
| suwalki mid | 19.58 -> 19.46 | 1711 -> 1007 | 3.09 -> 2.61 |
| suwalki shore | 18.56 -> 18.44 | 1665 -> 976 | – -> 2.51 |
| suwalki in_forest | 17.81 -> 17.78 | 927 -> 927 | – -> 2.35 |
| suwalki stress | 20.80 (max 21.61) -> 20.64 (max 21.77) | 3158 -> 944 | 6.19 -> 2.86 |

Look: every model was rendered before (parts, `RENDER_UNIT_PARTS=1`) and after (merged) with `tools/render_unit.sh` into `.screenshots/units/before_232/` and `after_232/`. Vehicles differ by < 0.04/255 on average and < 0.07 % of the pixels by more than 8 levels. The squads were compared by eye because their framing differs slightly (the merged AABB is exact, the old per-part AABBs were larger).

Review fixes:
- Hit flash / death fade: UnitView no longer puts its overlay material on merged meshes (an overlay pass ignored the `detached` collapse, so posed turrets, launchers and walking soldiers flashed a ghost of their rest pose, and cost extra draws). The merged meshes get the paint shader's `overlay` instance uniform (linear colour + share), blended like the unshaded alpha overlay: albedo, specular and rim scaled by 1 − a, emission = colour × a. Separate parts keep the overlay material. Tested in `test_model_merge.gd`.
- `ModelMerge.sync` caches the live copy's pivot, mesh and spin nodes on its first call (`META_LIVE`, rebuilt for a duplicate) and sets `detached` / `spin` only when they change. Measured headless, µs per call: M1A2 10.2 at rest, 14.9 with the wheels turning; squad 29.6 at rest (91 with `pose_infantry` walking, pose included); Homar-K 18.4 / 21.8. No per-frame dirty flag: the pose calls of one animating unit come from one place per frame, and a deferred sync would leave the pose and the meshes out of step within the frame.
- `MAX_DRAWS_POSED` 32 (every pivot posed at once; contract key `draws_posed`). Merged-path tests in `tests/unit/test_model_merge.gd`: anchors and muzzles equal to the parts build (tank, squad, MLRS, at rest and posed), recoil and launcher detach and fold back, Kneel / Stand toggle, `set_fabric` reaching the paint rows, the fallbacks beyond MAX_SLOTS paints / MAX_BITS pivots, merged LOD levels, hit flash and death fade.
- `ModelParts.clear_mesh_cache` also clears `MeshLods`' per-part surfaces. `ModelMerge` keeps its paint materials as weak references, pruned in `clear_cache` / `refresh`.

Deviations:
- No separate SHADOWS_ONLY proxy: each merged mesh casts its own shadow. A proxy would save no draws, and its shadow would be wrong under wheel spin, detach and the wreck's tilted turret (ADR 0037, decision 4).
- LODs are composed from the parts' `MeshLods` levels instead of regenerated on the merged mesh: a new simplification would weld across parts and break the vertex masks. Far triangles rose 1–10 % (e.g. M1A2 12 012 -> 12 252, pl_mech 10 366 -> 11 350), and all stay under 20 000. Unit triangles on the stress view are 1074 k -> 1186 k.
- `MAX_DRAWS` is checked on the aimed pose. MLRS models exceed 8 only while fully posed during a volley, and walking squads reach 12.
- The squads' "before" renders were made from the parts build of the current code (`RENDER_UNIT_PARTS=1`) because the first set was overwritten. That code is the old pipeline plus the camo include refactor, which renders identically on the vehicles.
- Tools changed with the pipeline: `tools/render_unit.gd` / `.sh` (`draws=` stat, `RENDER_UNIT_PARTS`, stats counted on the parts) and `tools/compare_silhouette.gd` (merging off). Tests that inspect the part layout (`test_unit_models`, `test_soldier_anatomy`, `test_tank_models`, `test_mlrs_models`, `test_locomotion`) build with `ModelParts.merging = false`.
