# TASK-194a: Building masses – walls, heights, defaults, roofs, LOD1

- **Status**: done
- **Layers**: presentation (pure mesh builders in `src/presentation/buildings/`), core data (`src/core/data/building_defaults.gd`, `data/buildings/building_defaults.tres`)
- **Depends on**: TASK-193 (done)
- **Sections**: ADR 0043 (decisions 4-7: ring layout, tag ids, defaulting belongs to 194/196); ARCHITECTURE "Chunked lazy world" (consumer TASK-195)
- **Model**: opus
- **Tags**: battle-look

## Goal

A building from the layer chunks (`BuildingGeometry` index: rings + tag ids) becomes a believable 3D mass – walls, a roof that follows the footprint, sensible defaults where OSM is silent (73 % of buildings are untagged `yes`). Nothing is drawn in the battle scene yet (TASK-195 places it).

## Design decisions (human interview, 2026-12-11)

- Untagged / vague buildings: **footprint heuristic** – type guessed from area and aspect ratio of the minimal-area bounding rectangle, then that type's data defaults; a hash of the building id picks variants.
- Non-rectangular footprints: **decomposed into 1-3 rectangles** (L = main body + annex), each with its own gable / hip roof; what does not decompose gets a flat or low hip roof of the polygon. No straight skeleton.
- One default table for the whole theatre; entries carry an optional `region` key (unused now) for later.

## API and data

