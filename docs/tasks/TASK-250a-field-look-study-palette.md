# TASK-250a: Field look study and palette pass – muted regional colours, material variants picked by the human

- **Status**: done
- **Layers**: data (`CropCatalog` / `CropLook` colours), docs (reference photos, proposal sheet); no shader or geometry change
- **Depends on**: TASK-200 (done), TASK-217c (done)
- **Sections**: look targets per camera height docs/design/look_references.md (human references 2026-12-05); ADR 0031 (satellite layer), TASK-200 notes; code (grep CODEMAP): `CropCatalog`, `CropKind`, `CropLook`
- **Model**: sonnet
- **Tags**: battle-look
- **Split from**: TASK-250 (250a palette + study, 250b per-parcel variation, 250c per-crop materials + ground variants)

## Goal

Fields get a muted, measured NE Poland (Suwałki) palette instead of chocolate plough and lime green, and the human picks the field-material look that 250c will implement.

## Decisions

- 2026-12-05: TASK-250 split into 3. This task is data and docs only.
- 2026-12-05: the palette is verified against 4–6 regional reference photos that the human supplies or approves; they go to `docs/design/reference/` only if their licence allows it (ADR 0039: CC0 / CC-BY, credited); otherwise keep links and the measured values only. The human's game reference shots (docs/design/look_references.md) set the overall tone: olive / ochre meadows, grey-green green crops, pale straw stubble, plough grey- to red-brown with clods.
- 2026-12-05: the look study is rendered from the game (`tools/screenshot.sh`), not drawn; the human picks one variant before 250c starts.
- 2026-12-05: ADR 0039 (open assets first): the variants in the study use downloaded CC0 / CC-BY photoscans (plough, stubble, soil, meadow) where one fits; a procedural variant says which sources were searched.
- 2026-12-05: out of scope: 3D vegetation (TASK-217d, 249, 251), geometry, far landscape (TASK-253).

## Steps

1. **First step: ask the human for 4–6 regional reference photos** (NE Poland / Suwałki fields: ploughed, stubble, green and ripe cereal, rapeseed, meadow, ideally from the air or oblique) and put the approved ones in `docs/design/reference/`. Do not start the palette before they exist.
2. Measure HSV ranges per crop kind from the photos; write them in `docs/design/reference/README.md`.
3. Change the `CropCatalog` / `CropLook` colours (data in `data/fields/crops.tres`) to fit: plough grey-brown with light dry clods, green cereal muted (no lime), saturation capped.
4. Render the look study: `SCREENSHOT_SCENARIO=suwalki_battle SCREENSHOT_SCALE_PRESET=true SCREENSHOT_MIN_DISTANCE=0.08 SCREENSHOT_SHOTS="at:20;22;30;4,at:20;22;30;1,at:20;22;30;0.3,at:20;22;30;0.1"` (look_references.md heights 4, 3 and 2: from ~600 m down to ~15 m). Build a sheet of 4–6 field-material variants (plough, harrowed, stubble, green cereal, ripe cereal, rapeseed, maize, meadow – each with 2–3 options for furrow / row treatment, composited or mocked up from the renders) in `docs/design/proposals/field-materials.png` plus a short `.md` describing each variant.
5. The human picks one variant per crop kind (or one overall); record the pick under Decisions below. 250c implements only that pick.

## Human's pick (2026-12-05)

The agent's recommendation in docs/design/proposals/field-materials.md, accepted as is:

| Kind | Variant | Material |
|---|---|---|
| Ploughed | **B1** photoscan furrows | Poly Haven `farm_furrows` (albedo + normal + roughness), UVs turned to the parcel's row direction, anti-tiling, fading to the palette from ~60 m |
| Stubble | **B2** photoscan soil + procedural rows | `dry_mud_field_001` with procedural straw lines (spacing from data) |
| Maize, rapeseed, green and ripe cereal (wheat) | **B2** | `farm_soil` between the procedural rows; tramlines from data |
| Meadow | **A** procedural / existing | the existing CC0 grass ground layers; 2–3 variants per layer (250c) and mown stripes (250b) |

## Acceptance criteria (testable)

