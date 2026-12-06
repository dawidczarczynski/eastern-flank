# TASK-251: Crop mid band 60–250 m: coarse GPU crop cards so fields have volume at the middle zoom

- **Status**: to playtest
- **Layers**: presentation (new `crop_far_cells.glsl` + `crop_far.gdshader` / include, a far-band owner next to `CropPlantField`, `LookPreset.vegetation()` keys, `perf_views.json`)
- **Depends on**: TASK-249 (done), TASK-250c (crop materials / colours, done)
- **Sections**: look targets docs/design/look_references.md §2–4; docs/GPU_SCATTER_PATTERNS.md §3, 4, 5, 9 (read first); ADR 0033; code (grep CODEMAP): `CropPlantField`, `CropPlantRules`, `CropStripMesh`, `VegetationRing`, `CompactedScatterLayer`, `GpuGrassField` / `GrassFar` (`grass_far_cells.glsl` = the pattern for a far compacted band), `assets/shaders/crop_cells.glsl`, `crop_compacted.gdshader`, `LookPreset.vegetation()` in src/presentation/look_preset.gd
- **Model**: opus
- **Tags**: battle-look

## Goal

A vehicle standing in a standing crop (wheat, green cereal, rape, maize) has its tracks and lower hull hidden by the crop at the middle zoom, not only near the camera: fields keep visible height out to ~250 m instead of becoming flat terrain texture at 60 m.

Human playtest 2026-12-05 (an M1A2 in a wheat field, three zoom levels, Suwałki `true`): the near crop ring ends at 60 m (plants sink over 30–60 m, TASK-249); beyond it the field is terrain texture only, so at middle zoom the tank looks like it stands on plain ground.

## Decisions (human interview, 2026-12-05)

1. **Option (b): a far band of coarse crop cards.** Rejected: a crop patch around each unit (an island in a flat field), and tinting the unit model.
2. **Reach ~250 m**: the band starts where the near ring sinks (~60 m) and ends ~250 m, fading into the terrain texture. The reach is a look-data value (`crop_far_range_m`), measured and tunable.
3. **Shape**: one wide card per ~2 m cell (`crop_far_cell_m`), taller than the near plants, following the same rows and the same colours as the terrain (crop colours and crop materials of TASK-250c). A `crop_cells`-style compute pass with frustum culling through `CompactedScatterLayer`, like `GrassFar`. Hand-over as in TASK-249: the band grows in over the same 30–60 m band while the near ring sinks (near factor + band factor = 1, like `VegetationRing.far_factor`); at its far end it sinks and blends into the terrain colour. No per-pixel alpha / dither.
4. **Scope**: standing crops only, as `CropKind` decides (stubble, ploughed, meadow get none). Grass keeps `GrassFar`. Meadows are TASK-252.
5. **Budget**: <= 0.4 ms on HIGH measured in the frame suite on a view with a crop field; the band is off below HIGH. If it does not fit, reduce density or reach before accepting. `in_forest` is already over 16.6 ms (TASK-248): this task must not make it worse beyond noise.

## Assumptions

- **[ASSUMPTION]** The placement hash / height factor / blend has a GDScript reference twin (as `CropPlantRules`), covered by fixed-value tests; the shader and the twin share the expression text where possible.
- **[ASSUMPTION]** The band is hidden inside the near ring's solid zone (< 30 m: band factor 0, the compute pass emits nothing there), so nothing is drawn twice.
- **[ASSUMPTION]** The compacted list capacity is computed from the 250 m disc (`disk_cells` of the largest reach, densest crop, + 5 sigma): no overflow trap (GPU_SCATTER_PATTERNS §3.5; the verify line must print "over capacity" 0).
- **[ASSUMPTION]** Pure look change: no GDD rule change.
- **[ASSUMPTION]** No CPU planning per chunk: the layer is a compute window around the camera, no chunks.
- **[ASSUMPTION]** Shadows: the band casts none at first; enable only what the near layer does if the measurement shows a missing ground shadow under the tank at mid zoom and the budget holds. State the decision and the measured ms in Implementation notes.
- **[ASSUMPTION]** The ground height comes from `NearHeightCache` with the lattice fallback, as the near crops do; the placement decision reads the lattice only (§6).

