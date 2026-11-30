# TASK-223k: Lake shores: reed belts standing in the water, water lilies, alder carr – GPU-placed

- **Status**: to playtest
- **Layers**: presentation (GPU vegetation layers, masks)
- **Depends on**: TASK-223g
- **Sections**: ADR 0033; docs/GPU_SCATTER_PATTERNS.md
- **Model**: sonnet
- **Tags**: battle-look

## Goal

Lake shores look like the real Suwałki lakes: a reed belt in the shallows, lilies in sheltered bays, wet alder woods on flat shores – the shoreline stops being a clean cut between water and field.

## Acceptance criteria (testable)

- [x] Reeds in the water: GPU-placed reed clumps on lake bed depth 0-1.2 m (from `WaterTerrain`), density highest at 0.2-0.8 m, belt broken by noise (gaps, bays); none on steep (> 15°) shores, on bridges or in front of built-up land.
- [x] Water lilies: flat leaf cards on the surface at depth 0.5-2 m in sheltered spots (distance from the open water / shore curvature), sparse.
- [x] Alder carr: on flat, wet lake shores (slope ≤ 5°, within 30 m of the water) where the cover is not forest, the 223g belt becomes denser alder (data in the belt rules).
- [x] GDScript reference of the placement rules with tests (depth bands, nothing on dry land / deep water / bridges); no CPU per-chunk plan.
- [x] 60 FPS on HIGH kept; close screenshots at `lake31_inlet` and `lake_shore_close` (focus in TASK-223e findings) Read and described in the notes.

## Playtest (for the human)

1. Battle on Suwałki, zoom to a lake: a reed belt stands in the shallow water along flat shores, lilies in a bay, alders behind the reeds.

## Player manual

None.

## Out of scope

- Movement rules in reeds / marsh.

## Implementation notes

Implemented 2026-11-29; status left `in progress` until the human playtests.

