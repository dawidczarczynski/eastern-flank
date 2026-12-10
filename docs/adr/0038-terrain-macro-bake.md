# ADR 0038: Terrain far macro texture – the ground material baked per chunk through bake viewports into array slots

- **Status**: accepted (2026-12-04, after the human's playtest of TASK-235)
- **Date**: 2026-12-03
- **Task**: TASK-235 (ADR 0036 decision 5)

## Context

ADR 0036 decision 5: beyond ~500 m the terrain reads a per-chunk macro texture baked from the same shader code. The ground material is Godot shading language (seven layer arrays, anti-tiling, triplanar rock, parcels and crops, per-vertex weights, the satellite layer). A compute shader (GLSL) cannot include a `.gdshaderinc`, so a compute bake would be a second copy of the material. The material also reads per-vertex data (layer weights, normals, tints) that only exist as the chunk mesh. All terrain chunks share one `ShaderMaterial`, and the coarse far meshes merge 16 chunks into one node, so a per-chunk material or per-node texture is not possible.

## Decision

1. **The material is one include** (`assets/shaders/terrain_material.gdshaderinc`) with three stages: `ground_surface` (layers, parcels and crops, macro brightness – what is baked), `ground_detail` and `ground_tone` (detail texture, satellite colour, far grass tone – view-distance dependent, always run per pixel). `terrain.gdshader` and the bake shader both call them; neither has a copy.
2. **The bake renders the chunk mesh**: the bake mesh (the fine chunk and one lattice cell around it) is planned in the same worker job as the fine chunk (`TerrainChunks.bake_border`: one window of vertex attributes, the drawn chunk is its inner part) and handed over when the fine chunk is built. It is drawn from straight above by an orthographic camera into two `SubViewport`s, one texel per pixel, with `terrain_macro_bake.gdshader` (unshaded, premultiplied blending over a transparent clear, so rgb and alpha are stored as written; `bake_part` instance uniform: albedo + crop cover code, or tangent normal + roughness / AO pre-coded against the viewport's sRGB step). The material is evaluated "from far away" (`bake_distance`). The viewports are driven from `SceneTree.process_frame` (an `UPDATE_ONCE` set from `frame_pre_draw` is not drawn). **A bake is drawn in strips** (`terrain_macro_strip_texels` rows, an off-centre camera per strip, four strips a slot): one strip per pair and frame, so a bake that streams in during play costs a quarter of a slot's GPU work per frame instead of all of it in one frame. In play a new bake starts only once the camera target stood still for 15 frames (a pan already streams chunks); a scripted pan across Suwałki then has the same spikes with and without the macro texture.
3. **One pair of texture arrays, a slot per chunk**: two RGBA8 2D arrays (`slots` layers, full mip chain), sized from the VRAM budget (`terrain_macro_vram_mb` minus the loading's three strip-sized bake pairs, so the budget holds at the peak; the extra pairs are freed once idle after loading). The render thread copies each drawn strip into its rows of the chunk's slot and after the last one builds the slot's mipmaps with a compute shader (`terrain_macro_mips.glsl`, averaging colour in linear light). An R8 slot table (chunk -> slot + 1) tells `terrain.gdshader` which chunks are baked; the lookup is world-space, so fine, coarse, near and merged meshes all use it. A chunk without a finished bake runs the full material. `TerrainMacroSlots` (pure) hands out the slots nearest the camera target first; a nearer chunk takes the slot of the farthest baked one beyond a hysteresis.
4. **Hand-over**: `share = smoothstep(0, 1, (d - band.x) / (band.y - band.x) + (noise - 0.5) * phase)` with `d` the camera distance in metres and `noise` a world-space value noise (90 m cells), so the band edge is irregular and fixed to the ground. Inside the band both are evaluated and mixed; beyond it only the two macro reads (explicit gradients from the position's derivatives: no seam at a slot change).

## Alternatives considered

- **Compute bake of a GLSL port** of the material: faster to dispatch, but a second copy of ~600 lines that drifts (the acceptance criteria forbid it).
- **One big world-space macro atlas** instead of slots: no table, but the whole lattice at 2 m is ~180 MB on Suwałki; slots keep the budget and follow the camera.
- **A whole slot in one frame, rate-limited**: simplest, but one bake is a single frame of ~600² full-material pixels twice; measured as a 20 ms hitch in play.
- **A separate bake-plan chunk layer**: a second plan of every chunk, ~10.6 s of worker time at load; the fine plan now carries the bake mesh.
- **CPU readback + `ImageTexture` with mipmaps**: a GPU stall per chunk and CPU mip generation; not usable while chunks stream in.

## Consequences

- (+) Far pixels cost two texture reads plus the per-pixel stages (detail only within its 866 m fade, satellite, grass tone, water, clouds, far shadow).
- (+) Load cost: the bake mesh shares the fine plan's vertex attributes (one window 34 x 34 cells instead of a second plan).
- (+) The hook for later far layers (roads, rails, roofs, destruction): draw them into the bake viewports after the ground, and the far ground carries them without geometry.
- (−) A slot is 2 m a texel: closer than the band the bake would look soft, so the band must stay beyond ~450 m.
- (−) The bake mesh is the fine chunk; beyond the fine ring (6 km) the drawn coarse mesh interpolates its weights over 144 m, the bake does not (the far ground is a little more detailed than before, not less).
- (−) Chunks beyond the slot budget keep the full material (2 m: 32 slots of 63 Suwałki chunks).
- (−) Strips make the loading's bakes take ~40 frames (~0.65 s) instead of ~17.
- (−) The fine ring is the macro ring: a chunk can only be baked while its fine mesh is built (6 km on Suwałki, beyond the 32 nearest anyway).
- (−) `parcel_keep` and `crop_cover` share one 8-bit code; a parcel edge between a real and a procedural parcel blends the codes over one texel.

## Amendment (TASK-242, 2026-12-10): texel tiers

- The slots come in texel tiers (`terrain_macro_texel_m`: 2 m, 4 m), a pair of arrays per tier. `TerrainMacroSlots.tier_capacities` gives the nearest tier `terrain_macro_tier_slots` and the last tier every other chunk of the map; when that does not fit the budget the near tier gives up slots first (Suwałki: 21 at 2 m + 42 at 4 m = all 63 chunks, 127.1 MB at the loading peak). Slot numbers are global (the near tier's first), so the R8 table stays; `terrain.gdshader` picks the far arrays from `macro_far_first` on. The share of the hand-over band does not depend on the tier.
- A coarser tier's bake renders into the first columns of the same strip viewports (camera width = viewport width x the tier's texel), so no second set of bake viewports exists.
- A chunk moving to a nearer tier keeps drawing from its old slot until the new bake finished; a chunk evicted from the near tier runs the full material until its far bake lands.
- The far half of the map no longer runs the full material. The near ground (< ~300 m at `mid`) remains the terrain's main cost; see TASK-242's notes.