- `BuildingMass.build(geometry: BuildingGeometry, index: int, defaults: BuildingDefaults, lod: int = 0) -> Dictionary` (static, `RefCounted`, no Node, no scene tree, safe on a worker thread). Result: `walls` and `roof` surfaces (each `vertices`, `normals`, `uvs`, `indices`, ready for `ArrayMesh`; walls also `wall_info` = 4 floats per vertex: wall id, outward azimuth in radians, wall length m, floor count, for TASK-196's `CUSTOM0`), `bounds: AABB`, `tris: int`, `plan` (resolved type id, roof shape id, wall height, ridge height, rectangles), empty surfaces for an unbuildable footprint.
- Mesh frame = layer frame: x east, z south, y up, ground at y = 0; optional `skirt_m` (default 0) extends the walls below y = 0 for TASK-195's ground fit.
- `BuildingFootprint` (helper): minimal-area bounding rectangle (convex hull + rotating calipers), rectangle decomposition, area / aspect.
- `BuildingDefaults` (`src/core/data/`, `data/buildings/building_defaults.tres`): per type id: floors, floor height, ground-floor height, default roof shape, pitch range (deg), eaves overhang (m), heuristic class; plus the heuristic thresholds (area / aspect per class), `region` key (empty = all).

## Acceptance criteria (testable)

- [ ] **Determinism**: building the same index twice gives identical arrays; the same footprint with another id may differ only in the hashed variants (roof shape pick, pitch within its range); the building id is the hash seed.
- [ ] **Heights**: `height_dm` set -> total height = that (eaves = total - roof rise, min 2.2 m); else `levels` x floor height (3.0 m; ground floor of `apartments` / commercial / retail 3.8 m); else the type default (house 2 floors = 6 m eaves, `barn` 6 m, hall / `warehouse` / `industrial` 7-9 m by area); tag beats levels beats default (3 tests with all three tags present).
- [ ] **Heuristic** (type 0 or `yes`-like, thresholds in the `.tres`): 20 m2 -> shed; 100 m2 at aspect 1.5 -> house; 600 m2 at aspect 4 -> barn; 2000 m2 -> hall; 800 m2 at aspect 1.2 -> apartments block; an explicit type (`house`, `church`) is never overridden; thresholds are read from data (changing the `.tres` value changes the result).
- [ ] **Walls**: extruded from the outer ring; one wall per ring edge, outward normals (a CCW north-up outer ring faces out, a hole ring faces into the courtyard); a 10 x 8 m box at 6 m gives 4 walls and bounds 10 x 6 x 8 m (+- 0.01) before the roof.
- [ ] **Holes**: a building with one hole gets a second, inward-facing wall ring; the wall count equals outer + hole edges; the hole footprint carries no roof.
- [ ] **UV and ids**: wall u = metres along the wall (0 .. wall length), v = metres of height; each wall has a stable id (edge index in its ring, holes continue after the outer ring) and `wall_info` azimuth matching its normal (+- 0.01 rad); roofs use metres in the roof plane.
- [ ] **Surface split**: exactly two surfaces, walls (incl. gable triangles) and roof; no wall triangle in the roof surface.
- [ ] **Roof shapes**: flat, gabled, hipped, half-hipped (as hipped), pyramidal, mono-pitch / skillion, picked from `roof_shape` tag, else from the type default (houses gabled or hipped by hash, barns gabled, blocks flat, halls skillion or flat); unknown ids fall back to the type default; pitch within the type's range (house 30-45 deg, barn 25-35 deg, block flat or 5 deg).
- [ ] **Ridge**: for a 12 x 6 m rectangle at any rotation the gable ridge runs over the longest axis of the minimal-area rectangle (ridge direction within 1 deg), centred, height = half the short side x tan(pitch).
- [ ] **Eaves**: roof overhangs the walls by the type's overhang (house 0.4 m +- 0.01 on every side; flat roofs 0.1 m parapet-free); roof bounds = footprint + overhang.
- [ ] **Decomposition**: an L-shaped footprint (e.g. 12 x 6 plus 6 x 6 annex) yields 2 rectangles, each with its own ridge, the annex ridge perpendicular to or lower than the main one; a T / U shape yields <= 3; a pentagon or a curved ring that does not decompose gets a flat (or hip at the type pitch) roof of the polygon; all 4 cases have a test.
- [ ] **Courtyard block**: a 40 x 40 m ring building with a 20 x 20 hole builds walls inside and out, a flat roof with the hole cut out (no roof triangle inside the hole, area of roof = footprint area +- 1 %).
- [ ] **Bounds**: for 5 sample buildings (house, barn, block, hall, L-house) `bounds` position / size equals footprint + overhang in x / z and eaves + ridge in y (+- 0.05 m).
- [ ] **Degenerate footprints** (collinear ring, < 4 m2, self-touching, duplicate points, < 3 vertices, a point structure `FLAG_POINT`): never crash or error; result is empty or a plain box; a point structure returns empty surfaces (194b builds it).
- [ ] **Triangle budgets at LOD0** (recorded in a test and Implementation notes): house <= 120, block <= 200, hall <= 150 tris.
- [ ] **LOD1** (`lod = 1`): box + roof from the same plan, <= 24 tris for a house, barn, block and hall (no wall subdivision, no eaves detail, an L-house keeps both rectangles); bounds within 0.3 m of LOD0.
- [ ] **Cost [ASSUMPTION]**: <= 0.3 ms average per building at LOD0 (0.4 ms since TASK-194b) over 1000 buildings of the Suwalki layer (test in `tests/timing_tests.txt`, representative mix: sheds, houses, barns, blocks, one courtyard block); reading rings from `BuildingGeometry` included.
- [ ] **Thread safety**: building 200 buildings from 4 threads at once gives the same arrays as sequentially (the geometry's first decode is already locked, ADR 0043 decision 3).
- [ ] No frame-suite gate: nothing is drawn in the battle scene (TASK-195 owns that gate); no scene is added in this task.

## Playtest (for the human)

None here – the sample sheet comes with TASK-194b. 194a is checked by tests only.

## Player manual

None.

## Out of scope

- Chimneys, ridge detail, silos, towers, `man_made` points, 12-building sample sheet (TASK-194b); facades and textures (TASK-196); placing on the map, chunking, ground fit (TASK-195); landmark templates (TASK-197).
- Straight skeleton roofs; per-country default tables.

## Open points for the implementer

- **[ASSUMPTION]** A `height` tag is the total height to the ridge (OSM convention); eaves = total - roof rise.
- **[ASSUMPTION]** Cost target <= 0.3 ms per average building: city chunks hold ~100k buildings (Kaunas 107k), so TASK-195 must build off the main thread and cache the result per building id.
- **[ASSUMPTION]** Output is Dictionary / packed arrays per surface, not a Node; the builder takes the `BuildingGeometry` and an index so it works directly on chunk data.
- **[ASSUMPTION]** The building id (stable, `osm_id * 1024 + kind * 256 + part`) is the hash seed.
- Heuristic thresholds in the task text are starting values; tune in the `.tres` against a look at Suwalki (not a criterion).

## Implementation notes

Files: `src/presentation/buildings/building_mass.gd` (`BuildingMass.build(geometry, index, defaults, lod = 0, skirt_m = 0.0)`), `building_footprint.gd` (`BuildingFootprint`: ring cleaning, hull, minimal-area rectangle, convexity, 1-3 rectangle decomposition), `src/core/data/building_defaults.gd` + `data/buildings/building_defaults.tres` (12 classes: house, cottage, shed, apartments, commercial, barn, hall, church, greenhouse, tank, tower, low), tests `tests/unit/test_building_mass.gd` (34 tests; the cost test is in `tests/timing_tests.txt`). `BuildingTags.shipped()` / `BuildingDefaults.shipped()` load under a static mutex.

**Triangles** (LOD0 / LOD1): house 10x8 gabled 14 / 14, barn 30x12 14 / 14, block 40x12 flat 10 / 10, hall 60x30 skillion 14 / 14, L-house 23 / 27, courtyard 40x40 with a 20x20 hole 24 / 24. Budgets (house 120, block 200, hall 150; LOD1 24) are met with a wide margin.

**Cost**: 0.244 ms per building at LOD0 (build 0.242 ms + the chunk's first decode 25.2 ms / 11 577 buildings), 18.7 tris on average, 1000 buildings of Suwałki `chunk_4_4.res` (house 701, barn 127, shed 123, apartments 23, hall 13, …, one courtyard block). Sensitive to machine load: 0.54 ms with another session at load ~18.

Decisions / [ASSUMPTION]s:
- `height` tag = total height to the ridge; if eaves would drop under 2.2 m they stay at 2.2 m and the roof rise shrinks.
- With `levels`: eaves = level ground floor (3.8 m apartments / commercial, else 3.0 m, `level_ground_floor_heights_m`) + (levels - 1) x 3 m; the tall class ground floors (barn 6, hall 7, church 9, tower 18) apply only without levels.
- Heuristic: vague types = untagged, `residential`, `outbuilding`, `farm_auxiliary` (list in the `.tres`); shed < 40 m2, hall >= 1500 m2, barn >= 120 m2 at aspect >= 2.2, block >= 400 m2, else house. Strip rule (found on the Suwałki preview): untagged footprints narrower than 5 m with aspect >= 8 (garage rows, lean-tos ~3.5 x 47 m) become sheds, not barns.
- Polygon roofs (no rectangle decomposition, or a hole) sit flush (no overhang) – the courtyard criterion (roof area = footprint +- 1 %) rules the overhang out; convex + pitched class -> hip to the centroid (rise from the inradius, same at both LODs), else flat. A flat roof over several rectangles is one polygon roof of the footprint (no coplanar overlaps).
- LOD1: rectangle plans keep their boxes; a polygon with <= 8 ring vertices is extruded as is, a bigger one is cut to 8 outer vertices keeping the extreme W / E / N / S points (bounds unchanged), courtyards dropped.
- Annex ridges pointing away from the main body extend into the main roof up to its ridge; gable / mono end walls only where their base lies within 0.75 m of the footprint.
- `half_hipped` / `side_hipped` / `side_half_hipped` drawn as hipped, `crosspitched` as gabled.
- `wall_info` azimuth = atan2(n.x, -n.z) (0 = north, pi/2 = east); gable pieces take the nearest ring wall's id.
- **Precision (for TASK-195)**: layer coordinates are tens of km from the origin; centroid and min-rect projection are computed relative to the first vertex (a float32 centroid put 51 roofs of chunk_4_4 kilometres away). Mesh vertices are float32 in the layer frame too – TASK-195 should rebase meshes to the chunk origin.

Review (reviewer agent) fixes applied: real thread race in the thread test, levels heights, flat roofs over decomposed footprints, polygon LOD parity, cost test timing the decode, wall identity across ids. Preview renders (throwaway script, not in the repo): `.screenshots/buildings_194a/cmp_*.png`. Known unrelated failure: `test_real_scale_suwalki.gd:test_the_shrub_masks_build_once_and_fast` (slow list) fails with or without this task.
