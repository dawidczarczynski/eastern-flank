# TASK-250c: Per-crop field materials and ground texture variants – furrows, straw lines, rows, tussocks

- **Status**: to playtest
- **Layers**: presentation (terrain shader `terrain_material.gdshaderinc`, `TerrainTextures`, `TerrainGround`, `TerrainMacro` bake), data (`CropCatalog` material parameters), assets (CC0 / CC-BY photoscans in `assets/third_party/textures/ground/`)
- **Depends on**: TASK-250b (hard), TASK-250a (hard, for the human's pick)
- **Sections**: look targets per camera height docs/design/look_references.md (human references 2026-12-05); ADR 0039 (open assets first, CC0 / CC-BY); ADR 0031 (satellite layer), TASK-217c notes (row shading); docs/GPU_SCATTER_PATTERNS.md only if relevant; code (grep CODEMAP): `TerrainTextures`, `TerrainGround`, `CropKind`, `CropCatalog`, `CropLook`, `TerrainMacro`
- **Model**: opus
- **Tags**: battle-look
- **Split from**: TASK-250

## Goal

Up close and from afar each crop has its own surface: plough with furrows and clods, stubble with straw lines, cereal rows with sheen, and the seven ground layers no longer repeat visibly.

## Decisions

- 2026-12-05: implements only the material variant the human picked in TASK-250a's Decisions; if the pick is not recorded there, stop and ask.
- 2026-12-05 (human's pick, TASK-250a "Human's pick", docs/design/proposals/field-materials.md): plough **B1** = Poly Haven `farm_furrows` turned to the row direction; stubble **B2** = `dry_mud_field_001` + procedural straw lines; maize, rapeseed, green / ripe cereal **B2** = `farm_soil` between procedural rows; meadow **A** = existing grass layers with variants. Every scan with anti-tiling and a fade into the palette from ~60 m (a 2 m scan repeats as a grid over 25 m).
- 2026-12-05: per-crop material instead of ground layer plus tint: plough (furrows, clods, light/shade side), harrowed, stubble (straw lines), green and ripe cereal (rows, sheen), rapeseed, maize (wide rows, soil between), meadow (mown stripes, tussocks). Each with normal + roughness.
- 2026-12-05: 2–3 photoscan variants (CC0 or CC-BY, ADR 0039) per existing ground layer (7 layers), mixed by 5–50 m noise; licences recorded in `assets/third_party/credits.json`. Per-crop surfaces (plough, stubble, soil, meadow) also start from a downloaded photoscan where one fits; procedural only for what the data drives (row direction and spacing, tramlines) or where the task file names the sources searched.
- 2026-12-05 (ADR 0039): if any CC-BY asset is added, this task also adds the in-game credits list (e.g. a Credits page in the main menu generated from `credits.json`); with CC0 only it is not needed.
- 2026-12-05: the meadow material matches look_references.md height 2: a fine texture of olive / ochre tufts with darker hollows and small white / pink flower specks readable from 30–60 m, so the meadow continues seamlessly past the end of the 3D grass ring (TASK-249).
- 2026-12-05: material parameters live in `CropCatalog` data, tested.
- 2026-12-05: the far `TerrainMacro` bake carries the new detail so near and far agree.
- 2026-12-05: budget share 0.2 ms avg per view (0.1 ms went to 250b); draws unchanged, no new pipeline compiles in play.
- 2026-12-05 (human, after three fix attempts): the overrun against the parent (first_fight +0.41–0.54 ms, stress +0.11–0.31 ms vs the 0.2 ms budget; every average under the gate's 0.5 ms vs the record; the first_fight hitch is shared with the parent) is accepted; the run is recorded as the new baseline. The ground variants stay on at HIGH.

## Acceptance criteria (testable)

- [x] Every crop kind has its own material parameters in `CropCatalog` (furrow/row spacing, relief strength, light/shade side, sheen, roughness, normal strength); a test asserts no crop kind lacks them and the values lie in the stated bounds.
- [x] The material of each crop kind matches the human's pick recorded in TASK-250a; no other variant is implemented.
- [x] Plough/stubble/rows are not regular stripes: a reference function adds irregularity (clods, straw line jitter); tested for non-zero variance along and across the rows.
- [x] Normal and roughness are sampled so the sun direction shapes rows: test that the light side and shade side luminance differ by more than a stated value in a `at:20;22;30;4` shot of a plough parcel (pixel stats) or by the reference function.
- [x] Each of the 7 ground layers has 2–3 CC0 / CC-BY variants (>= 14 textures total) in `assets/third_party/textures/ground/`; every file has its licence and source in `assets/third_party/credits.json` (`test_third_party_assets.gd` checks it).
- [x] (n/a: CC0 only) If a CC-BY asset was added: the game shows its author and licence on an in-game credits page built from `credits.json` (test).
- [x] Variants are mixed by 5–50 m noise: GDScript reference of the mix weight, tested (period within 5–50 m, weights sum to 1, deterministic).
- [x] The far `TerrainMacro` bake carries the new material detail: near and far mean luminance and colour of sample parcels agree within a stated tolerance (test).
- [x] Texture memory: the added textures stay within a stated budget (MB) written in Implementation notes; no new pipeline compiles in play.
- [x] (overrun accepted by the human, see Decisions) Frame suite gate (this task's budget: <= 0.2 ms avg per view at `mid`, `shore`, `overview`, `first_fight` from `tools/perf_views.json`; draws unchanged): `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Camera 15–50 m: plough has furrows and clods with a light and a shade side, stubble has straw lines, cereal shows rows and sheen, nothing looks like corduroy.
2. Camera 30–60 m over a meadow: tufts and flower specks, no visible line where the 3D grass ends.
3. Camera 300–600 m: crops still read as different materials, and the far view agrees with the near one when zooming.
4. Pan across farmland, meadow and forest edge: no visible repetition of any ground texture.

## Player manual

none

## Out of scope

- Per-parcel variation, tracks, headlands (250b); palette (250a).
- 3D vegetation (TASK-217d, 249, 251), geometry changes, far landscape (TASK-253).

## Implementation notes

**What was done** (the human's pick of TASK-250a, nothing else):
- New include `assets/shaders/crop_material.gdshaderinc` (included by `terrain_material.gdshaderinc`, so the ground and the far `TerrainMacro` bake share it), GDScript twins in the new `CropMaterial` (`src/presentation/crop_material.gd`). `cm_hash01` is the float hash12 of the lattice point moved by the salt (integer multiplies cost the target GPU 4x per pixel); the GDScript twin rounds every step to float32 and matches an independent Python float32 implementation within 0.01.
- **Ground variants (all looks, with anti-tiling on)**: every ground layer has a second CC0 photoscan. It takes the place of the old anti-tiling second sample (rotated, at its own real size), so no texture fetch is added; the mix weight is a 19 m value noise (`CropCatalog.variant_period_m`, band 0.45–0.55). `variant_gain` brings each variant's mean albedo to its base layer's (only the structure changes, not the colour; the grass clump colours stay right).
- **Crop surfaces (`true` look)**: per kind a scan in the same texture array (layers 14–16), sampled in the rows' frame (along / across), two samples mixed by the same noise (second offset along the rows), divided by its mean (near = far by construction), faded out 40–80 m (`surface_fade_m`). Plough **B1** `farm_furrows` (3.6 m repeat so the furrows are ~0.3 m; only its furrowed band u 0.2–0.78 is used, mirrored along the rows because the scan has a path across its furrows every 2.1 m; the procedural rows give way to it: `scan_rows`). Stubble **B2** `dry_mud_field_001` + procedural straw rows. Wheat, green cereal, rape, maize **B2** `farm_soil` between the procedural rows (`surface_on_rows` share on the plants). Meadow **A**: ground layers (now with variants) + tufts and flowers.
- **Irregularity**: rows / straw lines wander across (`cm_row_jitter`, ± irregularity/2 of the spacing over 1.6 m along), clods / straw density / canopy unevenness (`cm_clod_factor`, two octaves), both faded by the pixel footprint.
- **Relief, light / shade side**: an asymmetric ridge profile (`relief`, `shade_side`) tilts the normal; up close the scan's normal (`normal_strength`) replaces the ground layer's on the parcel; roughness / AO from the kind (`roughness`) and the scan. Sheen: crests of the plant rows brighten by `sheen` (zero mean).
- **Meadow** (look_references height 2): olive / ochre tufts with darker hollows (`cm_tuft`, cell 0.7 m, ochre far share 0.237) and white / pink flower specks (0.09 m radius, one per 0.45 m cell at chance 0.06, faded to their mean share).
- Data (rule 5): `CropKind` gained `surface`, `surface_m`, `surface_strength`, `surface_on_rows`, `scan_rows`, `normal_strength`, `relief`, `shade_side`, `sheen`, `roughness`, `irregularity`, `irregularity_m`, `flower_share`, `flower_colour(_2)`; `CropCatalog` gained `surface_fade_m`, `variant_period_m`, `variant_band`. Values in `data/fields/crops.tres`.
- `TerrainTextures`: `VARIANTS`, `VARIANT_METRES`, `CROP_SURFACES`, `FOLDERS` (17 array layers), `variant_layer()`, `crop_surface_layer()`; cache version 3. `TerrainGround.material` binds the variants, `_set_true_look` calls `CropMaterial.bind`.

**Textures** (all CC0-1.0, Poly Haven, 1k JPG, 5 maps each, in `assets/third_party/textures/ground/`, credited in `credits.json`; no CC-BY, so no credits page):

| folder | source | role |
|---|---|---|
| grass_2 | sparse_grass (Amal Kumar) | variant of grass |
| dry_grass_2 | grass_ground (Charlotte Baglioni) | variant of dry_grass |
| dirt_2 | forest_leaves_02 (Rob Tuytel) | variant of dirt / forest floor |
| mud_2 | brown_mud_03 (Rob Tuytel) | variant of mud |
| gravel_2 | rocky_trail (Amal Kumar) | variant of gravel |
| rock_2 | rock_06 (Rob Tuytel) | variant of rock |
| soil_2 | brown_mud_dry (Rob Tuytel) | variant of soil |
| crop_furrows | farm_furrows (Amal Kumar) | plough (B1) |
| crop_soil | farm_soil (Amal Kumar) | soil between rows (B2) |
| crop_dry_mud | dry_mud_field_001 (Rob Tuytel, Rico Cilliers) | stubble (B2) |

14 ground textures (7 layers x 2) + 3 crop surfaces. Disk: +31 MB (the ground folder now holds 62 MB).

**Texture memory**: budget **120 MB** added video memory at the 1024 texture size (HIGH). The two packed RGBA8 arrays grow from 7 to 17 layers: 10 x 2 x 4 MB x 4/3 (mips) = **107 MB added** (~190 MB total for the ground arrays). One sampler pair as before (the scans live in the same arrays), no new pipeline compiles in the suite (compiles column unchanged). The packed-image disk cache grows the same way (first run after the change packs once).

**Tests**: new `tests/unit/test_crop_material.gd` (14): material parameters in bounds for every kind; fine detail skipped beyond the near band with its mean kept; the human's pick per kind and the scan sources from credits.json; 2 variants per ground layer on disk (>= 14); fixed hash values from an independent Python float32 implementation (tolerance 0.01) and a uniform mean; variant mix (period 5–50 m, weights sum to 1, deterministic, both variants alone somewhere, smooth at 1 m and uncorrelated at 60 m); variant gains; irregularity along / across; light / shade side; meadow tufts and flowers; near / far agreement; include constants and the material's calls matched as text; the terrain material gets the catalog values (and compiles); `balanced` keeps the materials off. Updated `test_terrain_textures` and `test_map_view_detail` (17 array layers). `tools/check.sh`: green once (attempt 0); in the last two runs one failure, `test_real_scale_suwalki.gd:test_a_camera_jump_shows_the_shrubs_within_600_m_in_the_first_frame`, which passes alone (12/12). Resolved in fix attempt 3 (moved to `tests/timing_tests.txt`, see below). `test_parcel_variation`, `test_crop_look`, `test_third_party_assets`, `test_terrain_macro`, `test_terrain_ground`, `test_crop_plant*` pass.

**Numbers** (reference functions, printed by the tests):
- Relative luminance std along / across the rows at a 2 cm footprint: plough 0.045 / 0.064, stubble 0.091 / 0.137, wheat 0.027 / 0.263, maize 0.024 / 0.379 (along was 0 with regular stripes; threshold 0.02).
- Plough light vs shade face under a 30° sun across the rows: contrast 1.00 / 0.86 (sun from either side; threshold 0.25). The furrow scan's normals lean across the rows (green std > 1.5 x red).
- Near (2 cm) vs far (2 m bake) mean luminance: wheat 1.3 %, green 1.2 %, rape 1.5 %, maize 0.5 %, stubble 0.1 %, plough 0.0 %, meadow 0.2 % (tolerance 3 %); scan over its mean averages 1 within 3 %.
- Screenshot `at:20;22;30;0.3` (Suwałki, `true`): relative std of pixel luminance over the plough (px 100–600 x 380–600) 0.53.

**Frame suite** (RX 580, D3D12, HIGH/fsr2_quality, 1920x1061, warm, ms avg). Parent = HEAD 01ea852 with only this task's code / data / shader files reverted, same session. Runs 1–2: first version. Runs 4–5: final version (fix attempt 2). Run 3 (fix attempt 1) is **void**: restoring the files kept their old modification times, so the Windows mirror (copies files newer than its stamp) still ran the parent's GDScript with the new shader. Every run since touches the files.

| view | record | parent | run 1 | run 2 | run 4 | run 5 | run 4/5 − parent |
|---|---|---|---|---|---|---|---|
| default_battle overview | 6.53 | 6.51 | 6.51 | 6.52 | 6.65 | 6.54 | +0.14 / +0.03 |
| suwalki overview | 8.15 | 8.18 | 8.11 | 8.11 | 8.23 | 8.21 | +0.05 / +0.03 |
| suwalki mid | 14.82 | 14.86 | 14.65 | 14.68 | 14.55 | 14.55 | −0.31 / −0.31 |
| suwalki shore | 14.16 | 14.21 | 13.94 | 14.02 | 14.01 | 14.06 | −0.20 / −0.15 |
| suwalki in_forest | 18.35 | 18.14 | 16.97 | 17.30 | 17.22 | 17.22 | −0.92 / −0.92 |
| suwalki first_fight | 14.34 | 14.16 | 14.73 | 14.91 | 14.49 | 14.62 | +0.33 / +0.46 |
| suwalki stress | 15.76 | 15.76 | 16.04 | 16.16 | 16.24 | 16.09 | +0.48 / +0.33 |

- Draws: first_fight 601 in every task run against 587 on the parent (the played fight; this task adds no draw calls). Compiles unchanged.
- **Gate: `--compare` exits 3 on runs 4 and 5.** Against the record, first_fight is flagged on its hitch (32.2 / 26.8 ms against 17.8 ms; the parent also shows 28.2 ms and exits 3). Its average, +0.15 / +0.28 ms, is under the gate's 0.5 ms. Against the parent, first_fight +0.33 / +0.46 ms and stress +0.48 / +0.33 ms are still above this task's 0.2 ms budget, with ±0.4 ms run noise and a single parent run. Not recorded.

**Cost split** (terrain row of the breakdown, `tools/perf.sh --only=terrain` at the first_fight camera 20, 22, 30°, 1.2 units, one run each; "saves" = cost of the terrain):

| tree | terrain ms |
|---|---|
| parent | 2.31 |
| task (fix attempt 1) | 2.65 (+0.34) |
| task, ground variants off | 2.44 (variants ≈ 0.21) |
| task, crop materials off | 2.60 (crop materials ≈ 0.05) |

The ground variants dominate: the second real-size scan is a finer mip than the old 3.7x anti-tiling sample, and both scans are read across the noise's blend band.

**Fix attempt 2** (after the split):
- Variant blend band narrowed from 0.35–0.65 to 0.45–0.55 (`CropCatalog.variant_band`). Far fewer pixels read both scans (the fetch is skipped at weight 0 / 1); the blend is still ~2 m wide at the 19 m period.
- The crop material's fine detail (row wander, clods, meadow tufts and flowers) is skipped by a dynamic branch beyond the near band (`CropCatalog.detail_fade_m` 60–90 m; `cm_detail_keep`). Beyond it the shader uses the means the macro bake already shows (`cm_tuft_mean`, `cm_flower_mean`), faded in between, so nothing pops.
- Fix attempt 1 (kept): the material noise uses a float hash12 instead of the 32-bit integer pv_hash; the row wander only where a row spans over ~1 px.
- Result: mid / shore / in_forest / overview are at or below the parent. first_fight improved from +0.57 / +0.75 to +0.33 / +0.46 ms and stays above the 0.2 ms budget; stress did not change measurably. Moving the variants behind a quality level is left to the human.

**Fix attempt 3** (human's round):
- The variant scan is now sampled at the old anti-tiling scale: `far_inv = 1.0 / (variant_rep * far_scale)` (the coarser ~3.7x scale and mip the old second sample used), so it costs what that sample did. The variant mix itself (19 m period, band 0.45–0.55, weights sum to 1, deterministic) and its GDScript twin are unchanged; the include text test now checks the new line.
- Terrain row at the first_fight camera: **2.59 ms** (parent 2.31, +0.28). The ~0.1 ms target is not met.
- Suite, files touched before each run (same columns as above):

| view | record | parent | run 6 | run 7 | run 6/7 − parent | run 6/7 − record |
|---|---|---|---|---|---|---|
| default_battle overview | 6.53 | 6.51 | 6.68 | 6.67 | +0.17 / +0.16 | +0.15 / +0.14 |
| suwalki overview | 8.15 | 8.18 | 8.25 | 8.26 | +0.07 / +0.08 | +0.10 / +0.11 |
| suwalki mid | 14.82 | 14.86 | 14.74 | 14.74 | −0.12 / −0.12 | −0.08 / −0.08 |
| suwalki shore | 14.16 | 14.21 | 13.88 | 13.92 | −0.33 / −0.29 | −0.28 / −0.24 |
| suwalki in_forest | 18.35 | 18.14 | 17.56 | 17.41 | −0.58 / −0.73 | −0.79 / −0.94 |
| suwalki first_fight | 14.34 | 14.16 | 14.70 | 14.57 | +0.54 / +0.41 | +0.36 / +0.23 |
| suwalki stress | 15.76 | 15.76 | 16.07 | 15.87 | +0.31 / +0.11 | +0.31 / +0.11 |

- **Gate: `--compare` exits 3 on both runs**, only because of first_fight's hitch: 30.4 / 31.8 ms against the recorded 17.8 ms. The parent shows the same hitch (28.2 ms). Every average is under the gate's 0.5 ms against the record. Against the parent, first_fight (+0.41–0.54) and stress (+0.11–0.31) are still above this task's 0.2 ms budget. Draws: first_fight 601 against 587 on the parent. Compiles unchanged. **Not recorded** (as instructed: report to the coordinator).
- **Shrub test** (`test_real_scale_suwalki.gd:test_a_camera_jump_shows_the_shrubs_within_600_m_in_the_first_frame`): the texture decode does not delay the shrub plans. `before_all` builds the MapView, which waits on `TerrainTextures.arrays()`, so the decode is finished before the test runs. The test fails only under the parallel shards' CPU load. The instant chunk builds after a camera jump are time-budgeted (`instant_budget_usec`), and every shard now packs 85 images instead of 35 (tests use no disk cache), so the machine is busier. Its sibling jump tests (grass, crops) are already in `tests/timing_tests.txt` for the same reason. This test is moved there too, so it runs alone after the shards.
- `tools/check.sh` after fix attempt 3: green (3771 tests, 0 failed, the shrub test included).

**Deviations**:
- Two variants per layer (the minimum of "2–3"), to keep the memory added near 100 MB.
- Ground variants are also on for `balanced` (they replace the anti-tiling second sample at no extra fetch); the crop materials only under `true`.
- The light / shade criterion is checked on the reference function (and the scan's normal orientation), not on screenshot pixel pairs of the two faces.
- The near / far criterion is checked on the reference (procedural part) plus the scan-over-mean property of the real images, not on GPU output of macro on / off.


**Recorded run** (after the human accepted the overrun, `tools/perf.sh --suite --record`, files touched first; rows in `docs/perf/history.csv`, commit 91d44f9+dirty):

| view | avg ms | max ms | draws | hitch ms | hitches | compiles | avg − previous record |
|---|---|---|---|---|---|---|---|
| default_battle overview | 6.55 | 7.03 | 299 | 7.03 | 0 | 0 | +0.02 |
| suwalki overview | 8.23 | 9.58 | 369 | 9.58 | 0 | 0 | +0.08 |
| suwalki mid | 14.75 | 16.01 | 689 | 38.66 | 2 | 51 | −0.07 |
| suwalki shore | 14.52 | 18.08 | 695 | 22.41 | 0 | 0 | +0.36 |
| suwalki in_forest | 18.39 | 20.42 | 649 | 38.18 | 2 | 0 | +0.04 |
| suwalki first_fight | 14.40 | 26.25 | 601 | 26.25 | 1 | 8 | +0.06 |
| suwalki stress | 15.80 | 16.37 | 810 | 99.78 | 2 | 2 | +0.04 |

Compiles are identical to the previous record in every view.
