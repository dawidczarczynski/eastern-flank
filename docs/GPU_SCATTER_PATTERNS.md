# GPU-placed scatter: the patterns and the traps

How the forest (TASK-189, 217, 221; ADR 0027, 0033), shrubs, grass and crops put thousands of
things on the map without CPU planning, and what to copy for **buildings, fences, road furniture,
rocks, debris** or anything else that is many, repeated and tied to the ground. Read it before
starting such a layer. Code: grep `docs/CODEMAP.md` for `CompactedScatterLayer`, `ScatterCull`,
`ScatterPolyline`, `Std430Block`, `GpuVegetationLayer`, `ForestFullTrees`, `ShrubField`,
`ForestField`, `NearHeightCache`; shaders in `assets/shaders/` (`scatter_compute`,
`scatter_polyline`, `forest_hash`, `forest_cell`, `near_height`, `vegetation_hash`,
`forest_cells.glsl`, `shrub_cells.glsl`).

## 1. The one rule

Every item is a **pure function of its grid cell** (32-bit integer hash of seed, cell, salt) plus
map textures (stand mask, lattice heights, near-surface heights). The GDScript reference
(`ForestFill.cell_tree`, `ForestField.full_trees_around`) and the shader twin give the same bits:
uint32 arithmetic only, constants checked by tests, fixed cell values in a test. No RNG, no
per-item CPU plan. That is what makes "jump 2 km, it is all there at once" true.

## 2. Pick the drawing technique by how many items are *really* there

| Situation | Technique | Example |
|---|---|---|
| Many tiny items, cheap mesh (a handful of triangles), most cells hold one | **Vertex-derived, identity instances**: one shared MultiMesh of cells, `cells` instance uniform per chunk, the vertex shader derives the item from `INSTANCE_ID` and collapses empty cells (`GpuVegetationLayer`, instant chunks) | forest impostors, the grass core (0.8 m grid, 40 m), lake reeds and reed impostors |
| Heavy mesh (hundreds of vertices), several models; or cheap items whose cells are mostly empty over a wide range, or a band of cells so wide that most are off screen | **Compute compaction** with `CompactedScatterLayer` (below) | full forest trees, near shrubs, shrub impostors, the far grass band (`GpuGrassField`, TASK-244: 2 m cells out to 120 m, tufts of 8 vertices) |
| A few hand-placed objects from map data, geometry that needs mesh building | CPU plan on `WorkerThreadPool`, justified in the task file | buildings from OSM footprints, bridges |

**The trap (TASK-221 first attempt):** in a vertex-derived scheme a cell is drawn by *every*
model's vertices and collapsed by all but one. With 15 models of ~500 vertices that is 7 300
vertices per cell, ~35 ms at 255 m on the RX 580, and it cannot be fixed by tuning. If an item has
N alternative meshes and heavy vertex counts, do not choose vertex-derived. Count
`cells x sum(model vertices)` before you pick. The same count decides for cheap items over a wide
range: the shrub impostors (4 vertices, but ~560 000 cells built around the camera, each vertex
running the whole shrub rule) cost 1.8 ms at the `shore` view until TASK-236 compacted them.
The far grass band is the same story (TASK-244): as normal 2 m tufts with the vertex-derived scheme it
cost +1.4 ms (8x the cells of the old 4 m comb, each vertex running the whole `grass_at` rule); as a
compacted layer it costs what the old comb did (mid 14.25 -> 14.13 ms).

## 3. Compute compaction (use `CompactedScatterLayer`)

`CompactedScatterLayer` (TASK-236, ADR 0036 decision 6) is the machinery; a layer only writes its
cell function and says what to draw. Users to copy: `ForestFullTrees` (15 tree models, a hand-packed
block) and `ShrubField` (near meshes and impostors from one compute shader, a block generated from
data). What the layer does and what the owner gives it:

