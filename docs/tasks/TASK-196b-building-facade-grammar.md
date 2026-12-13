# TASK-196b: Building facade grammar and weathering

- **Status**: to playtest
- **Layers**: presentation (`building_facade` shader grammar, style data)
- **Depends on**: TASK-196a (soft: TASK-195b)
- **Sections**: ADR 0043, ADR 0025, docs/GPU_SCATTER_PATTERNS.md; no GDD section
- **Model**: opus
- **Tags**: battle-look

## Goal

Walls get windows, doors, plinths and weathering laid out by rules in wall space, so houses read as houses, barns as barns and blocks as blocks.

## Acceptance criteria (testable)

- [ ] The grammar is procedural in the shader, in wall space from `wall_info` CUSTOM0 (wall id, azimuth, wall length m, floor count; uv = metres along wall x metres height); windows are shaded (dark glass, frame, sill), no geometry, no atlas.
- [ ] Style data (196a `.tres`) gains per type and era: window width, spacing, sill height, share of wall, door rule, plinth height; a GDScript twin of the layout (`BuildingFacadeLayout`) is unit-tested.
- [ ] Rows by floor count: a 3-floor wall of 12 m gives 3 window rows; floor height from style (house 2.8 m, apartments 3.0 m, data values).
- [ ] Windows are centred in bays: a 9 m wall with 1.2 m windows at 3 m spacing gives 3 windows with equal 1.5 m margins (twin test); a wall shorter than one bay has 0 windows.
- [ ] Door on the street-side wall only: exactly 1 door per house at floor 0, none on other walls; barns and silos have none by rule except a 3 m gate on barns' long wall.
- [ ] Barn gable walls are blank (0 windows); halls / industrial get strip windows (continuous band, height 1.2 m at 4 m, data values).
- [ ] Per-building params (style, era, seeds) come from 196a custom data; no per-building texture; the layout is identical in the shader and the twin for 100 random walls (tolerance 1 cm).
- [ ] Weathering by era: darker plinth (0-0.6 m, -25 % albedo), vertical stains under sills (length 0.5-1.5 m hashed), moss / dirt on old roofs (pre-war > 1960-89 > post-2000 strength), brighter new plaster (+10 % post-2000); strengths are data.
- [ ] LOD1 and far keep material only (no grammar); the grammar fades in with 196a's 60-120 m fade, no swimming (mip-aware window edges, no moire at 120 m, checked in screenshot).
- [ ] Budget: <= 0.6 ms more than 196a at suwalki_town/town and suwalki/village; total of 196a + 196b <= 1 ms over flat-shaded (RX 580, HIGH, 720p); draw calls +0; slowest LOD0 job <= 50 ms.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [ ] Before/after screenshots via `tools/side_by_side.sh` (village 0.4 / 1.2 / 5, block estate 1.2) Read against docs/design/look_references.md: houses read as houses, no stretching on gables; `tools/readme_screenshot.sh` refreshed.

## Playtest (for the human)

1. Fly over villages and Suwałki: windows in rows, one door per house, blank barn gables, strip windows on halls, blocks look like blocks.
2. Zoom from far to ~100 m: facade detail fades in without swimming or moire.

## Player manual

None.

## Out of scope

- Interiors; landmark buildings (TASK-197); weather and seasons; window geometry.

## Assumptions

- The grammar affects only the `true` VisualScale preset, LOD0 only.

## Implementation notes