- [x] `docs/design/reference/` holds 4–6 human-approved reference photos and the measured HSV ranges per crop kind.
- [x] A test asserts every `CropCatalog` colour lies inside the HSV range derived from them.
- [x] A test asserts the saturation cap for all crop colours (value from the measurement, written in the test comment).
- [x] A test asserts the plough colour is grey-brown (hue / saturation range from the photos) and no crop colour is lime green (hue/saturation bound) or red-brown plough.
- [x] `docs/design/proposals/field-materials.png` shows 4–6 variants at ~20 / 50 / 300 m, rendered from the game, and the human's pick is recorded in Decisions.
- [x] Existing `CropCatalog` / `CropLook` tests still pass (adjust expected colours only, with the reason noted).
- [x] Frame suite gate: data-only colour change, draws unchanged, so the gate does not apply; if a draw or shader change slipped in, run `tools/perf.sh --suite --compare` (exit 0), `--record`, commit `docs/perf/history.csv` and put the rows in Implementation notes.

## Playtest (for the human)

1. Camera 300–600 m over farmland: plough reads grey-brown, cereal muted green, no lime green or chocolate fields. Compare with the reference photos.
2. Camera 15–50 m: the same colours hold up close and next to forest and grass.
3. Open the proposal sheet and pick the field-material variant for 250c.

## Player manual

none

## Out of scope

- Per-parcel variation, tracks, headlands (250b); materials, normals, texture variants (250c).
- Using satellite colour averages inside parcels (decided against).
- 3D vegetation, geometry, far landscape.

## Implementation notes

- **Reference photos** (docs/design/reference/, README with authors and licences): 9 committed CC0 / CC BY photos from Wikimedia Commons (7 from Podlaskie / Suwalszczyzna, rapeseed and a ripe wheat in sun from the Opole region: no usable NE-Poland CC0 / CC BY photo of either was found) and 3 linked-only CC BY-SA ones (two ploughed fields, a Masurian drone view), approved by the human 2026-12-05. 14 measured regions in `regions.json`.
- **Tool**: `tools/reference_colours.sh` (`reference_colours.gd` pure, `_main.gd` runner; `test_reference_colours.gd`, 6 tests): HSV p10 / p50 / p90 per region (hue around the circular mean, pixels under s 0.08 have no hue), per-kind ranges, `measured.json`, overlays with the rectangles (checked; the Rajsk, maize and aerial rectangles were tightened after the first overlays). TOOLS.md entry.
- **Measured ranges** (hue / saturation): green 0.152–0.228 / 0.34–1.00, wheat 0.069–0.131 / 0.34–0.80, maize 0.209–0.294 / 0.30–1.00, stubble 0.097–0.124 / 0.29–0.43, rape 0.140–0.208 / 0.78–1.00, meadow 0.124–0.220 / 0.37–0.79, ploughed 0.071–0.098 / 0.31–0.58. Value is exposure, not albedo: not tested.
- **Palette** (`data/fields/crops.tres`, HSV of colour): wheat 0.10/0.58/0.80, green 0.18/0.46/0.72, maize 0.24/0.55/0.36, stubble 0.11/0.30/0.82, ploughed 0.08/0.38/0.58, meadow 0.195/0.56/0.50, rape unchanged (flowering, measured p50 s 0.97); furrows and harvest tones moved with them. `REAL_SIZE_FIELDS.saturation` 1.2 -> 1.0 (the catalog carries the measured saturation; `test_crop_look` asserts 1.0 now, was > 1.0). Constraints kept: every pair of crop colours >= 0.15 apart (test_real_parcels; closest now wheat / green 0.159), balk lighter than every crop (stubble value 0.88 -> 0.82 for it).
- **Test** `test_crop_palette.gd`: plant and furrow colour inside the kind's measured hue (± 0.02) and saturation (± 0.08); saturation cap 0.7 for every colour but flowering rape; no lime (h 0.22–0.30 and s > 0.6); plough hue >= 0.06 and s <= 0.5.
- **Look study**: docs/design/proposals/field-materials.md – palette before / after at ~600 / 150 / 45 m (same `at:` shots), Poly Haven CC0 candidates (`farm_furrows`, `farm_soil`, `dry_mud_field_001`, `grass_ground`, `sparse_grass`; ambientCG has no plough / stubble scans) as colour-matched tiled patches, variants A / B1 / B2. **Deviations**: a Markdown page with images instead of one `field-materials.png`; the material variants are tiled-texture mock-ups, not in-game renders (only the palette is rendered). Finding: a 2 m scan repeats as a grid over 25 m, so scans cover 0–20 m and need anti-tiling plus 250b's 5–50 m variation.
- **Frame suite**: data-only (colours and one uniform value), no draw or shader change: gate not run. README screenshot unchanged: the default battle uses `balanced`, which does not read the catalog colours.
