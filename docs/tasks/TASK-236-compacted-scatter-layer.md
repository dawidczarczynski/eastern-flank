# TASK-236: One reusable compute-compacted scatter layer – shrubs and reeds move onto it, ready for fences, road furniture and rubble

- **Status**: to playtest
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
- [ ] Shrubs and the reed / lake-shore layers move to it where `cells × sum(model vertices)` says so (the count before / after in the notes); their look and hand-over unchanged (screenshot pairs `shore`, `mid`). Outcome: near shrubs and shrub impostors moved; the lake reeds and reed impostors stay vertex-derived – 12 / 4 vertices per cell and most cells hold a stem, so the count says compaction would add a pass to save ~1 ms at most (they cost 0.9–1.0 ms at `shore`).
- [ ] `tools/perf.sh --suite`: `shore` and `in_forest` before / after; target: `shore` ≤ 16.6 ms on its own (with TASK-231 off).
- [ ] GPU_SCATTER_PATTERNS.md updated: "copy X" points at the new layer.

## Playtest (for the human)

1. Suwałki, `true`, close to a lake shore and a stream belt: reeds, shrubs and trees look as before, nothing pops while turning the camera or panning.

## Player manual

none

## Out of scope

- New object types (their own tasks).

## Implementation notes

**What exists**
- `CompactedScatterLayer` (src/presentation/compacted_scatter_layer.gd) owns the compute machinery that used to live inside ForestFullTrees: pipeline (compiled at setup on the render thread, not on the first dispatch), params/counts/output buffers, per-list `buffer_copy` into hidden MultiMeshes named `<prefix>_<name>`, async count readback that sets `visible_instance_count` when the counts arrive, `free_all` releasing RIDs on the render thread. Common block in `assets/shaders/scatter_compute.gdshaderinc` (bindings 0..2, `scatter_cell`, `scatter_in_view`, `scatter_emit`, `scatter_upright`); the owner's block is binding 3, textures 4..
- `ScatterCull`: frustum planes (with a headless fallback from fov/near/far), sun sweep `-sun / max(sun.y, 0.05)` per metre of height, `in_view` = the GDScript twin of `scatter_sphere_in_view` (the bounding sphere swept along the light by its shadow length must touch every plane). Tested, including a shadow-only case.
- `ScatterPolyline` + `scatter_polyline.gdshaderinc`: slot k of a line (jitter along, side offset, hashed as cell (k, line id)), `cell_window` for the dispatch. Sample type only as a test fixture: `tests/fixtures/scatter_polyline_sample.glsl` (marker posts), compiled in a test.
- `Std430Block`: field list -> std430 offsets, GLSL text and bytes from the spatial material. `ShrubField.RULES_FIELDS` is the shrub rules block; a test checks `shrub_cells.glsl` carries exactly `rules_block().glsl("ShrubRules", 3)`.
- `ForestFullTrees` rewritten on the layer (own block at binding 3); it now also does the frustum/shadow rejection.
- Shrubs: `assets/shaders/shrub_cells.glsl` runs the shrub rules (same includes as the spatial shaders, guarded with `#ifndef SCATTER_COMPUTE`) in two passes - near meshes (12 lists: kind x variant, shadows on, frustum + sun sweep) and impostors (1 list, shadows off, sphere test, data in the basis columns for `shrub_impostor_compacted.gdshader`). The vertex-derived chunk layers stay as the no-GPU fallback. `SHRUB_VERIFY=1` prints the pass counts.
- Dispatch: `RealScaleVegetation.set_view` runs all compacted passes with the same frame's frustum when the camera moved/turned, else every 15 frames.

**Vertex counts (cells x sum of model vertices)**
- Shrub near before: 256 cells per 36 m chunk, each cell 353-1290 vertices (undergrowth 150, shrub 203, spruce 405, alder 532 source meshes), ~16-20 chunks drawn -> ~1.6-5.9 M vertex invocations per pass plus shadow passes. After: ~1 200 compute threads, 0-20 drawn instances near the shore view.
- Shrub impostors before: 4 vertices x 13 689 cells per 289 m chunk x ~40 chunks = ~2.2 M heavy vertex invocations (each runs the whole shrub rule). After: one dispatch over ~270 k cells, ~950-1 300 instances drawn. Capacities: near 14 640, impostors 65 081.
- Lake reeds (2116 cells x 12 vertices per 36 m chunk) and reed impostors (1369 x 4 per 144 m chunk) stay vertex-derived: the "handful of triangles, most cells hold one" class, ~1 ms at the shore view. See deviations.

**Perf suite (RX 580, 1920x1061, HIGH, `tools/perf.sh --windows`, avg ms)**

| view | before FSR2 | after FSR2 (2 runs) | after review fixes FSR2 | after MSAA4 |
|---|---|---|---|---|
| default overview | 6.39 | 6.28 / 6.34 | 6.39 | 9.45 |
| suwalki overview | 7.71 | 7.64 / 7.66 | 7.79 | 12.35 |
| mid | 18.44 | 13.49 / 13.57 | 13.73 | 17.15 |
| shore | 17.34 | 13.41 / 13.35 | 13.57 | 17.11 |
| in_forest | 18.39 | 17.22 / 17.40 | 17.74 | 19.94 |
| stress | 18.42 | 15.47 / 15.47 | 15.54 | 21.83 |

