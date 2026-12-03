# TASK-235: Terrain far macro texture – the full ground material near the camera, a baked result of it beyond

- **Status**: to playtest
- **Layers**: presentation (`TerrainGround`, `TerrainChunks`, `assets/shaders/terrain.gdshader`, a GPU baker)
- **Depends on**: TASK-230
- **Sections**: ADR 0036 (decision 5); ADR 0023 §3 (terrain sampling); ADR 0031 (satellite colour); TASK-200 (crops in the terrain shader)
- **Model**: opus (bake of the shader result, hand-over band, chunk streaming)
- **Tags**: battle-look, perf-scale

## Goal

The ground keeps its full close-up material while the distant ground costs one or two texture reads: on 2026-11-30 terrain cost 3.5 ms at the `mid` view, most of it for pixels hundreds of metres to kilometres away where the layer blending, anti-tiling and crop rows are below a pixel. Roads, rails, roofs and destruction marks far away can go into the same texture later instead of their own geometry.

## Acceptance criteria (testable)

- [x] Per terrain chunk a macro texture (albedo + packed normal / roughness, resolution data-driven, start 2 m real per texel) is baked on the GPU by running the same terrain material code (shared `.gdshaderinc`, not a copy), at load for the chunks in range and on the worker / render thread when chunks stream in; a chunk without its bake yet uses the full shader (never a hole).
- [x] Beyond a band (data, start 400–600 m from the camera, per-pixel phase so no line shows) the terrain shader reads only the macro texture; inside it the full material as today.
- [x] Bake time per chunk and memory of all baked chunks in range recorded; total VRAM growth ≤ 128 MB on Suwałki.
- [ ] `tools/perf.sh --suite`: terrain row before / after at `overview`, `mid`, `shore`; target ≥ 1 ms saved at `mid`. **Not met**: `mid` terrain row 2.55 → 2.48 ms (−0.07; band 300–400 m: 2.29, −0.26); `overview` 2.93 → 1.44 ms (see the notes).
- [x] Screenshots before / after at `overview` and `mid`: no visible change (mean luminance difference per 64 px tile < 2 %, a tested compare in the screenshot tool or a script).
- [x] Hex grid / overlays, water banks, crop rows near the camera unchanged; LOW unchanged.

## Playtest (for the human)

1. Suwałki, `true`: pan and zoom slowly from close to wide over fields, roads and forest edges – no band or seam where the ground changes, no blurry ground near the camera.
2. Pan quickly across the whole map and stop: no stutter while panning (new bakes wait until the camera stands still for a quarter second, then each takes four frames); after stopping, the far ground may switch from the full material to the baked one – it should look the same.
3. Only 32 of the 63 Suwałki chunks fit the VRAM budget: the farther half keeps the full material (identical look, no saving there).

## Player manual

none

## Out of scope

- Drawing roads / railways / buildings into the macro texture (their own tasks may use it; note the hook).

## Implementation notes

**What exists** (ADR 0038):
- `assets/shaders/terrain_material.gdshaderinc` holds the whole ground material in three stages:
  - `ground_surface`: layers, anti-tiling, triplanar rock, parcels and crops, macro brightness. This stage is baked.
  - `ground_detail` and `ground_tone`: detail texture, satellite colour, far grass tone. They depend on view distance and always run per pixel.
  - `terrain.gdshader` and `terrain_macro_bake.gdshader` both include it; neither has a copy. Vertex tint, bed darkening, water, clouds and the far shadow stay live in `terrain.gdshader`.
