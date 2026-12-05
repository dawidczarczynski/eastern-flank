# TASK-250b: Per-parcel variation – hashed tone shift, soil patches, tramlines, headlands and entrance gaps

- **Status**: to playtest
- **Layers**: presentation (terrain shader `terrain_material.gdshaderinc`, `TerrainGround`, `ParcelMap`, `TerrainMacro` bake), data (variation parameters in `CropCatalog`)
- **Depends on**: TASK-250a (hard)
- **Sections**: look targets per camera height docs/design/look_references.md (human references 2026-12-05); ADR 0031 (satellite layer), TASK-200 / TASK-217c / TASK-235 notes; docs/GPU_SCATTER_PATTERNS.md only if a hash helper is shared; code (grep CODEMAP): `ParcelMap`, `CropKind`, `CropLook`, `TerrainGround`, `TerrainMacro`
- **Model**: opus
- **Tags**: battle-look
- **Split from**: TASK-250

## Goal

From 20 to 600 m every parcel looks like its own field: different tone, soil and moisture patches, wheel tracks, a headland with turned rows and a grass margin, and a tractor entrance – instead of one flat colour plate (look_references.md heights 2–5).

## Decisions

- 2026-12-05: parcel colour = crop palette (250a) + hashed per-parcel tone and saturation shift from the parcel id. No satellite average inside parcels.
- 2026-12-05: all four variation features are in: moisture/soil patches (5–50 m noise), tramlines/wheel tracks, headland strip with turned rows plus grass margin, tractor entrance gaps.
- 2026-12-05: the shader hash has a GDScript reference twin (CLAUDE.md) and a test.
- 2026-12-05: the far `TerrainMacro` bake carries the new detail so near and far agree.
- 2026-12-05: budget share 0.1 ms avg per view (of 0.3 ms for the whole look change); draws unchanged, no new pipeline compiles in play.

## Acceptance criteria (testable)

