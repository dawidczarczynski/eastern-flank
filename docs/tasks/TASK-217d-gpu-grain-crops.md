# TASK-217d: Standing grain, maize and rapeseed on field parcels (GPU vegetation layer)

- **Status**: done
- **Layers**: presentation (new `GpuVegetationLayer` crop layer, shader, `CropCatalog` data, `LookPreset`, `GraphicsQuality`)
- **Depends on**: TASK-217a, TASK-217c (crop rows and parcel masks), TASK-200; needs the human's pick of a design variant (`/design-ui`)
- **Sections**: ADR 0033 (GPU vegetation framework); code (grep CODEMAP): `GpuVegetationLayer`, `GpuGrassField`, `ShrubField`, `grass_rules.gdshaderinc`, `CropCatalog`, `CropKind`, `CropLook`, `ParcelMap`
- **Model**: sonnet
- **Tags**: battle-look

## Goal

On crop parcels, close to the camera, tall crops stand as real 3D plants instead of only shader rows: wheat / rye / barley (ears and stalks), maize (leaves, cobs), rapeseed (yellow flowers), maybe potatoes / sugar beet (low leaf rosettes). Placed by the GPU in the same framework as grass and shrubs: hash of the cell, no CPU plan, no instance data. `true` preset only; HIGH only (LOW keeps shader rows).

## Decisions

- Same technique as TASK-217b: an `instant` `GpuVegetationLayer` around the camera (**[ASSUMPTION]** ring 25-40 m, fading by thinning); beyond it TASK-217c's shader rows and plain colour stay (so there is no pop: the row texture and the plant cards share colour and row direction).
- Plants stand **in the rows** of the parcel (row direction and spacing from `CropKind` / `CropLook`, the shader already has them), height and harvest state per `CropKind` from `CropCatalog` data (new fields: plant height range in metres, mesh kind, density per m of row). Balance data lives in resources, not constants.
- Cards or small meshes: a 2-3 crossed-quad stalk cluster with an ear / leaf texture per kind; maize taller (2-2.5 m) with leaves, rapeseed with a flower tone. Mesh and look follow the variant picked from `/design-ui` (no mockup exists: run it first).
- The parcel interior comes from the existing crop mask (TASK-217c); the keep-off mask keeps plants off paths, headlands and balks.
- Tractor lanes (tramlines) every N rows are left empty - a cheap realism cue.
- GDScript reference of the hash for tests (CLAUDE.md rule). Wind: a vertex sway shared with the grass if one exists.
- Budget **[ASSUMPTION]**: <= 0.6 ms GPU on the RX 580 (HIGH, field at 5-30 m), total with grass and shrubs still 60 FPS; thinning by distance bounds the vertex count.

## Design decision (2026-12-04)

Variant **B** of `/design-ui` accepted: [docs/design/crop_plants.html](../design/crop_plants.html), spec in docs/design/README.md "Crop plants". One row segment per cell (row index × 1.5 m): vertical strip card + 70° slanted card + horizontal canopy card (3 quads, alpha-tested, per-kind texture), colours from `CropKind.colour` / `harvest_tone`. Defaults taken for the open questions (the human did not decide them; change here if wrong):
- **Maize** is added as a new `CropKind` in `data/fields/crops.tres` (2.0-2.5 m, row spacing 0.75 m, broad-leaf strip, no tramlines), with a small weight taken from the other cereals; potato / sugar beet stay out of scope.
- **Stubble** gets one short card (0.12-0.18 m); ploughed and meadow get no plants.
- **Tramline spacing** is data per kind (`tramline_m`, 18 m cereals / rape, 0 = none).

## Acceptance criteria (testable)

