# TASK-250b: Per-parcel variation – hashed tone shift, soil patches, tramlines, headlands and entrance gaps

- **Status**: blocked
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

_Filled in by the agent when done: what was done, the measured variance numbers, frame-suite rows._