- **Grammar** (`assets/shaders/building_facade.gdshaderinc`, included by `building_body.gdshaderinc` under `BUILDING_LOD == 0` only): in wall space (UV metres along x height) from per-vertex wall data. CUSTOM0 already holds the anchor / phase, so the wall data is **CUSTOM1** (LOD0 meshes only, RGBA float, `BuildingFacadeLayout.wall_custom`): wall length, eaves, role x 64 + floors, style + 32 x wall id (BuildingMass's `wall_info` id / azimuth / length / floors are the source; the azimuth is used on the CPU for the roles). Bays = floor(length / spacing) centred with equal margins, one window per bay kept by the window share (spread evenly), rows = the floors whose window fits under the eaves (0.3 m gap), strip types one band from 1 m to length - 1 m. Windows: dark glass (a few lighter "curtain" panes by hash, roughness 0.08), frame in the era's colour, a post on wide windows / a cross on pre-war ones / posts every 1.5 m on strips, a lit sill with a shadow under it. Door / gate at floor 0 in the middle bay of the door wall, windows it overlaps dropped; gates (>= 2 m) get planks. Nothing above the eaves (the gable pieces share the wall id but not its u). Every feature is a box filtered exactly over the pixel's footprint in metres (`fwidth(UV)` taken outside the branches), and falls back to its area average when the footprint nears the window size; all of it multiplies 196a's 60 -> 120 m detail fade, so LOD1 / far keep the material only and nothing swims (fixed in wall space). The normal map is flattened on glass, frames and doors.
- **Weathering** (same pass, strengths per era are data): plinth (type x era height, 0.4-0.8 m) x (1 - 0.25); stains under the sills (hashed length 0.5-1.5 m, streaky, 0.22 / 0.16 / 0.05); roof moss / dirt patches from value noise (0.45 / 0.25 / 0.05); new plaster +10 % on the plaster layer post-2000. Walls are not darkened beyond the plinth and stains (the 196a "dark facades" finding is untouched).
- **Roles** (`BuildingFacadeLayout.wall_roles`, on the planning workers): gable walls (normal within 0.7 of the long box axis) of a `facade_gable_blank` type (barn) are blank; `DOOR_STREET` (house, farm, apartments) puts one door on the wall that faces the street best among walls long enough for it; `DOOR_GATE` (barn 3 x 3.2 m, industrial 4 x 3.6 m, shed 2.4 m) one gate on a wall of at least 0.75 x the longest; silos none. The street is the direction from the box centre to the nearest real road within 40 m: `BuildingStreets` (50 m cell index of the grid's `RoadGeometry`, built once in `BuildingSet.make`, queried in its jobs; `BuildingSet.street_dir`); without a road the longest wall gets the door. Suwalki centre cut: index 41 ms for 4762 runs, `BuildingSet.make` 220 -> 293 ms for 5979 buildings (behind the loading screen); 92 % of the buildings have a road within 40 m.
- **Data** (`data/buildings/building_styles.tres`, `BuildingStyleData`): per type x era `facade_window_w_m`, `facade_window_h_m`, `facade_spacing_m`, `facade_sill_m`, `facade_window_share`, `facade_plinth_m`; per type `facade_door_rule` (`DOOR_NONE / STREET / GATE`), `facade_door_w_m`, `facade_door_h_m`, `facade_door_colours`, `facade_gable_blank`, `facade_strip`; per era `facade_frame_colours`, `weather_plinth_dark`, `weather_stain`, `weather_roof_moss`, `weather_new_plaster`; `weather_stain_min_m` / `max_m`; `problem()` checks the sizes. House floor height 3.0 -> 2.8 m (apartments 3.0). Uniform arrays per style (`BuildingFacadeLayout.style_rows`, 32 slots) set by `BuildingField._set_facade` on the LOD0 material. The style (type x 3 + era) is `BuildingStyle.facade_style` (the era draw of `_resolve` factored out into `_era`, so it is the material pick's era; test).
- **Twin and tests** (`tests/unit/test_building_facade_layout.gd`, 13 tests): rows (3 floors on 12 m -> 3 rows, never more than the floors), 9 m / 1.2 m / 3 m -> 3 windows with 1.5 m margins, shorter than a bay -> 0, the share spread, one door on the street side (and the longest wall without a road), no door on other walls and no window over it, barn gables blank and one 3 m gate on a long wall, silos no door, strip 1.2 m at 4 m, CUSTOM1 round trip, style = pick's era, constants and include text; **shader = twin**: `SHADER_LAYOUT` is the shader's layout block verbatim (test), written as straight-line float code, and the test evaluates it line by line with Godot's `Expression` for 100 random walls (all types x eras, roles, 0.5-40 m, 1-11 floors) and compares counts and positions / the resulting window rectangles with the twin (1 cm). `test_building_streets.gd` (2), `test_building_field.gd`: LOD0 meshes carry CUSTOM1 (LOD1 none) and every house of the village tile has exactly one door wall, most facing a real road (the test cut now has its roads source). Densest LOD0 job 41.9 ms (was 40.4), LOD1 26.1 ms.
- **Screenshots**: the `at:` shots of tools/screenshot.sh never turn the near terrain (and so LOD0) on - processing is off and nothing calls `MapView.set_camera_distance` - so 196a's close-ups showed LOD1. A `zoom:` shot first switches it on, the `at:` shots after it then draw LOD0. Before = a HEAD worktree (own Windows mirror), frozen clouds / wind: `.screenshots/compare/196b_village_0.4.png`, `_village_1.2`, `_village_5`, `_house_close`, `_barn`, `_blocks_1.2`, `_blocks_0.35` (block estate, contact_battle at 61.2;39.0), `_town_0.3`. At 1.2 / 5 units the facades are beyond the 120 m fade: unchanged, no moire; up close windows in rows, doors on the street side, blocks read as blocks.
- **Frame suite** (RX 580, 1920x1061, HIGH/fsr2_quality, warm; recorded e9edf91+dirty), avg ms vs the last row (3f9a4a3+dirty, 196a):

| view | avg | before | draws | hitch ms |
|---|---|---|---|---|
| default_battle/overview | 6.79 | 6.89 | 303 | 7.22 |
| suwalki/overview | 8.35 | 8.28 | 402 | 8.95 |
| suwalki/mid | 13.25 | 13.07 | 676 | 58.49 |
| suwalki/shore | 12.34 | 12.20 | 659 | 24.14 |
| suwalki/in_forest | 14.04 | 14.24 | 615 | 45.94 |
| suwalki/crop_field | 12.99 | 13.02 | 502 | 38.62 |
| suwalki/village | 11.99 | 11.99 | 475 | 65.26 |
| suwalki/first_fight | 13.97 | 14.08 | 648 | 30.50 |
| suwalki/stress | 16.53 | 16.31 | 848 (-4) | 83.99 |
| suwalki_town/town | 10.57 | 10.57 | 566 | 48.13 |

  Recorded run: compare exits 3 on the first_fight worst frame only (30.5 vs 18.5 ms); avg -0.20 / +0.22 ms, draws +0, compiles +0. **Not this task's**: the parent commit e9edf91 (clean worktree, same session) gives first_fight hitch 30.7 ms (exit 3) and also flags default_battle overview (27.6 ms), a view without buildings. Over four 196b runs the worst-frame flags moved between views (default_battle, first_fight, town) - the view-load noise of TASK-265.
- **The suite does not draw LOD0**: its views (and the `at:` screenshots) go through `debug_focus_point`, which never calls `MapView.set_camera_distance`, so the near terrain and with it the LOD0 buildings (`buildings_near`) stay off in every suite view (196a's numbers too). Measured separately with that call added temporarily to `debug_focus_point` (not committed), `tools/perf.sh --no-breakdown` per view, this tree vs a HEAD (196a) worktree, avg ms: town 1.2 11.47 vs 11.53, town 0.3 11.29 vs 11.27, block estate 0.35 11.57 vs 11.50, village 1.2 13.19 vs 13.20; draws equal (663 / 648 / 664 / 582) - the grammar is within noise (<= 0.07 ms) and far under the 0.6 ms budget. Whether the suite should turn the near layers on (it would move every view's numbers) is for the human.
