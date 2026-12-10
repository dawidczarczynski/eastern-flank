# ADR 0041: Tree lines are a GPU layer that feeds the forest's full-tree lists

- **Status**: accepted
- **Date**: 2026-12-10
- **Task**: TASK-253b (tree lines, hedgerows and far shrub specks; `true` preset only)

## Context

On the `true` preset the fields of the Suwałki map were framed by thin, sparse rows of CPU-planned trees: the hedge-balk trees of `ScatterPlanner._plan_parcel_hedges` and the OSM rows and roadside lines of `TreeFeatures`, uploaded per chunk as MultiMesh data. The look references (docs/design/look_references.md §3–5) ask for dense continuous tree lines with an uneven top and bushes beneath, and the far shrubs read as black dots. CLAUDE.md requires repeated vegetation to be hash-placed on the GPU, and the frame suite allows at most +6 draws at view `mid` – a new MultiMesh list costs a depth prepass, a colour pass and one draw per shadow cascade.

## Decision

- **Map data on the CPU, trees on the GPU.** `TreeLines.build` (once per map, `true` only) cuts the hedge balks (`ParcelMap.hedge_lines`), the OSM rows (`TreeFeatureSet.rows`) and the roadside lines (`TreeFeatures.roadside_lines`) into the runs where a tree may stand (`TreeFeatures.stands_at`, sampled every slot spacing, at least 2 m, on the worker threads) and the runs into pieces of at most 64 slots, packed into two float textures. Every tree is a pure function of (seed, slot, piece): `tree_lines.gdshaderinc`, with `TreeLines.slot_tree` as its GDScript reference. The slot jitter is at most half a slot, so no gap exceeds 1.5 x the spacing.
- **Near trees join the forest's lists.** `CompactedScatterLayer` gained *sources*: extra compute pipelines (`add_source`) dispatched in the same compute list after the main pass, appending into the same lists. `ForestFullTrees.add_source` registers `tree_line_cells.glsl`, which emits line trees within the full-tree range into the forest's near and lite lists with the forest's hand-over band. The lists grow by `TreeLineField.capacities`. No new draw call for the full trees.
- **Far trees are one compacted list.** The same compute shader with `impostor_pass` set is the pass of TreeLineField's own `CompactedScatterLayer` with one list of impostor quads (`tree_line_impostor.gdshader` reads the tree from the instance transform): every slot tree from its point of the band around the forest's `full_cap` to `tree_line_far_m` (4 km), in view, grown to the speck floor. Pieces carry bounds (`TreeLines.bounds`), so a whole piece beyond the reach or surely thinned by the floor costs one texel fetch. A first version derived every tree in the vertex shader (one quad instance per slot, ~96 k instances): ~1.6 ms at the suite's overview on the RX 580 and ~1.2 ms even with every quad dropped at once – the per-tree work now runs once a pass instead of 4 vertices x every render pass.
- **Bushes under the rows.** The line runs are painted as hedge habitat in `VegetationMasks` (extra hedges), so `ShrubField` places its hedge shrubs (~1 per 2 m) under them.
- **Specks.** `SpeckLook` (twin `speck_look.gdshaderinc`) gives the shrub and line impostors a lit-top / shaded-underside gradient, a luminance floor and a screen-size floor (~2.5 px at 720p): a smaller item grows and is kept with the share that preserves the drawn cover.
- **`balanced` and `current` are untouched.** The CPU hedge trees and `TreeFeatures` rows/roadside lines still plan there; on `true` they are switched off (`FoliageChunks.gpu_tree_lines`). The procedural strip-parcel hedges stay on the CPU.

## Consequences

- Two compute pipelines of one shader (the forest's source, the impostor layer), run when the camera moves; the frame suite got 0.1–0.8 ms faster than before (the CPU hedge, row and roadside trees are gone) – see the task's rows.
- The impostor list's node is bounded from setup on, so its pipelines compile while the battle loads (else 2 compiles in the suite's first view).
- `FOREST_FULL_VERIFY` counts now include the line trees.
- `TreeLines.build` is CPU map-data work at load, cut on the worker threads (`MapView.ring_stats["tree_lines"]`: ~2.2 s on suwalki_battle; the battle still loads no slower, as the chunks' CPU tree plans for these lines are gone).
- Any other GPU layer that should share an existing layer's draws can use `CompactedScatterLayer.add_source` instead of adding lists.