## Acceptance criteria (testable)

- [x] Band factor (reference twin, noise-free): 0.0 at <= 30 m, 1.0 at >= 60 m, monotonic in between (fixed values at 30, 45, 60 m); equals `1 - near factor` at every sample in 30–60 m (near + band = 1 within 1e-6, test over >= 16 distances and >= 8 noise positions).
- [x] Far end: band height factor 1.0 at <= 0.8 x reach, 0.0 at >= reach (250 m), continuous (|f(d+0.1) - f(d)| < 0.02); fixed values at 30, 60, 250 m.
- [x] Colour blend at the far end: weight 0 at <= 0.8 x reach, 1 at the reach; at weight 1 the card colour equals the terrain colour under it as `CropPlantRules.ground_colour` computes it (fixed-value test with a fixed satellite tint / crop colour).
- [x] The hand-over is per place (the 8 m noise of TASK-249 moves the band); no card is dropped by a hash switch inside the band (continuous factor).
- [x] Only standing kinds emit cards: wheat, green cereal, rape, maize > 0; stubble, ploughed, meadow = 0 (test over `CropKind` data).
- [x] Rows: card centres lie on the same row lines as the near plants (same row pitch / phase function; test that row phase of a band card equals the near plant's for the same world x/z).
- [x] Capacity >= cells of the densest 250 m disc (test, as `CropPlantField.capacity()`); the compacted draw count follows the async counts (owner uses `CompactedScatterLayer`, no `multimesh_set_buffer`).
- [x] The compute shader compiles (`get_spirv().compile_error_compute` empty), its block text equals `Std430Block.glsl()`, and the shader hash / constants match the reference twin (test).
- [x] Quality: band built only on HIGH (+ look preset `true`/crops enabled as the near layer); below HIGH no layer and no draw calls (test per level).
- [x] No CPU plan: no per-chunk `WorkerThreadPool` plan for the band (test: the owner registers no chunk layer); no-GPU fallback = nothing drawn, no error (headless test).
- [x] Reach, cell size, card height factor and density are keys in `LookPreset.vegetation()` (not constants in code); defaults: reach 250, cell 2.0, `crop_fade_from` 0.5 shared with the near ring.
- [ ] Shot check (`tools/screenshot.sh`, a tank on a wheat parcel at the three zoom levels of the human's shots): at the middle zoom the tracks and lower hull are hidden by crops (compare with `SCREENSHOT_HIDE` of the band layer); no visible band edge at 60 m or at the far end; adjacent 64 px tiles across 30–60 m and across the last 50 m of the reach differ < 3 % luminance (as the TASK-249 tile check).
- [x] Perf views: add a view `crop_field` to group `suwalki` in tools/perf_views.json with a focus over a crop parcel (candidate: green parcel (22.83, 26.65), distance ~0.35, middle zoom; check that it shows crops), because `mid` and `shore` (focus (28.0, 1.72)) may not show a crop field – state which views show crops.
- [x] Layer budget: the band's own cost <= 0.4 ms avg at `crop_field` (and at `mid` / `shore` if they show crops), by a `perf_profile.gd` row that hides the band's nodes by prefix; draw calls <= +2 per view.
- [x] `in_forest` avg is not worse than the last recorded row beyond noise (0.3 ms) and its draws do not grow.
- [x] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [x] README screenshot refreshed (`tools/readme_screenshot.sh`) and `docs/images/gameplay.png` checked.

## Playtest (for the human)

1. Suwałki `true`, an M1A2 standing in a wheat parcel: at the three zoom levels of the 2026-12-05 shots, check that at the middle zoom tracks and lower hull are hidden by the crop and the tank stands in a field with height, not on flat ground.
2. At each zoom look for a band edge: at 60 m (near ring to band) and at the far end (~250 m, into the terrain texture). None should be visible; no darker / lighter ring.
3. Pan fast and jump across the field (and turn the camera): no pop-in, no cards appearing at the screen edges.
4. Check green cereal, rape and maize parcels, and that stubble / ploughed fields get no cards.
5. Quality below HIGH: the band is absent; the game still looks consistent.

## Player manual

None (pure look change).

## Out of scope

- A crop patch around units; tinting the unit model.
- Meadow / grass beyond `GrassFar` (TASK-252).
- Terrain row parallax / row self-shadowing (a possible follow-up if (b) shows gaps).
- The near ring (TASK-249).

## Implementation notes

**What was done**

- `CropFarRules` (src/presentation/crop_far_rules.gd, reference) + `assets/shaders/crop_far_rules.gdshaderinc` (twin): one card group per 2 m cell (`crop_far_cell_m`) of a standing kind (`CropKind.PlantMesh.STRIP`: wheat, green cereal, rape, maize; stubble, ploughed, meadow none), on the near plants' row nearest the cell centre (`row_of`: row k at (k + 0.5) x the row spacing, the near rows' function), the whole card on crop interior, a `crop_far_density` roll (1.0). Factors: `band_factor` = the near ring's `far_factor` (near + band = 1 per place, the 8 m noise included), `end_factor` 1 to 0.8 x reach, 0 at the reach (250 m), `blend` = max of both complements. Fixed-value / continuity / standing-kind / row / constant tests: tests/unit/test_crop_far_rules.gd (12).
- `CropFarBand` (src/presentation/crop_far_band.gd), owned by `CropPlantField.far`: `CompactedScatterLayer` with `crop_far_cells.glsl` (block = the near crops' block + `crop_far_cell`, `crop_far`, `crop_far_card`, generated by `Std430Block`, text checked by a test) and `crop_far.gdshader` (draw; the near `crop_card.gdshaderinc`, which now takes the card length / canopy width as arguments). Capacity = disk cells of the 250 m disc + a cell (51 001; verify printed no overflow). Warm-up instance at load, no shadows, node prefix `CropsFar` (perf_profile row "crop far band"), `CROP_FAR_VERIFY=1`. HIGH only (`GraphicsQuality` feature `gpu_crops_far`) and only with a RenderingDevice: no chunk layer, no CPU plan, headless / Compatibility draw nothing (tests/unit/test_crop_far_band.gd, 5). Camera-height switch in `RealScaleVegetation.set_camera` (hysteresis on the 250 m reach).
- Look data (`LookPreset.vegetation()`): `crop_far_range_m` 250, `crop_far_end_from` 0.8, `crop_far_cell_m` 2.0, `crop_far_height_k` 1.15, `crop_far_length_k` 1.3, `crop_far_width_k` 1.1, `crop_far_density` 1.0, `crop_far_tone_end_k` 1.6, `crop_far_albedo` 1.55, `crop_far_root_darkening` 0.85; `crop_fade_from` 0.5 is shared with the near ring.
- Terrain tone: `TerrainGround.canopy_ramp_m` keeps the canopy tone full out to the band's reach (250 m) and fades it out by 400 m when `gpu_crops_far` is on (before the far macro texture's 450 m band, which bakes the ground without it). Without this the band blended at its far end into a toned colour over untoned terrain (a step).
- Perf view `crop_field` (suwalki group, focus 14.66, 28.18, yaw 30, distance 0.7: a wheat parcel filling the picture at the middle zoom); ADR 0033 addendum; docs/TOOLS.md.

**Tuning measurement** (Suwalki `true`, RX 580, 1280x720, frozen clouds; 64 px tiles, sRGB luma, delta = all crops on minus all crops hidden (`SCREENSHOT_HIDE=Crops_,CropsFar_`), distances by `SCREENSHOT_PICK`). With the near plants' albedo the band was ~-10 % (60-200 m) under the terrain, then ~-6 % after the tone change, a -6..-8 % step per tile row at the far end. `crop_far_albedo` 1.55 and `crop_far_root_darkening` 0.85 bring the band to -2..+1 % (wheat at 0.3 / 0.7 / 1.3 and the green parcel at 0.35). Steps between vertically adjacent tiles over the last 50 m: <= 2.0 % at 0.3 and 1.3, up to 3.7 % at 0.7 (two of five columns; one tile row there spans 160-230 m). Over 30-60 m: <= 3.6 % on wheat; on the green parcel (0.35) up to 7.4 %, which is the near ring itself (+6..+10 % over the toned ground at 40-50 m, the TASK-249 per-parcel canopy mismatch; the near ring alone had the same step before this task), not the band.

**Shot check** (stress crowd moved onto the harvested wheat parcel (14.66, 28.18), wrecks / craters off, `SCREENSHOT_HIDE=CropsFar_` pairs): at the middle zoom (0.7) the soldiers' boots and lower legs are hidden by the band, with the band hidden they stand on flat ground with their shadows. No band edge visible at 60 m or at the far end in the wheat shots. No tank of the crowd landed on a standing crop parcel in view (the crowd's vehicles stood on a meadow / grass parcel, unchanged), so the tank case is left to the playtest.

