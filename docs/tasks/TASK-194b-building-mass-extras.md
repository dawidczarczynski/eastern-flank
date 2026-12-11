# TASK-194b: Building masses – chimneys, ridge detail, silos, towers, points, sample sheet

- **Status**: done
- **Layers**: presentation (`src/presentation/buildings/`, a sample-sheet scene, `tools/screenshot.gd`)
- **Depends on**: TASK-194a
- **Sections**: ADR 0043 (decision 4: `man_made` points are one ring of one vertex, `FLAG_POINT`); ARCHITECTURE "Chunked lazy world"
- **Model**: sonnet
- **Tags**: battle-look

## Goal

Buildings get the small features that make them read at a glance – chimneys, a ridge cap, silos, towers and chimney stacks (including the OSM `man_made` points) – and a sample sheet of 12 buildings lets the human judge the whole generator.

## Acceptance criteria (testable)

- [ ] **Chimneys**: houses (and type-guessed houses) get 0 or 1 or 2 chimneys by id hash (box 0.5 x 0.5 m, 1.0-1.5 m above the roof surface at the ridge, off-centre along it); over 1000 sample ids the share with >= 1 chimney is 55-75 %; same id, same chimneys; sheds, garages, halls and blocks get none.
- [ ] **Chimney placement**: a chimney's base lies inside the roof outline and on a ridge or roof slope (height check against the roof plane +- 0.05 m); flat roofs get none; L-houses put it on the main body.
- [ ] **Ridge detail**: gabled / hipped roofs get a ridge cap strip (0.2 m wide, 0.1 m high) along each ridge; it adds <= 12 tris and is skipped at LOD1.
- [ ] **Silo**: types `silo` / `storage_tank` / `slurry_tank` / `digester` (points and footprints) build a cylinder of 12 segments (radius from the footprint, point default 4 m, height 12-25 m by hash / tag) with a dome or cone top by hash (`roof_shape` `dome` / `cone` tag wins); <= 60 tris; cylinder UV in metres (u around, v up) and wall ids per segment.
- [ ] **Towers and stacks**: `tower`, `chimney`, `water_tower` build a tapered 8-segment cylinder; `chimney` height default 40 m (tag wins), radius 1.5 m at the base, 1.0 m at the top; `water_tower` has a wider tank on top (radius x 2, 6 m high); <= 80 tris each.
- [ ] **Points** (`FLAG_POINT`): built at `anchor(i)` with the default size of their type; two buildings of the same type and different ids differ only by the hashed variants; a point never produces a house box.
- [ ] **Annex refinement**: an L / T footprint's annex gets a lower ridge (>= 0.5 m below the main) and a hip or gable that meets the main body without a gap (no ridge end inside the main roof volume more than 0.1 m); skipped if 194a already did this (then only the test is added).
- [ ] **Triangle budgets with extras** at LOD0: house with 2 chimneys + ridge cap <= 120 (the 194a budget is kept), silo <= 60, tower <= 80; LOD1 stays <= 24 tris and carries no chimney.
- [ ] **Sample sheet**: `SCREENSHOT_SCENE=buildings` (scene added to `tools/screenshot.gd` and its header comment / docs/TOOLS.md) renders 12 fixed buildings side by side on a flat ground plate, labelled by name: 2 houses (one with chimney), L-house, barn, shed, block of flats, courtyard block, hall, silo with dome, silo with cone, water tower, factory chimney; one fixed camera, deterministic; the agent Reads the screenshot and states what it sees.
- [ ] **Sample sheet test**: building all 12 produces non-empty meshes whose summed triangles equal a recorded number (regression guard) and takes < 50 ms.
- [ ] No frame-suite gate: nothing is drawn in the battle scene (TASK-195 owns it); the sample sheet is a separate scene outside the perf suite.

## Playtest (for the human)

1. Run `SCREENSHOT_SCENE=buildings tools/screenshot.sh` (or open the scene).
2. Houses, barns, blocks, halls, silos and towers read as such; roofs follow the footprints; chimneys sit on the roof, not in the air; the L-house annex joins cleanly.

## Player manual

None.

## Out of scope

- Facades, textures, windows (TASK-196); placing buildings on the map (TASK-195); landmark templates such as churches (TASK-197).

## Implementation notes

**Code**: `BuildingExtras` (`src/presentation/buildings/building_extras.gd`, called by `BuildingMass`; split out because `building_mass.gd` hit the 1000-line lint limit) holds the chimneys, the ridge cap and the round masses; `BuildingSheet` (`src/presentation/buildings/building_sheet.gd`, `scenes/battle/building_sheet.tscn`) is the sample sheet; tests in `tests/unit/test_building_extras.gd` (22 tests) and adapted 194a tests in `test_building_mass.gd`.

**Decisions**
- `BuildingMass.build` returns a third surface `details` (chimneys + ridge cap, no `wall_info`, LOD0 only), so `walls` / `roof` keep their 194a contract (wall ids, roof faces up); `bounds` and `tris` include it. TASK-195 / 196 draw it with its own material (masonry).
- Chimneys: only `house` / `cottage` classes with a gabled or hipped main body; 0 / 1 / 2 by hash (35 / 45 / 20 %, 1000 ids give ~65 % with >= 1); box 0.5 m, on the ridge, off the middle, base sunk to the roof plane at its lower edge; a ridge too short for two apart gets one (`plan.chimneys`: centre, base_y, top_y, half).
- Ridge cap: 6 triangles per ridge (top and two sides), 12 for an L-house.
- Annex: 194a gave an L-house two equal ridges. Now an annex ridge is >= 0.5 m below the main one (where the main rise leaves >= 0.3 m) and an annex running out from the long side stops where its ridge meets the main roof surface (reach = main half-width x annex rise / main rise), so no ridge end hides inside the main roof volume. Shallow roofs (main rise < 0.8 m) are exempt from the step: the annex keeps its own rise there.
- Round masses (`plan.round`, `radius`, `centre`): silo / storage_tank / slurry_tank / digester (12 segments, dome 60 tris, cone 36), tower (8 segments, 2 m -> 1.5 m, 30 m), chimney (1.5 m -> 1.0 m, 40 m), water_tower (shaft 25 m, tank 2x wider and 6 m high); footprints take the radius from their area, points the defaults; a tag height wins; LOD1 halves the segments. A point of any other type builds nothing.
- The 194a cost test limit went 0.3 -> 0.4 ms per building: the extras add 60 % triangles (18.7 -> 29.9 per Suwałki building) and cost ~0.33 ms (was 0.25).

**Triangles (LOD0)**: house with 2 chimneys + cap 40-50, L-house 45, silo dome 60, silo cone 36, water tower 56, factory chimney 22, tower 24; LOD1 <= 24, no chimney / cap. Sheet total 367 (recorded in the test), built in < 50 ms.

**Sample sheet**: `SCREENSHOT_SCENE=buildings tools/screenshot.sh` (back row: silo dome, silo cone, water tower, factory chimney; middle: house with 2 chimneys, plain house, L-house, barn; front: shed, block of flats, courtyard block, hall). `SCREENSHOT_SHEET_CLOSE=<0-11>` adds a close-up. I read the shots: houses, barn, blocks, hall, silos, water tower and stack read as such; in the close-ups the chimneys stand on the ridge and the ridge cap runs along it; the L-house annex roof is lower and joins the main roof without a visible gap. Not checked by eye: texture / facades (TASK-196).

No frame-suite gate (nothing is drawn in the battle scene).
