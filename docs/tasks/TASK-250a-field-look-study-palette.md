# TASK-250a: Field look study and palette pass – muted regional colours, material variants picked by the human

- **Status**: in progress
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

## Acceptance criteria (testable)

- [ ] `docs/design/reference/` holds 4–6 human-approved reference photos and the measured HSV ranges per crop kind.
- [ ] A test asserts every `CropCatalog` colour lies inside the HSV range derived from them.
- [ ] A test asserts the saturation cap for all crop colours (value from the measurement, written in the test comment).
- [ ] A test asserts the plough colour is grey-brown (hue / saturation range from the photos) and no crop colour is lime green (hue/saturation bound) or red-brown plough.
- [ ] `docs/design/proposals/field-materials.png` shows 4–6 variants at ~20 / 50 / 300 m, rendered from the game, and the human's pick is recorded in Decisions.
- [ ] Existing `CropCatalog` / `CropLook` tests still pass (adjust expected colours only, with the reason noted).
- [ ] Frame suite gate: data-only colour change, draws unchanged, so the gate does not apply; if a draw or shader change slipped in, run `tools/perf.sh --suite --compare` (exit 0), `--record`, commit `docs/perf/history.csv` and put the rows in Implementation notes.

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

_Filled in by the agent when done: what was done, decisions, the measured HSV ranges, the human's pick._