**Shadow decision**: none (as the near crops). The units' shadows fall onto the band's canopy; no missing ground shadow was seen in the shots.

**Band cost** (`tools/perf.sh --only="crop far band"` with `SCREENSHOT_FOCUS`, 1920x1061, HIGH/fsr2_quality; hides the nodes, the compute pass keeps running): crop_field 0.36 ms (1 draw, 68 k tris); green parcel 0.35: -0.10 ms (noise, 30 k tris); mid 0.00 ms (4 k tris); shore 0.08 ms (4 k tris); in_forest 0 k tris (0.31 ms "saved" is the view's noise: nothing drawn). Views that show crops: `crop_field` (wheat, much band), `mid` and `shore` a little (4 k tris); `in_forest`, `overview` none.

**Frame suite** (RX 580, 1920x1061, HIGH/fsr2_quality, warm; recorded run, 6aa8bcd+dirty):

| group | view | avg ms | max ms | GPU ms | draws | k tris | hitch ms | compiles |
|---|---|---|---|---|---|---|---|---|
| default_battle | overview | 7.42 | 12.63 | 6.23 | 303 | 165 | 12.63 | 0 |
| suwalki | overview | 9.02 | 14.17 | 7.77 | 374 | 408 | 14.17 | 0 |
| suwalki | mid | 15.15 | 21.18 | 13.36 | 645 | 2986 | 45.12 | 45 |
| suwalki | shore | 14.22 | 20.30 | 12.59 | 628 | 2975 | 25.55 | 0 |
| suwalki | in_forest | 18.08 | 27.68 | 16.03 | 580 | 6105 | 39.19 | 0 |
| suwalki | crop_field | 13.71 | 19.68 | 12.06 | 458 | 1814 | 36.35 | 0 |
| suwalki | first_fight | 15.94 | 25.24 | 14.07 | 605 | 2679 | 25.24 | 8 |
| suwalki | stress | 17.85 | 23.81 | 15.70 | 793 | 3916 | 83.28 | 2 |

`--compare` against ef98763+dirty: three runs; the third exited 0 (all views -0.03..-0.35 ms avg, draws +0..+8 = +2 per view for the band and its warm-up, in_forest -0.13 ms, no new compiles). Runs 1 and 2 each flagged one hitch (mid 55.0 ms in run 1, in_forest 51.1 ms in run 2; 40.8 / 39.1 ms in run 3, history 38-40 ms): a single worst frame of a jump view, not repeatable between runs; avg and draws were within limits in every run. Worth watching in the next suite runs.

**Deviations from the acceptance criteria (for the playtest)**

- Shot check: no tank of the screenshot crowd stood on a standing crop in view (its vehicles stood on a meadow parcel); hidden lower bodies were shown with soldiers in wheat. The M1A2-in-wheat case is left to the human playtest.
- Tile luminance < 3 %: the last 50 m of the reach reach 3.7 % in two of five columns at zoom 0.7; 30-60 m on wheat up to 3.6 %; on the green parcel 7.4 % at 50-60 m, from the near ring's own brightness mismatch (TASK-249), not the band.

**Known limits**

- No band without a RenderingDevice (Compatibility / headless): the near ring and the terrain carry the field there (HIGH on the target uses Forward+).
- Tramline tracks are covered by the band's wide canopy (the terrain's darker tracks show only within the near ring).
- The albedo factor is one per-band value: the band is ~2 % darker than the toned ground at 150-200 m than at 60-100 m; a distance ramp could even it out if a ring shows in play.
- The near ring's own brightness mismatch on some parcels (TASK-249) still shows at 50-60 m; the band does not add to it.
- The terrain's canopy tone now reaches 250-400 m on HIGH (fields within 400 m are a little darker than before, fading out).