- [ ] GDScript reference of the per-parcel hash (parcel id -> tone shift, saturation shift) in `CropLook`; deterministic: same id gives same value, shifts stay within the bounds stored in `CropCatalog` (numbers in the test); two neighbouring parcels with different ids differ by at least a stated minimum in at least 90 % of pairs on the Suwałki map.
- [ ] A test compares the reference with the shader output for sample ids (shader-reference test pattern of TASK-217).
- [ ] Soil/moisture patches: 5–50 m noise modulates tone inside a parcel; reference function tested for amplitude bounds and scale (period within 5–50 m).
- [ ] Tramlines: parallel tracks along the row direction at the spacing stored in data; reference tested (spacing, width, none on meadow if so specified in data).
- [ ] Headland: strip of the stated width at the parcel edge with rows turned 90 degrees, plus a grass margin; tractor entrance gap(s) per parcel chosen from the parcel hash; reference tested (width, gap count within bounds, deterministic).
- [ ] Inside-parcel luminance variance at the 5–50 m scale in the fixed `at:20;22;30;4` shot is above a threshold taken from the measurement (current value ~0; measure before and after and write both numbers in Implementation notes). Test via screenshot pixel statistics if feasible, otherwise a shader-reference test of the same variance on the reference function.
- [ ] The far `TerrainMacro` bake carries tone shift, patches and headlands: a test (or pixel stat) shows near and far mean luminance of a sample parcel within a stated tolerance.
- [ ] No parcel edge gets blurred: parcel boundaries stay crisp (existing `ParcelMap` tests pass).
- [ ] Frame suite gate (this task's budget: <= 0.1 ms avg per view at `mid`, `shore`, `overview` from `tools/perf_views.json`; draws unchanged; no new pipeline compiles in play): `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Camera 300–600 m over farmland: fields read as different fields, with patches, tracks and headlands, not flat colour plates. Compare with the reference shot.
2. Camera 15–50 m: tramlines, headland rows and entrance gaps are visible and not noisy.
3. Pan across many parcels: neighbours differ in tone, the same parcel stays stable when the camera moves.

## Player manual

none

## Out of scope

- Per-crop materials, normals, roughness, ground texture variants (250c).
- Satellite colour averaging inside parcels.
- 3D vegetation (TASK-217d, 249, 251), geometry changes, far landscape (TASK-253).

## Implementation notes

**What was done** (`true` look only; `balanced` keeps its old shader path untouched):
- New include `assets/shaders/parcel_variation.gdshaderinc` (32-bit integer hash `pv_hash`, per-parcel shift, 5–50 m value-noise patches, tramline factor, entrance gaps). It is included by `terrain_material.gdshaderinc`, so the ground and the far `TerrainMacro` bake use it, and by `crop_plants.gdshader`, so the standing crops take the same shift and patches as the ground under them. The old `parcel_brightness` / `parcel_hue` jitter and the 60 m world-space mottle are replaced under `true`.
- GDScript twins in `CropLook`: `parcel_hash`, `hash01`, `parcel_shift`, `apply_shift`, `lattice`, `value_noise`, `patch_factor`, `tram_factor`, `in_entrance`, `entrance_centres`, `edge_zone`, `row_across`, `margin_weight`, `headland_factor` (now driven by footprint, not camera distance), and `bind_variation`.
- Data in `CropCatalog` / `data/fields/crops.tres` (rule 5): `tone_shift` 0.10, `saturation_shift` 0.15, `patch_amplitude` 0.20, `patch_periods_m` (11, 37), `patch_coarse_share` 0.6, `headland_m` 6, `headland_tone` 0.82, `margin_m` 1.2, `margin_colour`, `entrance_m` 7, `entrance_cell_m` 220, `entrance_chance` 0.7, `entrance_colour`. `LookPreset` lost `mottle`, `mottle_period_m` and `headland_m` / `headland_dark` / `headland_fade_m` (all in the catalog now). Tramline spacing stays `CropKind.tramline_m` (meadow / maize / stubble / plough: 0). Track width and gauge stay in `LookPreset.vegetation()`, shared with `CropPlantRules`.
- **Real parcels**: `parcel_label` now also returns the edge line: along-edge coordinate, edge kind and direction code. Next to the exact edge:
  - a grass margin (0–1.2 m);
  - the headland (to 6 m) with rows measured from the edge (rows along the edge), its tone 0.82, and no stripes or tramlines;
  - on track edges, a 7 m entrance gap of bare soil through margin and headland. There is one gap at a hashed place in the middle half of each 220 m stretch, kept with chance 0.7. The hash uses parcel id, edge direction and stretch index. Both gap ends and the headland-depth cutoff are smoothed over ±0.5 × footprint, and the gap fades where a pixel covers half its smaller size (review fix).
- The zone logic lives in include functions that the material only calls: `pv_entrance_weight`, `pv_headland_weight`, `pv_margin_weight`, `pv_headland_keep` and `pv_headland_rows`. Each has a `CropLook` twin of the same shape (`entrance_weight`, `headland_weight`, `margin_weight`, `headland_keep`, `edge_zone`).
- The fade thresholds (patch 0.25 / 0.5, tram 0.35 / 0.7, margin 2× / 4×, headland and gap 0.5× / 1×, zone step 0.5 × footprint) are a named `PV_*` const block, twinned as `CropLook.AA_*`. They are anti-aliasing tuning, not balance, so they are not catalog data.
- Zone steps are anti-aliased by the pixel footprint. The margin fades only beyond a 2.4 m footprint, the headland tone beyond 3 m, and the patch octaves beyond a quarter of their period. Tramlines fade to their **mean** factor rather than to 1. Together this keeps the macro bake (2 m texels) and the near ground in agreement.
- **Parcel edges**: kind and id lookup is unchanged, so edges stay as crisp as before. `test_real_parcels` and `test_cover_look` pass.

**Tests**: `tests/unit/test_parcel_variation.gd` (13). It covers:
- shift bounds (tone ≤ 0.12, saturation ≤ 0.2), determinism and spread;
- fixed hash values from an independent Python uint32 implementation, including negative lattice coordinates;
- include constants and hash steps (regex), and that both shaders include it and compile (uniform list);
- catalog values bound to the material;
- **Suwałki neighbours: 9405 of 9981 pairs with different ids differ by ≥ 25 % of the tone or saturation bound (94.2 % ≥ 90 %)**;
- patch amplitude and scale: smooth at 1 m, uncorrelated at 60 m, faded at a coarse-period footprint;
- tramlines: 18 m period, 1.8 m gauge, track width 0.5·0.45 + 0.25·row ×2 (±3 cm); none at `tramline_m` 0; far = mean;
- headland and margin zones, turned-row coordinate, tone near = bake, faded when a pixel covers the strip;
- the shader's zone code is checked against the twins (review fix): `PV_*` anti-aliasing constants equal `CropLook.AA_*`; each zone function's smoothstep arguments and thresholds, the track-only gate and the headland-row condition are matched as text; the material's calls and its margin / headland / entrance compositing are matched as text;
- entrance gaps soft: 0.5 at the gap end and at the headland depth, a ramp inside, 0 on plain and hedge edges, kept at the 2 m bake footprint, gone at a gap-sized footprint;
- entrance gaps: width 7 m ±0.1 at 5 cm scan, count ≤ ceil(300/220)+1 per 300 m edge, mean ≈ chance × length / cell, deterministic;
- **near (0.1 m footprint) vs far bake (2 m) mean parcel luminance within 2 %** for three ids, with tone, patches, tramlines, headland and margin.

`test_crop_look` and `test_crop_plant_field` were updated for the moved data.

**Variance** (acceptance criterion 6):
- Reference function: inside-parcel relative luminance std at 5–50 m was 0 before (one colour per parcel on the reference; the old 60 m mottle sat outside the band) and is **0.057** after. The test threshold is 0.045.
- Screenshot `at:20;22;30;4` (Suwałki, `true`), relative std of 8 px cell-mean luminance inside two parcel interiors: 0.097 → 0.112 (field bottom centre, px 430–690 × 570–636) and 0.150 → 0.167 (plough left, px 20–230 × 470–600).
- Screenshot, p25 over 64 px windows of rows 320–640: 0.134 → 0.141.
- The screenshot numbers are small because rows, lighting and texture already add variance at that scale. The task's "~0" holds for the reference, not for screen pixels.

**Frame suite** (RX 580, D3D12, HIGH/fsr2_quality, 1920x1061, warm). The parent tree (HEAD a2a9960 with this task's files reverted) was measured in the same session:

| view | parent avg ms | this task, run 1 | this task, run 2 (recorded) | draws parent / task | compiles |
|---|---|---|---|---|---|
| default_battle overview | 6.67 | 6.50 | 6.53 | 299 / 299 | 0 / 0 |
| suwalki overview | 8.12 | 8.01 | 8.15 | 369 / 369 | 0 / 0 |
| suwalki mid | 14.72 | 14.66 | 14.82 | 689 / 689 | 51 / 51 |
| suwalki shore | 14.25 | 14.00 | 14.16 | 695 / 695 | 0 / 0 |
| suwalki in_forest | 18.03 | 18.07 | 18.35 | 649 / 649 | 0 / 0 |
| suwalki first_fight | 14.06 | 14.07 | 14.34 | 587 / 587 | 8 / 8 |
| suwalki stress | 15.78 | 15.58 | 15.76 | 811 / 810 | 2 / 2 |

- **Against the parent**: mid / shore / overview stay within the 0.1 ms budget (−0.06 / −0.25 / −0.11 on run 1, +0.10 / −0.09 / +0.03 on run 2: noise). Draws and compiles are unchanged.
- **`--compare` against the last recorded row (faa6e7d)**: run 1 exited 0 (mid +0.49). Run 2 exited 3 (mid +0.65; a one-off default_battle hitch of 24.4 ms on the untouched `balanced` scene). The parent tree also exits 3 (mid +0.55, draws +10 / +16 / +17 at mid / shore / in_forest). That regression is TASK-217d's unrecorded GPU crops (gate moved to TASK-249), not this task.
- Run 2 is recorded in `docs/perf/history.csv` (a2a9960+dirty).

**Deviations**:
- Procedural (non-real) parcels get tone, saturation, patches, tramlines and the old binary headland next to balks with the new tone. They get no turned rows, no margin and no entrance gaps: the shader has no edge distance there.
- 3D standing crops (≤ 40 m) still stand in rows across the headland (geometry is out of scope). Only their colour follows the shift and patches.
- **Criteria 2 and 7 are checked against the reference and the shader source, not against GPU output.** Criterion 2 (shader vs reference) is checked through constants, hash steps and zone expressions matched as text, plus fixed values from an independent implementation. Criterion 7 (near vs far through the macro bake) is checked on the GDScript reference at the near and the bake footprint. Headless tests cannot read rendered pixels, and no GPU pixel comparison of macro on / off was run.
- README screenshot re-rendered. The default battle uses `balanced`, so it is unchanged in look.
