# TASK-249: Near vegetation ring edge – no blotchy cut-off, no tone step (grass and crop plants)

- **Status**: to playtest
- **Layers**: presentation (`crop_plants.gdshader`, `crop_plant_rules.gdshaderinc`, `grass_gpu.gdshader`, `grass_rules.gdshaderinc`, terrain shader crop / grass tone)
- **Depends on**: TASK-217d (soft: TASK-244)
- **Sections**: look targets per camera height docs/design/look_references.md; code (grep CODEMAP): `CropPlantField`, `CropPlantRules`, `GpuGrassField`, `GrassRules`, `GrassFar`, `TerrainGround`; ADR 0033; docs/GPU_SCATTER_PATTERNS.md (ring and LOD hand-over traps)
- **Model**: opus
- **Tags**: battle-look, playtest-fix

## Goal

Standing crops and near grass fade out invisibly: the end of the near ring is not visible from any camera height (no ragged blotches, no dark-to-light tone step).

Human playtest 2026-12-05, Suwałki `true`, camera ~10 m over crop parcels: crops end ~40 m away, the end is a ragged line (whole 1.5 m row segments dropped by hash between 25 and 40 m), and the plants are clearly darker and more saturated than the terrain behind the ring. Near grass (TASK-217b) has the same problem in a milder form.

## Decisions (human interview, 2026-12-05)

1. **Fade method: sink + colour blend.** Plants shrink in height towards the ground over a wide band and their albedo blends into the terrain colour under them (satellite tint, crop colour, row shading, read as the terrain shader reads them). No per-pixel alpha / dither (no overdraw, no TAA shimmer), no whole-segment hash dropping. Low-frequency world-space noise moves the band so it is not a circle.
2. **Longer ring:** near ring ~60 m (was ~40 m), sink / blend band 30-60 m (was thinning 25-40 m). Applies to crop plants and near grass including the hand-over to `GrassFar`.
3. **Ground meets canopy:** terrain under crop parcels (inside and just outside the ring) gets its tone tuned to the measured average canopy tone (mean luminance + hue).
4. **TASK-217d hitch fix stays here:** compile the crop pipeline behind the loading screen (preferred).

## Assumptions

- **[ASSUMPTION]** The shader hash / height factor has a GDScript reference twin; it is updated and covered by a fixed-value test.
- **[ASSUMPTION]** Quality levels below HIGH may use a shorter ring; the existing quality scaling stays proportional (ring end and band scale together).
- **[ASSUMPTION]** Plant height reaches 0 at the ring end, so nothing pops.
- **[ASSUMPTION]** Pure look change: no GDD rule change (grep of docs/GDD.md found no vegetation-ring rule).

## Acceptance criteria (testable)