- **Data** (`ShoreField`, pure, worker-safe, `src/presentation/shore_field.gd`): one RG8 texture over the lakes' bounds, 4 m texels, built once from the `WaterTerrain` in its own `WorkerJob` ("Lake shores", ~5 s on a worker thread for Suwalki: 169 k stamped texels, parallel to the 8 s terrain plan; the masks job is untouched). R = **depth** = lake level - ground height (`WaterNetwork.Body.level` minus `WaterTerrain.height_m`, so it follows the raised levels, e.g. Udziejek 159.75 m) in a band of 31 m on land and 34 m in the water round every STILL body's shoreline, coded over +-4 m (0 = no data); G = **enclosure** of the lily-depth water texels (share of 6 directions with land within 30 m: a bay). No data on built-up cover texels, on water within 12 m of built-up land (`BUILT_UP_CLEARANCE_M`, 8 directions) and in the keep-off discs of data bridges (length / 2 + 3 m). The shaders read it bilinearly and only where all four texels have data (`shore_sample`, one fetch for most of the map); slope = gradient of the bilinear cell. Bound by `VegetationMasks.bind` (`shore_*` uniforms) to every shrub and grass material, attached to the masks in `RealScaleVegetation.build_shrubs` (a no-threads build, i.e. the headless tests, has none: nothing changes there).
- **Reeds in the water** (grass layer, no new layer): `GrassRules.water_clump` / `grass_water_at` run before the habitat lookup when the cell's point has depth > 0: reed density `ShoreField.reed_density` = depth band (0-1.2 m, peak 0.2-0.8 m) x gap noise (35 m wavelength, smoothstep 0.3-0.45) x `REED_CHANCE` 0.8, none on slope > tan 15 degrees; the clump is a REED card on the bed whose **height reaches 1.3-2.3 m above the water** (`reed_height_m` = depth + roll; the multiplier divides by the card height and the clump scale), coloured from the grass kind colours without the satellite layer (which is blue over water). Visible within the grass ring (40 m).
- **Water lilies**: a 4th surface of the grass MultiMesh (`GrassMesh.lily`, a flat quad, `GrassTexture.lily_card`: pads with a notch, one pale flower), `mode` 3 of `grass_gpu.gdshader`; chance `ShoreField.lily_chance` = 0.25 x depth band 0.5-2 m x shelter (enclosure 0.3-0.6) x patch noise (22 m, 0.55-0.75): sparse, in bays; floats `depth + 3 cm` over the bed (`lift`). Pad 2 x the clump card width (1.4 m card with three pads).
- **Alder carr**: new shrub habitat `RIPARIAN_CARR` (10, tables are 11 long now: chance 0.3 per 2.5 m cell, 70 % trees: 60 % alder, 10 % tall willow, 15 % willow scrub, 10 % hazel, 5 % bush) picked by `ShrubRules.habitat_at` / `shrub_habitat` after the forest tests when `ShoreField.is_carr`: land at most 2.5 m above the water, slope <= tan 5 degrees, inside the 30 m band; forest interiors and crop interiors stay "none" (the existing tests), forest edge keeps its own habitat. The alder model's surface is added to near chunks that hold carr ground (`ShoreField.has_carr_ground`).
- **GDScript reference and tests** (`tests/unit/test_shore_field.gd`, 12): depth code round trip; depth follows the terrain bed (+-0.12 m of `height_m`, bed slope = `lake_shore_slope`); no data in the deep middle, away from the lake, under a bridge and on built-up land; reed density bands (dry land, above water, too deep, steep shore, gap, peak); lily chance bands; carr rule; over the whole synthetic lake every reed / lily is in its depth band, reeds > 500, lilies > 20 and fewer than the reeds, a reed's top is 1.3-2.3 m above the water, a lily floats on it; nothing grows under the bridge; every flat wet shore point is carr, none beyond the band, none in the water; carr chance / alder share above the belt's MID zone and the tables' sizes; the include constants of both shaders equal the GDScript ones. `test_grass_rules` / `test_vegetation_hash` were extended for the new kind, salts and habitat.
- **Screenshots** (Windows GPU, HIGH, `.screenshots/pt3/`): `lake31.png` (28.6,1.6,200,1.5): the whole shore of Lake Udziejek carries a dense alder / willow band with pines behind, only the road side stays open (before: a few single trees, field to the water). `reed_close2.png` (28.0,1.72,180,0.13, flat shore, 4 m from the camera to the reeds): **a belt of reeds 1.5-2.5 m tall with brown heads standing in the shallow water**, broken by gaps and open water in front of it, the green-teal water showing between the stems; `reed_close.png`'s distant shore had none in range (40 m ring). `lily3.png` (28.75,3.35,180,0.1): a few small dark-green lily pads with pale dots on the water to the right, between reeds and open water: visible but subtle at that shaded spot and angle (pads are 1.4 m cards, sparse by design). `lake_shore_close3.png` (26.9,18.7,30,1.0): forest shore (no carr in forest) and a heath shore with scattered shrubs, nothing visible at that distance beyond the 40 m ring.
- **FPS** (see TASK-223g notes for the setup): default view 9.14 ms (+0.35 ms over 8.79); shore view (28.0,1.72,180,0.13) 16.21 ms with the shore layers, 15.45 ms without: **+0.76 ms** (reeds, lilies, carr), GPU 15.77 ms, 7.7 M tris; on the stream view +0.1 ms. The close views are at ~61 FPS on the RX 580 overall (forest-dominated, mostly not from this task): no spare margin.
- **Deviations / limits**: (1) Lily cards are one texture on one flat quad per lily (no leaf / flower variants); (2) the reed belt shows within the grass ring (40 m) only; from the default and mid camera the carr gallery is what reads; (3) the shore data of the headless tests is absent (threads off), so MapView tests do not see carr or water reeds; the synthetic lake tests cover the rules; (4) the data bed is a flat 6 % slope, so the reed band (0-1.2 m) is a 20 m wide strip all round every lake; real lakes have steeper and shallower parts only where the DEM says so; (5) enclosure is 6 directions on a 4 m grid: bays read as 0.3-1.0, a straight shore 0.5 at most.

### 2026-11-29 review follow-ups

- **ShoreField build 5.5 s -> 2.2 s** on Suwalki (same 169 k texels, headless timing): `_stamp_ring` now visits per row only the capsule's x interval (`_row_span`, exact for the convex band) and just records distance and level; `_finish_texels` asks `WaterTerrain.height_m` (17 us a call, the real cost) only on a stride-2 lattice and where the interpolated depth is within 0.1 m of the water line or the cell crosses it, interpolating bilinearly elsewhere (~81 k exact calls instead of 169 k); the built-up and enclosure passes walk the visited-texel list instead of whole rows, and the enclosure is computed once per 2 x 2 block with a 10 m step (3 steps x 6 directions). Tests unchanged (bed within 0.12 m of `height_m`).
- **Load wall time** (suwalki_battle screenshot runs, whole run incl. warm-up, two runs each): with the shore job 81 s / 71 s, without 75 s / 74 s; `Chunk prebuild` 6.7 / 5.7 s with, 5.9 / 6.2 s without: the job runs on its own worker beside the 5-8 s terrain plan and is below run-to-run noise.
- **Shore data path**: single path documented in `RealScaleVegetation.build_shrubs`: prepare() -> "Lake shores" job -> `shrubs.shore_input` -> `ShrubField.setup` (gives it to `from_map` or to ready masks). It no longer depends on the forest-mask job / `_shrub_masks`.
- **Lily surface** is only added when the map has shore data (`GpuGrassField._mode_count`): a map without ponds draws 3 surfaces as before (`test_gpu_grass_field` expects 3 in the threadless build).
- Lily card has its own seed `GrassField.LILY_CARD_SEED`.