- **Bake technique: bake viewports, not compute.** The material is Godot shading language and reads per-vertex data (layer weights, normals, tints) that only the chunk mesh has; a compute bake would need a second GLSL copy.
- **`TerrainMacro`** (`src/presentation/terrain_macro.gd`, made by `TerrainMacro.attach` from `MapView`):
  - The bake mesh comes with the fine chunk's own plan (`TerrainChunks.bake_border`): one vertex-attribute window of the chunk + one cell, of which the drawn chunk is the inner part. It is handed over by `on_fine_built` / `on_fine_freed`; there is no second plan and no own chunk ring.
  - The mesh is drawn from straight above by an ortho camera into a pair of SubViewports (albedo + cover code; tangent normal + roughness / AO), driven from `process_frame`.
  - **In strips**: 152 rows a frame (four strips per 593-texel slot), off-centre camera. Each drawn strip is copied on the render thread into its rows of the chunk's slot in two RGBA8 2D arrays. After the last strip a compute shader (`terrain_macro_mips.glsl`) builds the mipmaps, averaging colour in linear light.
  - **In play** a new bake starts only after the camera target stood still for 15 frames; a bake already running finishes its strips.
  - An R8 slot table (chunk -> slot + 1) is read in world space. A chunk without a finished bake runs the full material, so the ground never has a hole.
  - `TerrainMacroSlots` (pure) gives slots nearest first, with eviction beyond a 0.5-chunk hysteresis.
  - After loading the extra bake pairs are freed only once idle (`_retire_pairs`), so a bake in flight is never lost.
- **Hand-over**: `share = smoothstep(0, 1, (d - 450) / 150 + (noise - 0.5) * 0.6)`, with world value noise of 90 m cells.
- **Data**: `GraphicsQuality` keys `terrain_macro` (HIGH), `_texel_m` 2.0, `_strip_texels` 152, `_band_m` (450, 600), `_phase` 0.6, `_vram_mb` 128. It is on only at the `true` scale; LOW and board scale are unchanged.
- **Switches**:
  - `TERRAIN_MACRO_OFF=1` lives in the game code.
  - Band / verify / rebake moved to `tools/terrain_macro_debug.gd`, applied by `tools/screenshot.gd` once the battle is built.
  - New screenshot switches: `SCREENSHOT_FREEZE_CLOUDS=1` (strict compares) and `SCREENSHOT_PAN=<yaw>;<distance>` (a timed west-to-east sweep with chunks streaming, via `BattleController.debug_pan`). Every frame probe now also prints `Frame spikes: N over 25 ms, M over 33 ms`.
- **Compare tool**: `tools/tile_compare.sh` (64 px tiles, mean luminance, 2 %), tested on synthetic images.
- **Tests** (`tests/unit/test_terrain_macro.gd`, 17):
  - band/phase, cover code, the sRGB mip texel;
  - slot sizes and the VRAM budget at the loading peak, strip count;
  - slot handout, eviction, stale-bake drop, the table;
  - preset keys;
  - the fine plan with and without the bake mesh (identical drawn chunk);
  - the fine-chunk hand-over callbacks;
  - vertex attributes for indices beyond the lattice (the clamp);
  - `start`/`attach` making nothing when not wanted;
  - `end_loading` with a bake in flight;
  - play bakes waiting for a still camera;
  - both shaders including the material.

**Numbers** (RX 580, D3D12, HIGH / FSR2 quality, 1920x1061, Suwałki `true`):
- **Bake at load**:
  - 32 chunks in 640-690 ms over 40 frames (3 pairs, 4 strips each).
  - Render-thread CPU: strip copy 0.01 ms, slot mipmaps 0.6 ms.
  - GPU time per strip is not measurable through viewport timing (`measure_render_time` reports 0 for UPDATE_ONCE viewports). The scripted pan below is the in-play measure instead.
- **In-play hitch, scripted pan** (`SCREENSHOT_PAN=0;0.6`, 600 timed frames, a west-to-east sweep of the whole map at the `mid` distance, chunks streaming):

  | run | max frame | frames > 25 ms | frames > 33 ms |
  |---|---|---|---|
  | macro on, run 1 | 88.6 ms | 18 | 2 |
  | macro on, run 2 | 88.4 ms | 17 | 1 |
  | macro off, run 1 | 91.2 ms | 15 | 2 |
  | macro off, run 2 | 89.7 ms | 17 | 2 |

  - Macro on now matches macro off within noise. The ~89 ms max is the chunk streaming itself, present without the macro too.
  - Before the settle rule (strips only), on had 23 / 25 frames > 25 ms against 8 / 17 off.
  - Before strips (one full-slot bake in one frame), the rebake test showed a max of 44.7 vs 23.7 ms.