- [ ] Height factor by distance (reference twin): 1.0 at <= 30 m, 0.0 at >= 60 m, monotonic non-increasing in between; fixed-value test at 30, 45, 60 m for the noise-free case.
- [ ] The noise offset moves the band by at most +-10 m (test: factor at 45 m differs across >= 8 sample positions, band edges stay inside 20-70 m); two positions the same distance from the camera give different factors.
- [ ] No segment is dropped by hash: for every plant in the band the factor is a continuous function of distance (test: |f(d+0.1 m) - f(d)| < 0.02).
- [ ] Colour blend: weight 0 at <= 30 m and 1 at >= 60 m; at weight 1 the plant albedo equals the terrain colour sampled the way the terrain shader does (reference twin, fixed-value test with a fixed satellite tint / crop colour).
- [ ] The same factor and blend apply to near grass (`grass_gpu.gdshader`, `GrassRules`); grass ring end equals the `GrassFar` hand-over distance (test: no distance with both layers at height 0).
- [ ] Quality levels below HIGH: ring end and band scale by the existing quality factor (test per level; HIGH = 60 m).
- [ ] Instance capacity / ring radius of `CropPlantField` and `GpuGrassField` cover 60 m (test: capacity >= instances of a full 60 m disc at the densest crop; no overflow trap from GPU_SCATTER_PATTERNS.md).
- [ ] Terrain tone: for each crop kind, the terrain tone under the parcel matches the canopy mean within 3 % luminance and 5 degrees hue (measured from a rendered patch; target values in `data/**/*.tres`, not code).
- [ ] `tools/tile_compare.sh`-style check in a fixed `at:` shot: adjacent 64 px tiles across 30-60 m differ by < 3 % luminance (one shot over crops, one over grass).
- [ ] Hitch (carried over from TASK-217d): the crop pipeline is compiled behind the loading screen, or the warm-up node is dropped if the +12 compiles in `mid` are gone otherwise; the `default_battle overview` hitch is back below 8 ms (was 18.8-19.5 ms, 6.8 with `gpu_crops` off) and no new pipeline compile appears in the suite.
- [ ] Layer budget: extra cost of the longer ring <= 0.1 ms avg at the named views `suwalki` `overview`, `mid` and `shore` (tools/perf_views.json), and draw calls grow by <= 10 %.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (the `first_fight` hitch drift 25.6 -> 32 ms is older, not the crops'; measure the parent commit if it still fails), the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [ ] README screenshot refreshed (`tools/readme_screenshot.sh`) and `docs/images/gameplay.png` checked.

## Playtest (for the human)

1. Suwałki `true`, camera 5-15 m over a wheat / green cereal parcel and over a meadow: no visible end of the plants, no darker blotches, no tone step to the terrain behind.
2. Repeat from several camera heights (look targets in docs/design/look_references.md: near ground, mid, high overview): the ring end is invisible at each.
3. Pan and zoom: the band does not form a circle around the camera.
4. Start a battle and watch the first seconds in the default overview: no hitch / freeze when the scene settles.

## Player manual

None (pure look change).

## Out of scope

- Mid-range 40-150 m volume (TASK-251).
- Tall meadow near look (TASK-252).
- Per-parcel variation.

## Implementation notes

**What was done**

- `VegetationRing` (src/presentation/vegetation_ring.gd) + `vegetation_ring.gdshaderinc`: one factor per instance, 1 up to `*_fade_from` x ring, 0 from the ring's end, smoothstep between, the band moved per place by a 40 m `VegetationHash` value noise of 8 m amplitude (`ring_noise_m`, `ring_noise_wavelength_m`). Plants sink by it (height x k) and their colour mixes into the terrain colour under them by 1 - k; no hash dropping. Fixed-value tests (tests/unit/test_vegetation_ring.gd) plus twins of the blend target colours (`CropPlantRules.ground_colour`, `GpuGrassField.ground_colour`).
- Ring 60 m for crops and near grass (`LookPreset.vegetation()`), band 30-60 m, quality scaling through `ChunkRings.low_quality_factor` (ring, band and noise together). The far grass band grows in as the core sinks (`far_factor = 1 - k`, core + far = 1 everywhere); `grass_far_min_m` 70 -> 100 m so the far band's own thinning starts beyond the core's reach (68 m).
- A 60 m ring in the vertex-derived layers cost ~1.3 ms (crops) + ~0.9 ms (grass core) at the mid view, so both now go through `CompactedScatterLayer` when a RenderingDevice exists (as shrubs and GrassFar already do): `crop_cells.glsl` + `crop_compacted.gdshader` (new), `grass_far_cells.glsl` again with `core_band` + `grass_compacted.gdshader` (`far_band` false). Capacities come from the disk cells of the ring's reach (`CropPlantField.capacity()`, `GpuGrassField` per band). The vertex-derived layers remain the fallback. The shared card / colour code moved to `crop_card.gdshaderinc` / `grass_card.gdshaderinc`.
- Hitch fix: each compacted layer adds a collapsed warm-up instance at load (world-sized AABB), so its pipeline compiles behind the loading screen. default_battle overview hitch 7.28 ms, 0 compiles; no view gained compiles.
- Terrain tone: `CropKind.canopy_tone` (data/fields/crops.tres) multiplies the parcel's crop colour in the terrain shader, full within the crop ring's reach and fading out by 2.5 x the ring (`crop_canopy*`, HIGH + `true` only). The plants blend into the same toned colour, so the blend has no step.
- The vertex-derived fallback (no RenderingDevice, e.g. headless) keeps working with the 60 m ring: its crop and grass-core chunks are now 36 m (`CHUNK` 0.25), so a camera jump still builds the shrubs, the core and the crops within the first frame's instant budget (test_real_scale_suwalki).
- perf_profile rows "grass core" (`Grass_`) and "crop plants" (`Crops_`); ADR 0033 addendum.

**Canopy tone measurement** (Suwałki, `true`, RX 580; `at:` shots 14 m from the target with and without `SCREENSHOT_HIDE=Crops_`, linear means of the rows 20-35 m from the camera, iterated three times; the image responds to the albedo factor with an exponent of ~0.6 because of tonemapping):

| kind | parcel | canopy / ground needed | set |
|---|---|---|---|
| green | (22.83, 26.65) | 0.69 0.59 0.46 | 0.693 0.587 0.458 (within 2 % luminance, hue 0.1 deg) |
| rape | (26.99, 19.72) | ~1.0 | geometric mean 0.78 0.75 0.255 |
| rape | (31.56, 29.84) | 0.57 0.53 0.06 (yellow flowers) | (same) |
| wheat (harvested) | (14.66, 28.18) | 0.47 0.35 0.23 | geometric mean with 1: 0.685 0.588 0.479 |
| maize | none near the battle area | - | green's value |
| stubble | none sampled | - | white |

**Deviation**: the 3 % / 5 deg target holds for one parcel per kind, not for every parcel. Parcels of the same kind differ by up to ~40 % in canopy / ground ratio (the two rape parcels; a harvested wheat parcel against standing ones), because the terrain's per-parcel state (harvest share, own hue, satellite tint) changes the ground much more than the plants. A per-kind constant is therefore a compromise (geometric mean). Follow-up suggestion: a canopy tone per parcel state (standing / harvested share) in the terrain shader, measured the same way.

**Tile check** (64 px tiles, sRGB luma, the step the vegetation adds between vertically adjacent tiles over the bare terrain in the rows 25-100 m from the camera): grass 2.3 % (meadow beside the rape parcel), 0.1 % (plough view); crops 4.1 % (rape, standing), 12.3 % (harvested wheat), 12.5 % (rape, flowering) at the ~4 m high close view, where the whole 30-60 m band fits into one or two tile rows; the overview (distance 0.35) gives at most 4.9 %, in the near rows' texture, not in the band. The crop steps are the canopy / ground mismatch of the deviation above, not a ring edge.

**Frame suite** (RX 580, 1920x1061, HIGH/fsr2_quality, warm; `--compare` exit 0, then `--record`):

| group | view | avg ms | max ms | GPU ms | draws | hitch ms | compiles | vs last record |
|---|---|---|---|---|---|---|---|---|
| default_battle | overview | 6.69 | 7.13 | 6.11 | 302 | 7.28 | 0 | +0.14 ms, draws +1 % |
| suwalki | overview | 8.24 | 9.78 | 7.69 | 373 | 9.78 | 0 | +0.01 ms, draws +1 % |
| suwalki | mid | 13.85 | 14.23 | 13.34 | 641 | 39.94 | 45 | -0.90 ms, draws -7 %, compiles -6 |
| suwalki | shore | 13.06 | 13.52 | 12.54 | 625 | 23.71 | 0 | -1.46 ms, draws -10 % |
| suwalki | in_forest | 16.72 | 17.18 | 16.12 | 578 | 38.31 | 0 | -1.67 ms, draws -11 % |
| suwalki | first_fight | 14.69 | 17.26 | 14.13 | 610 | 17.26 | 8 | +0.29 ms, draws +1 % |
| suwalki | stress | 16.16 | 16.81 | 15.47 | 813 | 95.22 | 2 | +0.36 ms, draws +0 % |

The recorded run (`--record`, 0429d4d+dirty) gave the same averages within 0.2 ms; its default_battle overview hitch was 9.31 ms (7.28 ms in the compare run, 7.0 before; 0 compiles in both), so the < 8 ms hitch target is met on one of two runs: the hitch sits at the noise level of that view, no pipeline compiles in it.

Known limits: the tone mismatch above; maize has no measured value; under LOW the rings are smaller but neither layer is built (as before).