- [x] 0 CPU plan ms and 0 per-instance data under `true` (test on `ChunkManager.stats()`).
- [x] Reference / shader twin: fixed-value test for a set of cells (position inside a row, height in the kind's range, tramline cells empty).
- [x] Per-kind data in `CropCatalog` (height range, mesh kind, density), every crop kind has it (test); rows spacing 0.3-0.75 m unchanged.
- [x] Plants only inside parcel interiors: none on paths, balks, headlands, roads (test with the parcel fixture).
- [x] 2 km jump onto fields: plants within the ring exist after the first frame.
- [x] LOW: no plants, shader rows as in TASK-217c; `balanced` unchanged.
- [x] Frame cost measured (`tools/perf.sh`) and written in Implementation notes.
- [ ] (moved to TASK-249, human 2026-12-05) Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Over fields at 3-30 m: each crop looks like itself (wheat, maize, rapeseed), plants stand in rows, tramlines visible.
2. Walk the camera from 100 m down to 3 m: plants thin in smoothly, no pop; far fields keep their row colour.
3. A tank / infantry model standing in a field is not buried or floating.
4. FPS 60.

## Player manual

None (cosmetic).

## GDD

No change.

## Out of scope

- Animated harvest, seasons, units flattening crops (a possible follow-up), balanced preset, game rules.

## Implementation notes

**Closed 2026-12-05 by the human's decision** (the crop layer is reworked by TASK-249 / 250c / 251 after the reference-shot comparison, docs/design/look_references.md): done without the frame suite gate; the open `default_battle` hitch (warm-up node, see below) and the `--record` moved to TASK-249. The jump tests of crops and grass depend on the 4 ms instant budget per frame and failed now and then under CPU load (4 of 5 green when run alone): both moved to `tests/timing_tests.txt` (run alone after the shards). README screenshot not refreshed (TASK-249 changes the look again).

Original state before closing: everything but the gate done; `tools/check.sh --full` green.

What was built (variant B, docs/design/crop_plants.html):
- Data: `CropKind` got `plant_mesh` (NONE / STRIP / SHORT_STRIP), `plant_texture` (EARS / RAPE / LEAVES / STUBBLE), `plant_height_m`, `plant_keep`, `tramline_m`; `data/fields/crops.tres` filled for every kind. New **maize** kind (2.0-2.5 m, 0.75 m rows, keep 0.85, no tramlines, weight 0.06 taken from wheat 0.24 -> 0.21 and green 0.18 -> 0.15). Only the `true` digests in test_real_parcels.gd were re-recorded (balanced unchanged).
- Rules: `CropPlantRules` (GDScript reference) + `assets/shaders/crop_plant_rules.gdshaderinc` (twin). 0.6 m world grid, **2 instance slots per cell** (slot n = n-th 1.5 m row segment whose centre is in the cell; with 1 slot ~30 % of segments were lost at 0.3-0.35 m rows). Segment stands when: crop interior at its centre and at 4 probes 1 m out (balks, borders, roads, paths), not a tramline track, keep roll. Jitter <= 15 % of spacing, height +-10 %, hashed thinning 25 -> 40 m.
- GPU layer: `CropPlantField` (layer `crop_plants`, 18 m chunks, instant `GpuVegetationLayer`, identity MultiMesh, priority -1 after shrubs/grass), `CropStripMesh` (3 quads), `CropTexture` (procedural atlas), `crop_plants.gdshader` (alpha-tested, Wind, cloud shadow). `GraphicsQuality` feature `gpu_crops` (HIGH). Terrain shader darkens the same tramline strips (`crop_tram*`, `true` + `gpu_crops` only). A permanent warm-up node compiles the crop pipeline at load. ADR 0033 addendum, ARCHITECTURE "Real-scale vegetation" paragraph.
- Tests: test_crop_plant_rules.gd (14, incl. per-row coverage >= 0.95), test_crop_plant_field.gd (8), 2 km jump in test_real_scale_suwalki.gd.

Frame suite (RX 580, HIGH, warm), crops on, 2026-12-04:

| group | view | avg ms | max ms | GPU ms | draws | k tris | hitch ms | compiles |
|---|---|---|---|---|---|---|---|---|
| default_battle | overview | 6.59 | 6.76 | 5.96 | 299 | 129 | 18.82 | 0 |
| suwalki | overview | 7.99 | 8.21 | 7.35 | 369 | 377 | 8.27 | 0 |
| suwalki | mid | 14.47 | 14.86 | 13.82 | 689 | 3185 | 38.71 | 51 |
| suwalki | shore | 13.95 | 14.19 | 13.32 | 695 | 3305 | 22.73 | 0 |
| suwalki | in_forest | 17.92 | 18.52 | 17.20 | 649 | 6485 | 37.40 | 0 |
| suwalki | first_fight | 13.91 | 28.68 | 13.16 | 587 | 2634 | 32.16 | 8 |
| suwalki | stress | 15.23 | 15.58 | 14.48 | 810 | 3588 | 94.62 | 2 |

Same tree with `gpu_crops` off (A/B): default_battle hitch 6.85, mid 13.77 ms / 679 draws, shore 13.54, in_forest 17.24, first_fight hitch 32.44. Crop cost: mid +0.70 ms, shore +0.41, in_forest +0.68 ms avg (under 0.6 ms budget only in shore; the gate's 0.5 ms is against the last record, where the views pass: +0.30 / 0.00 / +0.02 ms because of a drift down since). Compile regression (+12 in mid) fixed by the warm-up node.

`--compare` exits 3 on two lines:
- **suwalki first_fight** hitch 32.2 vs recorded 25.6 - **not this task**: 32.4 with crops off on the same tree (drift since the dirty-tree baseline faa6e7d+dirty).
- **default_battle overview** hitch 18.8-19.5 vs 7.2 - **this task**: 6.8 with crops off (two runs each way). Before the warm-up node it was 8.2, so the likely cause is the warm-up node compiling the crop pipeline in a settle frame (hypothesis: the suite's default group runs with the user's saved scale preset, not `balanced` - not verified). Options: compile it during the loading screen (before the timed frames), drop the warm-up and accept the +12 compiles in `mid`, or accept the one-time ~19 ms load frame. Not recorded (`--record` not run), README screenshot not refreshed yet.

Known limits: maize leaves look a bit flat ("pancake") up close; plant tone has no satellite tint / mottling of the terrain, so a slight tone step at 25-40 m is possible; the 1 m border is decided by 5 m parcel texels.