- **VRAM**:
  - Arrays: 32 slots x 593² texels (577 + 2 x 8 border, 10 mips, 8 B/texel) = 114.4 MB.
  - Bake pairs: 4.1 MB per pair (593 x 152 x 2 viewports x 24 B, an estimate).
  - **Peak during loading: 114.4 + 3 x 4.1 = 126.7 MB ≤ 128 MB.** In play: 118.5 MB.
  - 32 of 63 Suwałki chunks are baked; the other 31 (the farthest) keep the full material.
- **Load cost of the bake mesh**:
  - Chunk prebuild with the macro 6.6 s vs 7.1 s with `TERRAIN_MACRO_OFF` (noise). The terrain layer's summed plan time is 6.5 vs 8.4 s (contention noise).
  - The separate bake-plan layer cost ~10.6 s of worker time before.
- **Perf suite, avg ms**:

  | view | before (HEAD) | this version, 2 runs | `TERRAIN_MACRO_OFF` |
  |---|---|---|---|
  | suwalki overview | 9.24 | 7.83 / 7.82 | 9.45 |
  | suwalki mid | 18.26 | 18.68 / 18.67 | 18.68 |
  | suwalki shore | 17.03 | 17.49 / 17.39 | 17.45 |
  | suwalki in_forest | 17.74 | 17.78 / 18.23 | 17.71 |
  | suwalki stress | 18.01 | 18.28 / 18.37 | 18.52 |

  - The before and off columns were measured in different sessions; GPU numbers drift ~0.3 ms between sessions.
  - The default board-scale battle (macro off) gave 6.39 / 6.51.
- **Terrain rows ("without terrain saves")**:
  - overview: 2.93 -> 1.44 ms.
  - mid: 2.55 -> 2.48 ms (this version); 2.37 in the first version's run.
  - shore: 2.40 -> 2.47 ms (noise).
- **The ≥ 1 ms at `mid` is NOT met.**
  - At `mid` the ground beyond 450 m is a small part of the screen. The cost there is the near ground and the lake bed seen through transparent water, both on the full material by design.
  - Band experiment at 300-400 m: mid terrain row 2.29 ms (−0.19 more). The mid compare stays < 2 % and the shot looks the same, but at 2 m texels 300 m is close enough to risk softness in motion for 0.2 ms. **Not kept**; the band stays at 450-600 m.
  - The macro under the lake bed was not tried.
  - Follow-up candidates: macro for bed pixels under deep water, finer slots near the band, more slots.
- **Tile compare (cloud shadows frozen, macro off = before, ≤ 0.41 % against HEAD)**:

  | shot | max tile difference | tiles ≥ 2 % |
  |---|---|---|
  | overview | 0.35 % | 0 |
  | mid | 1.97 % | 0 |
  | crop close-up 20,22 | 0.09 % | 0 |
  | LOW mid (macro env on vs off) | 0.00 % | 0 |

  - The shore close-up (28,1.72 at 0.13) differs by 4.6 % (17 tiles) on vs off. Two macro-off runs differ by 4.1 % there too (18 tiles: reeds / water animation near the camera; the macro is not read there). Macro bound with an out-of-reach band vs on: 2.23 % in 2 tiles.
  - The criterion (overview and mid) is met.
- **Shots**: `.screenshots/t235_before/`, `.screenshots/t235_after/` (`frozen_off_*`, `frozen_on_*`, `frozen_band300_*`, `frozen_huge_*`, `frozen_low*`), `.screenshots/t235_fix/` (all-macro view, band 0,1).

**Deviations**:
- The macro is on only for the `true` scale + HIGH.
- `parcel_keep` and `crop_cover` share one 8-bit code.
- The fine ring is the macro ring (6 km).
- Bakes in play wait for a still camera, so after a long pan the far ground runs the full material for ~0.3-1 s per chunk until its slot lands. That is a cost, not a look change.
- The loading's bakes take ~40 frames (0.65 s) instead of ~17.
- `tools/screenshot.gd` gained a `max-file-lines` lint exemption and `battle_controller.gd` a `max-public-methods` one (two debug hooks).

**Hook for roads / rails / buildings**: draw them into the bake SubViewports after the ground (`TerrainMacro._make_pair` / `_start_bake`, one more MeshInstance3D per part writing the same encodings). The strips cover them too. `TerrainMacroSlots.forget` re-bakes a chunk whose content changed.

**Playtest hints**: see the Playtest section (slow zoom for seams, fast pan for stutter, the far half on the full material).
