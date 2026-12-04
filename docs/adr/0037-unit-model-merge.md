# ADR 0037: Unit models are merged per pivot into one uber-paint mesh (fold / detach)

- **Status**: accepted (2026-12-04, after the human's playtest of TASK-232; including its deviations from ADR 0036 decision 3: no shadow proxy, LODs composed from the parts)
- **Date**: 2026-12-03
- **Task**: TASK-232 (implements ADR 0036 decision 3)

## Context

Unit models are built from many `MeshInstance3D` parts: one per material per pivot (`MeshKits.add_to`), and one per wheel, road wheel or limb, because each of them moves. A tank was 102–114 draws (colour and shadow passes) and an infantry squad 130. On the Suwałki stress view the units cost 2383 of 3158 draws and ~6 ms of render CPU. Each part's camo material also had its own `part_origin` instance uniform, so a squad used 266 global shader-parameter slots and 600 models needed a 4× larger buffer (`rendering/limits/global_shader_variables/buffer_size`).

ADR 0036 decision 3 asked for at most 8 draws per model, rigid sub-trees merged per material, and a shadow proxy. Merging per material alone cannot get there. A tank has 7–10 materials, and its 18 wheels each need their own transform.

## Decision

1. **One paint material per model, chosen per vertex.** `unit_paint.gdshader` holds the paints of a model in one `paint` uniform array of up to 16 slots × 11 vec4 rows. The kinds are camo (the exact `camo.gdshader` logic, shared through `camo_paint.gdshaderinc`), plain PBR (a `StandardMaterial3D` the merge recognises) and skin. A vertex picks its slot through CUSTOM1.w. The camo point (the part's vertex plus its old `part_origin`) is baked into CUSTOM0, so the pattern, wear and mud lines stay where they were. Materials the merge cannot fold (other shaders, transparency, overlays, `next_pass`) stay separate parts.
2. **Fold / detach instead of a mesh per pivot.** At prototype build (`ModelParts.cached`), `ModelMerge.merge` gives every pivot with parts a bit and builds one `Merged` mesh per pivot that holds its whole subtree. The root mesh draws the whole model at rest. A pivot posed away from its built transform, or hidden, is *detached*: its own mesh shows, and its vertices collapse to a point in the ancestors' meshes (instance uniform `detached`, a bitmask of at most 24 bits; CUSTOM2.w holds each vertex's pivot bits). Pivots hidden at build time (the Stand of a deployed launcher) keep their own mesh, which is never folded. `ModelMerge.sync(model)` runs at the end of every `UnitModels.pose_*` and of the wreck pose, so the merged meshes follow the same pivots the animations already move.
3. **Spinning parts turn in the vertex shader.** Wheels (pivots named `Wheel*`) and walking legs (`LegL` / `LegR`) rotate about their pivot's Z axis by the instance uniform `spin` (x wheels, y left leg, z right leg). The pivot point is in CUSTOM2.xyz. Rolling wheels and walking soldiers cost no extra draws.
4. **No separate shadow proxy.** Each merged mesh casts its own shadow. A proxy would save no draws (it would replace the shadow draw of the same mesh). It would only save shadow triangles, and its shadow would be wrong under spin, detach and the wreck's tilted turret. LOD levels already thin the shadow pass.
5. **LODs are composed, not regenerated.** `MeshLods.surfaces` gives each part's indexed arrays and its simplification levels. The merged mesh's levels are formed by concatenating the parts' levels: level i takes each part's nearest level, thinned in `LEVEL_STEP` 1.3 steps, and a level is dropped unless it saves at least 10 %. Simplifying the merged mesh again would weld across parts and break the per-part vertex masks.
6. **Render rules.** `UnitRenderRules` adds `MAX_DRAWS` 8 (counted with the turret aimed: colour pass plus shadow pass per visible surface), `MAX_DRAWS_POSED` 32 (every pivot posed at once) and `MAX_INSTANCE_UNIFORMS` 96 slots per model. The contract test checks both for every model and faction. A merged model uses 20–70 slots (five per merged mesh), so 600 models fit Godot's default buffer and the raised `buffer_size` is reverted.

## Consequences

- A model at rest is 2 draws. A turret aimed adds its own mesh (tanks: 6). Godot's auto-instancing further merges identical models. On the stress view unit draws fall from 2383 to 169 and render CPU from 6.2 to 2.6 ms.
- MLRS models (BM-27, Homar-K) exceed 8 draws only while fully posed during a volley (18–28): every actuator, stand and pod detaches at once. This is a short animation, and the rule is measured on the aimed pose.
- Detached vertices are still run through the vertex shader. Far triangles rise by 1–10 % because the composed LOD ladder thins less than the per-part levels did. All models stay under 20 000.
- UnitView's hit flash and death fade reach merged meshes through the paint's `overlay` instance uniform, not a `material_overlay` pass: an overlay pass would draw the collapsed (detached) parts as ghosts. Separate parts keep the overlay material.
- Code that looks for a model's parts by name (`Turret/...` meshes, camo materials) must expect `Merged` meshes and the paint material. `ModelParts.merging = false` builds the separate parts for tests of the part layout and for `RENDER_UNIT_PARTS=1` renders.
- A new moving part needs only a pivot. A new spinning kind needs a spin slot in `ModelMerge.SPIN_SLOTS` and in the shader.