**Shore target as written (<= 16.6 ms with TASK-231 off, i.e. MSAA4, the pre-TASK-231 default) is not met: 17.11 ms.** With the default FSR2 it is 13.4 ms (was 17.34). No MSAA4 "before" run was made, so the MSAA4 gain is not measured (see the MSAA4 shore breakdown below for what remains). Triangles: mid 6583 k -> 3098 k, shore 5975 k -> 3101 k, stress 4542 k -> 3605 k, in_forest 5927 k -> 6201 k (more trees really drawn, see the bug below). Breakdown at the shore view: shrubs 4.38 ms (3.1 M tris) before -> near meshes ~0, impostors 1.82 ms after near-only compaction (impostors since compacted too); reeds 0.86-1.01 ms. in_forest: full trees 8.09 -> 3.31 ms from the frustum rejection.
Pan probe (`SCREENSHOT_PAN='180;0.15'`, 400 frames, suwalki): before avg 17.66 / max 235 ms, 15 spikes > 25 ms; after avg 14.01 / max 49.7 ms, 3 spikes > 25 ms; after the review fixes avg 13.90 / max 41.7 ms, 3 spikes > 25 ms (an earlier after-run had a ~650 ms first-dispatch hitch from the compute pipeline compile; fixed by compiling at setup).

**Screenshot compare (frozen, .screenshots/t236_before vs t236_after, tile_compare)**
- Noise floor (same code twice): shore 4.33 % / 9 tiles, turn pair 5.41 % / 12 tiles.
- After vs before: mid 1.53 % ok, stream 1.59 % ok, shore 4.48 % / 19 tiles, turn 4.85 % / 11 tiles (both at the noise level: reed wind / FSR2 history; read visually, no missing or extra shrubs).
- in_forest and at_8.08 differ ~31-33 %: a pre-existing bug, not a regression. The full-tree draw count followed the counts only on the next pass, so after a camera jump-and-stop it kept an older view's count and dropped trees (the before shots differ 21.8 % from each other). Counts are now applied when they arrive; the after shots show the full forest.

**Review fixes**
- Stale draw counts after a jump: the readback carries its pass number and the layer's generation; a move of half the window in one pass or a turn of 30 degrees drops the old counts and draws the whole capacity until a pass of the new view reports (test). First tried with a tenth of the window: every pass of a fast pan then counted as a jump for the small near-shrub window, which drew its whole capacity (pan avg 17.2 ms) - a continuous pan is not a jump.
- `free_all` bumps the generation (queued passes and late readbacks of the old layer are ignored) and frees the nodes (which own the MultiMesh buffers the passes copy into) only after the render thread released the layer.
- Frustum margin: half a cell (`FRUSTUM_MARGIN_CELLS`), not a constant: a first try with 2 "metres" was 2 world units, which on the real-scale map switched the rejection off (in_forest 22.4 ms, 11.2 M triangles).
- Mid-move captures (`SCREENSHOT_SHOTS=pan:shore,pan:in_forest,pan:mid`, FSR2, before vs after, .screenshots/t236_mv/): in_forest 0.20 % mean difference (the compacted trees dominate); shore 3.2 % / mid 2.5 % mean, reed wind and cloud phase (not frozen in pan shots); read visually, no smear or ghost trails on shrubs or trees.

**Deviations**
- Lake reeds and reed impostors not moved: by the task's own `cells x sum(vertices)` rule they are cheap vertex-derived items (12 / 4 vertices, most cells hold one); compacting them would add a pass for ~1 ms. Their technique row in GPU_SCATTER_PATTERNS §2 says so.
- The polyline type exists only as a fixture, as asked; no in-game polyline layer.
- TASK-241: shrub shadows are now one MultiMesh flag per layer (`ShrubsNear_*` cast, `ShrubImpostors_*` do not), so limiting them later is a per-list cast-shadow setting or a smaller sun sweep for those lists.
- Motion vectors (FSR2): slots come from `atomicAdd`, so the order of a list changes every pass. Checked against the Godot 4.5.1 source (`mesh_storage.cpp`): a MultiMesh gets a previous half (double buffer, halves alternating per frame) only through `multimesh_set_buffer` / `instance_set_transform`; written only via `multimesh_get_buffer_rd_rid` + `buffer_copy` it stays single and the previous offset equals the current one, so both motion-vector passes read the same world-anchored instance and the vector is the camera's - correct whatever the order. The verify line prints the buffer size (x1.0 = single). ForestFullTrees did exactly this before the task (same atomic append and copy at offset 0), so nothing changed for the trees.
- Overflow of a list drops an unstable set of items (atomic order); capacities are worst case + 5 sigma and verify prints "over capacity" (0 in all runs). No stable priority: it would need a prefix sum pass, not worth it while overflow does not happen.
- The compute pass vs the GDScript / spatial-shader reference is checked by hand only (`SHRUB_VERIFY=1` counts and the frozen screenshot pairs); the automated tests cover the shared expressions, the block layout and that the passes compile, not the pass output (no GPU in the headless tests).

**Playtest**
1. Suwalki battle, zoom to the closest level by the lake shore: shrubs and reeds around the water look as before; pan fast and turn - no shrubs popping at the screen edges, no shadows of off-screen shrubs/trees appearing as you turn.
2. Jump the camera (minimap click) into a forest and stop: all near full trees are there at once (before, some were missing until the camera moved again).
3. Zoom out through the shrub impostor range: the near/impostor hand-over is the same per-item band, no wave.
4. Watch the FPS overlay while panning at the closest zoom: no hitch on the first pan after loading.