1. **The compute shader** (`assets/shaders/*.glsl`, `#[compute]`, imported as `RDShaderFile` -
   glslang at import, so a compile error shows in tests: load it and check
   `get_spirv().compile_error_compute`) includes `scatter_compute.gdshaderinc` first: bindings 0..2
   (window, camera, frustum, sun sweep, list capacities / offsets; the counters; the output), the
   8 x 8 work group, `scatter_cell` (this thread's cell), `scatter_in_view` / `scatter_sphere_in_view`
   (§7) and `scatter_emit(list, basis, origin, custom)` (atomic append; a full list drops the item).
   The owner's block is binding 3, its textures 4.. (sampled nearest). One thread per cell of the
   window the owner picks: `window_around(camera, reach, spacing)` for a grid, a stretch of slots for
   a polyline (§8).
2. **Godot resolves no nested `#include` in a `.glsl`, and reads it as Latin-1**: the compute shader
   includes every include itself, in order (`forest_hash`, `vegetation_hash`, `near_height`,
   `shrub_rules`), and the includes guard their own nested includes and their `uniform`s with
   `#ifndef SCATTER_COMPUTE` - so one include serves the spatial shader (uniforms) and the compute
   pass (an unnamed storage block whose members have the uniforms' names). Keep shader text ASCII.
3. **The block as data**: `Std430Block` takes the fields (name, GLSL type, array length) and gives
   the std430 offsets, the bytes (`pack_material`: the values of the spatial material the rules
   were bound to, plus overrides) and the GLSL declaration; the compute shader carries that text and
   a test checks it is `glsl()` (`ShrubField.RULES_FIELDS`). A small all-vec4 block may be packed by
   hand (`ForestFullTrees._params`) with a layout test.
4. **Models**: per list a mesh, a material, a capacity and a name; one hidden MultiMesh (3D
   transform + custom data) per list, named `<prefix>_<name>`. The lists are **copied**
   (`RenderingDevice.buffer_copy`) into the MultiMesh buffers (`multimesh_get_buffer_rd_rid`; 16
   floats an instance: rows of the basis then custom). The ordinary material draws them
   (`COMPACTED_TREES` in `foliage_body.gdshaderinc` collapses an unused slot - a zero basis - before
   any work; `return` is not allowed in `vertex()`, use if/else). The transform may carry other
   data for a `world_vertex_coords` shader (the shrub impostors: quad width, height, yaw, atlas row
   and the ground's slope in the basis columns).
5. **Fixed capacity per list** = worst case in the largest range the layer can get x the model's
   share + 5 sigma (`list_capacity`, `disk_cells`). Overflow is dropped: size it for the largest
   range. Slots come from `atomicAdd`, so the order in a list changes every pass and an overflow
   drops an **unstable, random set** (it would flicker); `SHRUB_VERIFY` / `FOREST_FULL_VERIFY`
   print "over capacity" - it must stay 0. The order does not matter for motion vectors: the lists
   reach the MultiMesh buffers only by `buffer_copy`, never `multimesh_set_buffer`, so Godot 4.5
   keeps the buffers single (no previous half: the verify line prints "MultiMesh buffer x1.0") and
   both motion-vector passes read the same, world-anchored instance. Do not call
   `multimesh_set_buffer` / `set_instance_transform` on a compacted MultiMesh: that doubles the
   buffer, alternates the halves every frame, and the copy at offset 0 would hit only one of them.
6. **Draw only what is there**: the counts are read back asynchronously (`buffer_get_data_async`)
   and the draw count (`visible_instance_count`) follows them x 1.3 + 16 - applied when they
   arrive, not only at the next pass (before TASK-236 a camera that stopped after a jump kept the
   draw count of an older view and lost trees near it). After a jump (a move of half the window
   in one pass, a turn of 30 degrees; not a continuous pan, whose lag the margin covers) or a rebuild the old counts are dropped and the whole capacity is
   drawn until the counts of a pass of the new view arrive (a pass number and a generation travel
   with each readback). Without this the unused capacity still
   costs its vertices (measured: ~7.8 ms, 8.8 M triangles submitted for nothing). No synchronous
   readback, ever. The lists are zero-cleared every pass.
7. **When to run**: `RealScaleVegetation.set_view` runs every compacted pass with the frustum of the
   same frame when the camera moved or turned, and every `COMPACTED_REFRESH_FRAMES` frames while it
   stands (the drawn near heights fill in). All RD calls run in
   `RenderingServer.call_on_render_thread`; `custom_aabb` is set around the camera window.
8. **No GPU, no layer**: without a `RenderingDevice` (headless tests, the Compatibility renderer)
   `gpu()` is false and nothing is drawn; the owner keeps its fallback (the forest: impostors from
   the camera; the shrubs: their vertex-derived chunk layers). Test the reference, the blocks and
   that the shader compiles; the pass itself needs a GPU run.
9. Verify on the real GPU: `FOREST_FULL_VERIFY=1` / `SHRUB_VERIFY=1 tools/screenshot.sh --windows`
   (forwarded by `GODOT_WIN_ENV`) print what the passes do, and `tools/perf.sh --only=<row>
   --windows` with a `perf_profile.gd` row that hides the layer's nodes by prefix.
10. **Share the draws of an existing layer** (ADR 0041): every list costs a prepass, a colour pass
   and a draw per shadow cascade. Items that look like an existing layer's (the tree lines' trees
   are forest trees) go into its lists through `CompactedScatterLayer.add_source`: an extra compute
   pipeline with its own block and textures, dispatched after the main pass in the same compute
   list and appending to the same lists (`ForestFullTrees.add_source`, `TreeLineField`). Grow the
   lists by the source's own capacity bound.
11. **Never derive tens of thousands of one-quad instances in the vertex shader** (TASK-253b): the
   tree-line impostors as one MultiMesh of ~96 k vertex-derived quads cost ~1.2 ms on the RX 580
   even when every quad was dropped at once (tiny instances leave the vertex waves mostly empty,
   in every pass: prepass, colour, each cascade). Compact them in a compute pass instead; a bound
   per group of items (a piece of line) lets the pass skip whole groups with one fetch.
12. **Bound a compacted layer's nodes from setup** when it appears after loading: the layer sets
   `custom_aabb` on its first pass, and a node outside every view until then compiles its
   pipelines in the first frames of play (the suite counts them as `compiles`).
13. **Give every camera-centred layer a warm-up node** (TASK-240b): at the start distance its lists
   are empty, so its pipelines would compile at the first zoom-in (the shrubs and the lake reeds
   were the `mid` / `town` views' blocking DRAW compiles). `CompactedScatterLayer.add_warm_up` (a
   collapsed instance per list, world bounds, the list's shadow setting) or
   `CropStripMesh.warm_up_node` for a chunked band; free it in `RealScaleVegetation.end_warm_up`.
   The frame suite's `--compare` fails a warm run with any DRAW compile.

**Cast shadows with a lighter mesh** (TASK-342): a model's `shadow_mesh` draws the same list in the
shadow passes only. In a forest the shadows cost three times what the visible trees do, and a
quarter of the leaf cards gives the same shade. Bigger cards shade their own crown more: set their
size by the mean brightness of a before / after pair, not by equal leaf area.

## 4. LOD hand-over: exactly one of two draws every item

- Each item switches at **its own point of a band** around the range (`band_share`, a per-item
  phase from the hash), never at one distance: no visible wave.
- The decision is **one expression**, judged by the same quantity in both LODs (the impostor's own
  base distance), with the full LOD computing it in the compute pass and the far LOD in its vertex
  shader. Test that the two expressions are the same text.
- **The range follows the view, not a constant.** A fixed range puts the switch inside the picture
  (players saw it as items "being eaten" at the screen edge when panning). Use the distance to the
  ground along the top-corner / top-middle rays of the viewport (`RealScaleVegetation.
  far_view_distance_of`), x 1.1, clamped to [min, max], the same value for every species, and make
  the far LOD start at that same value. The cost then is the number of items really in range.
- Camera height gates the whole layer on and off with hysteresis (`LAYER_ON` / `LAYER_OFF`).
- **A middle LOD inside a compacted layer is just more lists (TASK-248).** The full forest trees
  were vertex-bound at `in_forest` (LOD0 to 250 m, every shadow cascade too): beyond
  `full_tree_lite_from_m` (50 m) the compute pass appends a tree to its species' lite list instead
  (`TreeMeshes.lite`: every other leaf card at twice the area, no twigs, a coarser trunk; ~half the
  triangles, same silhouette), judged per tree in the same band expression. One lite list per
  species (variant 0's shape, scaled to the variant's size), not per model: each list is a draw
  in every pass, and the frame suite gates draws. Measured: full trees 3.0 -> 1.6 ms, frame
  15.8 -> 14.0 ms. Near lists only need the capacity of the near disk.

## 5. Streaming rings: a layer that rescans lazily must be built wider than it draws

`ChunkManager` rescans only after the target moved a quarter of the smallest build ring. If a
layer's build ring equals its draw range, chunks inside the range are missing between scans and
anything that depends on "nearest unbuilt chunk" (a `full_reach`-style cap) jumps about while the
camera pans – the far LOD flickers. Build ring >= range / (1 - RESCAN_FRACTION), in practice 1.5x.
A compute layer has no chunks and no such problem: prefer it when the layer follows the camera.

## 6. Ground height

Items stand on the **drawn** surface: `NearHeightCache` (near mesh heights as a texture,
`near_height.gdshaderinc`), falling back to the lattice. Placement decisions (does a cell hold an
item) read the lattice only, so they never depend on which near chunks are built. Bounds /
culling use the lattice span plus a slack for the difference.

## 7. Culling, shadows, bounds

- A compacted layer is a few big draws with a `custom_aabb` around the camera window, so the
  engine's culling is coarse; the compute pass rejects what is out of the picture instead
  (`scatter_in_view`, reference `ScatterCull.in_view`): the item's bounding sphere, **swept along
  the sun's light by the length of its own shadow** (height / sin elevation), must touch the camera
  frustum, so an item off the screen whose shadow falls into it is kept and shadows do not pop when
  the camera turns. The planes are widened by half a cell (`FRUSTUM_MARGIN_CELLS`: TAA / FSR2
  jitter, a camera that moves on after the pass) - in cells, never a constant in "metres": world
  units are not metres on the real-scale map, and a 2-unit margin switched the test off there. The sun direction is taken once per build (the sun is fixed for
  a battle, ADR 0030). Layers without shadows (the shrub impostors) test the sphere alone. Measured at
  the `in_forest` view: the full trees from 8.1 to 3.3 ms.
- **Which cascade a caster goes into (TASK-241).** Godot draws a big-AABB layer (a compacted list,
  a chunk) into every cascade whose light box it touches. Include `shadow_caster.gdshaderinc`
  (`#define SHADOW_CASTER_LAYER <global>`, a rule per layer in `GraphicsQuality`
  `shadow_casters`, reference `ShadowCasterRules`) and call `shadow_caster_skipped` before the
  heavy vertex work: the item collapses in a cascade its shadow cannot reach and beyond its
  layer's reach. In the sun's (orthographic) shadow pass skip colour, normals and other
  lighting-only work, and let the fragment do the coverage only (`impostor_coverage`: one atlas
  fetch). Measured limits: a collapsed vertex still costs its invocation - with every forest
  impostor collapsed at the top of `vertex()` the vertex-derived layer still cost 0.56 ms of
  shadow pass at `in_forest`, so a vertex-derived layer's shadow cost is mostly its cell count;
  and alpha-tested cards are fill-heavy in the sharp first cascade - handing the full trees'
  shadows beyond 150 m to their impostor cards made `in_forest` 0.3 ms slower, not faster.
- Cheap tests first in any shader that derives an item (hash picks before any texture read).
- Burns / removals: a small uniform array (`MAX_BURNS`) read by both LODs and by the reference.

**Two costs that are there even when the effect is off** (TASK-365, measured on the RX 580, 2027-01-02):

- **A new `TIME` in the fragment shader of a plant material adds draws**: 20 to 110 a view, +0.3 to +1 ms, with the code behind it never reached. Feed a moving value as a global uniform instead, set only while it is needed (`tree_cutaway_grain`).
- **Each `varying float` takes an output of its own**, whatever its size. Two more in the foliage shader and one in the impostors cost ~1 ms in the forest view. Pack them into one `vec3` / `vec4` (`plant`, `picture`).

## 8. What to do for a new type

**Buildings** (few, unique geometry from map footprints): not scatter. CPU mesh per chunk is
justified; keep a far LOD as a cheap box / baked impostor with the same per-item band hand-over,
and the same range-follows-the-view rule. **Road furniture, fences, poles, rocks, debris** (many,
few models): compute compaction if a model is heavy, vertex-derived if it is a handful of
triangles. **Roads / rivers** are ribbons along polylines, not scatter: hash-placed items *along*
them (signs, poles) take their cell from distance-along-line instead of a grid, everything else in
this file still applies: `ScatterPolyline` (reference) / `scatter_polyline.gdshaderinc` (twin) give
the point and tangent of slot k of a line (vec4 x, z, distance along, 0 per vertex in the layer's
block), jittered along it and offset to a side, hashed as cell (k, line id); `cell_window` picks
the slots near the camera (the dispatch window: x first slot, z count, one row). The sample type in
`tests/fixtures/scatter_polyline_sample.glsl` (marker posts) shows a whole pass. In every case: write the GDScript reference first, test it, then the
shader; justify any CPU plan above ~20 ms in the task file (CLAUDE.md performance budget).

## 9. Checklist for a task that adds a layer

- [ ] Reference function + shader twin; constants and expressions checked by a test.
- [ ] Item count x vertices per candidate computed before choosing the technique.
- [ ] Hand-over band per item, one shared expression, range follows the view.
- [ ] Capacity worst case documented; draw count limited by async counts (compute layers:
      `CompactedScatterLayer` does it); the block declared as data and its GLSL text tested.
- [ ] No-GPU fallback and a test that does not need a GPU.
- [ ] GPU run recorded: frame cost with `tools/perf.sh --windows`, the **in-forest-like worst
      case** (camera inside the densest content), not only an overview.
- [ ] Playtest steps: pan fast at the closest zoom, watch the screen edges for switches.

## 10. Lessons that are not about speed

- **A wide single card reads as a stroke at a grazing angle (TASK-244).** A far grass clump drawn as
  ONE card 4x wider than a near one (to cover the same ground with 16x fewer instances) showed as
  long horizontal strokes ("combs") 40-120 m out, whatever tricks (tiling the blade texture
  across it, turning it to the camera) were tried. What reads right is the *same shape* at every
  distance: small crossed tufts, just sparser. Pay for the instances with compaction (only the
  tufts in view are drawn), never by stretching the item.
- **Godot does not re-import a `.glsl` when one of its includes changes**: after editing an
  include (`grass_rules.gdshaderinc`) a compute shader keeps its old compiled form (and its old
  errors) until the `.glsl` itself is touched. Edit/touch the `.glsl` (or delete its `.godot`
  import cache) before believing a compile result.
- **GLSL reserves words that Godot's shading language does not** (`patch`, ...): an include that is
  shared with a compute pass needs GLSL-safe identifiers.
- **An item that must match its stand-in needs the same tone rules, not a second shadow (TASK-317c).**
  Impostors of the battle look's dark trees came out 2.5x brighter than the full trees at the hand-over
  because a floor meant for specks (`speck_min_luma`) lifted every dark leaf. Compare the linear
  luminance of both sides of the hand-over before touching light or shadow terms.
- **Segments near a point, from the GPU (TASK-317c, `WornPaths`)**: a cell grid texture (first
  entry * 64 + count) and a list texture let the terrain, a compute pass and GDScript ask the same
  question ("how far inside a path is this point") with one fetch where there is none.
  Count what a full cell drops (`dropped`): at 7 a cell the paths ended at the cells' borders, unseen
  by any test.
- **Crossed cards show their cross from above (TASK-317c).** A lawn seen at 30 degrees and more was
  strewn with pale stars. Short grass is single blades (a triangle each, `TownPlaceMeshes._blades`)
  in the ground's own colour that sink into it for steep views.
- **Leaves mirror the sky even with `specular_disabled`** (it only drops the lights' highlights): dark
  shaded crowns turned blue-grey. `SPECULAR` of the leaves is the global `scene_leaf_specular`; full
  trees, impostors and the canopy shell must read the same one.
- **Several storeys in one instance (TASK-317d, `SceneParts.stack_mesh`)**: balconies of a column are
  one instance of a six-storey mesh; storeys above the instance's count collapse in the vertex shader,
  the storey height is instance data. Up to six times fewer instances, no per-storey plan.
- **Several kinds of a thing in one mesh (TASK-317f, `SceneCarModels`)**: when all kinds have the same
  topology (lofted cars), the mesh holds only vertex numbers and a small float texture holds the
  position and normal of every vertex per kind; the instance data picks the row. Six car types are one
  MultiMesh, one material and one draw per tile.
- **An untaken uniform branch is not free in a heavy vertex shader (TASK-317c).** The battle look's ground
  colours behind `if (scene_ground_tone.w > 0.5)` cost the old HIGH 0.3 ms in a crop field (12.84 against
  12.55 ms, two runs each), and nothing measurable in the terrain and grass shaders. Compile a
  variant with a define for the other level (`SceneGround.shader_of`).
- **A second 3D picture (mirror, minimap) redraws every compacted layer (TASK-317e, `WaterMirror`, off
  as shipped).** Three traps. Its lists are culled for the main camera: a mirror also shows trees above
  the picture's top edge, so widen the planes (`ScatterCull.with_mirror`; a tenth of the mirrored
  pixels was missing). Each camera draws its own shadow cascades: a light on a visual layer the second
  camera lacks draws none (two thirds of the cost). And every draw binds samplers: the D3D12 heap of a
  frame has 2048 at most, and running over loses the device (table in ADR 0052). Let such a camera see
  a layer of its own that nodes join, never "everything but".
- **Far reeds are a shoulder, not a heap (TASK-317e)**: an impostor card with a round top reads as a
  lily pad from 500 m. A flat top (`reed_impostor_shoulder`), shading over the height and the belt's
  own colour make it a belt.