### 2026-11-30 playtest follow-up: thicker, denser reeds and far reed impostors

- **Thicker / denser reeds**: `GrassTexture.reed_card` has 9-12 stems (was 5-7), 2.2-3.2 px half width (was 1.5-2.3), 2-3 heads; every reed card (all bands) is drawn `reed_width_k` 1.4 x wider (`width_k` uniform of `grass_gpu.gdshader`, LookPreset.vegetation()); `ShoreField.REED_CHANCE` 0.8 -> 1.0 and the peak depths 0.1-0.9 m (were 0.2-0.8 m), GLSL twins updated.
- **Reed impostors** (a third band of `GpuGrassField`, layer `grass_gpu_reeds`, only with the far band and lake shore data): the far band's grid (4 m cells, same seed, so the same reed cells) drawn with one camera-facing card of `GrassTexture.reed_impostor_card` (a solid mound of 40 stems with a ragged top: its small mips still pass the alpha scissor), albedo x 0.7 (`impostor_shade`). Each cell takes over where the far band drops it (`GrassRules.impostor_drawn` / `grass_impostor_drawn`: exactly one of the two draws a cell, test) and thins out over 0.75..1 x `reed_impostor_range_m` 700 m. Chunks are 144 m and exist only where `ShoreField.has_reed_water` (cached per chunk); the vertex shader drops non-reed-depth cells after one shore fetch, before the clump work. Registered and height-gated in `RealScaleVegetation` like the other grass bands.
- Screenshots `.screenshots/reeds/` (before_* / after2_*; Windows GPU, `suwalki_battle`, `true` preset; far `28.6,1.6,200,1.5`, mid `28.0,1.72,180,0.6`, close `28.0,1.72,180,0.13`).
- FPS (RX 580, `tools/perf.sh --no-breakdown`, far lake view `28.6,1.6,200,1.5`): reed impostors on 18.68 ms / GPU 18.12 ms / 1310 draws, off 18.61 ms / 18.05 ms / 1298 draws: **+0.07 ms**. The view itself is above 16.6 ms without them (not from this change).

### 2026-11-30 playtest round 2: no sparse middle zone, hand-over off screen

- Human: between the near reeds and the impostors the reeds were sparse (the far band's single random-yaw cards on 4 m cells), and the impostors turned into real reeds inside the viewport.
- Lake reeds (wet reed cells) are no longer drawn by the core or the far band (`lake_reeds_off`). Two bands of their own, both only on chunks with reed-depth water (`ShoreField.has_reed_water`, cached per band and chunk): the **lake reed band** (`grass_gpu_lake_reeds`, the core's 0.8 m grid and three-card clumps, so the same reeds as before; 36 m chunks; `lake_reeds_only`), whose reach follows the view like the forest's (`set_view_distance` -> `_lake_reach_for`: the view distance clamped to the 40 m core ring .. `reed_near_max_m` 250 m, thinning over 0.85..1), and the **reed impostors**, which thin in as it thins out (`core_reach` = the lake band's reach). The switch therefore lies beyond the top of the picture unless the view sees farther than 250 m.
- `GrassRules.impostor_drawn` keeps its expression; the test now checks that the inner band's keep share plus the impostors' share is 1 across the hand-over.
- Screenshots `.screenshots/reeds/after3_mid.png` (a continuous dense belt along the whole visible shore), `after3_far.png`.
- FPS (RX 580, `tools/perf.sh --no-breakdown`): mid view (`28.0,1.72,180,0.6`) 21.56 ms without the reed bands, 22.47 ms with them (**+0.9 ms**); far view (`28.6,1.6,200,1.5`) 18.61 -> 19.24 ms (+0.6 ms). Both views are above 16.6 ms without the reeds; `reed_near_max_m` is the knob (cost scales with the dense belt length in range).
