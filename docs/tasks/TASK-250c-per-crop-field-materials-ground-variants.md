# TASK-250c: Per-crop field materials and ground texture variants – furrows, straw lines, rows, tussocks

- **Status**: blocked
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

## Acceptance criteria (testable)

- [ ] Every crop kind has its own material parameters in `CropCatalog` (furrow/row spacing, relief strength, light/shade side, sheen, roughness, normal strength); a test asserts no crop kind lacks them and the values lie in the stated bounds.
- [ ] The material of each crop kind matches the human's pick recorded in TASK-250a; no other variant is implemented.
- [ ] Plough/stubble/rows are not regular stripes: a reference function adds irregularity (clods, straw line jitter); tested for non-zero variance along and across the rows.
- [ ] Normal and roughness are sampled so the sun direction shapes rows: test that the light side and shade side luminance differ by more than a stated value in a `at:20;22;30;4` shot of a plough parcel (pixel stats) or by the reference function.
- [ ] Each of the 7 ground layers has 2–3 CC0 / CC-BY variants (>= 14 textures total) in `assets/third_party/textures/ground/`; every file has its licence and source in `assets/third_party/credits.json` (`test_third_party_assets.gd` checks it).
- [ ] If a CC-BY asset was added: the game shows its author and licence on an in-game credits page built from `credits.json` (test).
- [ ] Variants are mixed by 5–50 m noise: GDScript reference of the mix weight, tested (period within 5–50 m, weights sum to 1, deterministic).
- [ ] The far `TerrainMacro` bake carries the new material detail: near and far mean luminance and colour of sample parcels agree within a stated tolerance (test).
- [ ] Texture memory: the added textures stay within a stated budget (MB) written in Implementation notes; no new pipeline compiles in play.
- [ ] Frame suite gate (this task's budget: <= 0.2 ms avg per view at `mid`, `shore`, `overview`, `first_fight` from `tools/perf_views.json`; draws unchanged): `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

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

_Filled in by the agent when done: what was done, texture sources and licences, memory, frame-suite rows._
