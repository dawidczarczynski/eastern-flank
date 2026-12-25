# TASK-314: Real-scale look: Towns: steady street width and asphalt cycle paths with a bicycle symbol

- **Status**: to playtest
- **Layers**: presentation (road ribbons, junctions, town paving, road shader), data (`data/visuals/`)
- **Depends on**: – (soft: TASK-274b, TASK-274c)
- **Sections**: ARCHITECTURE "Terrain rendering" (only the bullet Roads and rivers); Implementation notes of TASK-274b and TASK-275b
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

A street keeps one width instead of jumping in blocks, and a cycle path is recognised by its painted bicycle, not taken for an earth track.

## Decisions (human, 2026-12-24)

- The jumps in street width look like building blocks (seen at 63.02;10.35); a street should keep its width.
- Cycle paths are plain asphalt with a bicycle symbol painted flat every few dozen metres, instead of the red asphalt / pavers of TASK-274b.

## Context

`road_width()` in `tools/import_map_roads.py` takes, per OSM way, the `width` tag, else `lanes` x 3.5 m, else the class default (class 1 7.5 m, class 2 8.5 m). OSM cuts a street into many ways, and the ribbon switches width at each joint.

## Rules **[ASSUMPTION]** (numbers in a `.tres`)

- A **street** = runs that continue each other (same class and bridge / one-way kind, ends meet, no sharp turn), also through junctions.
- **Same lanes or no data**: a run whose width comes from the class default, or differs from its neighbours by less than one lane (3.5 m), takes the street's prevailing width (by length; a measured `width` or `lanes` beats the default).
- **Short pieces** (< 40 m) between two parts of one width take that width, unless they carry a real extra lane (a `lanes` or `width` value ≥ 3 m more).
- **A real change of lanes** stays, but the edge runs over a smooth taper of 30 m, shorter where the run is shorter. A turn lane before a junction keeps its full width at the junction.
- Edge lines, centre dashes, verge, kerb, sidewalk, cycle path offsets, bays, plants and furniture follow the drawn edge.
- View only: `RoadGeometry` data, hex road links and movement stay as they are.
- **Cycle path**: grey asphalt (slightly lighter than the carriageway) in every zone and in open country, a white bicycle symbol about 1.0 x 1.7 m every 40 m, upright for one riding direction, not within 5 m of a junction or crossing. It fades out before it falls under a pixel.

## Acceptance criteria (testable)

- [x] Fixture street of runs 7.0 / 8.5 (default) / 7.0 m gives one width along its whole length.
- [x] A 30 m piece one lane narrower between two equal parts takes their width.
- [x] A change from 2 to 3 lanes gives a taper: no step over 0.15 m between neighbouring cross sections, full width at the junction.
- [x] On the Suwałki town cut no two joined cross sections of one street differ by more than 0.15 m outside junctions (count before / after in the notes).
- [ ] Junction arms, zebras, kerbs, sidewalks and bridges meet the new edge without gaps or overlaps (fixtures); no sidewalk or carriageway overlaps a footprint that it did not overlap before.
- [x] Chunk plans add up to the whole-cut plan and are identical on two runs.
- [x] Bicycle symbols: spacing 40 m along a path, independent of chunk borders and of the split of the OSM way; none within 5 m of a junction; only on cycle paths.
- [ ] No new node, material or draw call; load grows by ≤ 0.2 s; ≤ 0.1 ms at every suite view.
- [x] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [x] Before / after images: 63.02;10.35, 64.856;14.233, a turn lane, a cycle path close up, a village with a cycle path.

## Playtest (for the human)

1. `contact_battle`, Suwałki main road: the edge runs straight; before junctions it widens smoothly for the turn lane.
2. Zoom in on a cycle path: grey asphalt, a white bicycle every 40 m; zoom out: no shimmer.

## Player manual

None (the line of TASK-274b still holds).

## Out of scope

- Turn arrows, lane counts of the rules, movement costs.

## Implementation notes

**Technique.** `RoadDrawnWidths` (`src/presentation/road_drawn_widths.gd`, pure, made once per map with `RoadRibbons.courses()`, read-only after) gives every run a level and, where the width changes, stations `(metres along, half width)` with straight lines between them. Numbers: `data/visuals/road_styles.tres` (`street_turn_deg` .. `taper_step_m`). `RoadGeometry` and the rules are untouched, no re-import.

- Class-default runs take the level beside them, unless that level is a lane or more off and rests on fewer measured metres (one tagged turn lane once widened a whole street into the houses).
- At a plain joint the taper lies on the wider road. At a junction it lies on the narrower side, so a turn lane is whole at the junction. Where a road splits into two carriageways both begin as wide as the root. Bridges do not taper, the road before them does. Beside a junction the width stands still.
- Every taper of a run is built on its own; `_joined` then adds them to one function (level + largest widening + largest narrowing), so a run with a taper at each end has no saw.
- No road is drawn wider than its data where that reaches a building (`_clear_levels`, `_fits`): only runs that grow are sampled.
- Courses, widths, the buildings and their footprint index are made in one worker job ("Road courses", `RoadCourses.start`, started before the colour job). The layer chunks it needs are looked up on the main thread first (`HexGrid.open_buildings`; core plumbing, no rule change). `BuildingTags.shipped()` is loaded there too: a first `load()` inside the worker waited behind the ground texture packing and held the job for 8.7 s.
- `outline(run)` (for what keeps clear of a road) is made once with few points; only the drawn `sections` are fine. Rebuilding it per query cost 0.7 s of worker time.
- A side arm is cut at least at the edge of the through road (`RoadJunctions._edge_m`), also when its next junction is near: a gravel road was painted across the main street at 62.8;19.34.
- `TownCyclePaths` places the bicycles over the whole path (not per OSM way), all facing one way along it. The metres to the symbol go into CUSTOM0.z, `road.gdshader` draws it as line distances; no texture, node, material or draw call. Cycle paths have a clean straight edge in towns and outside.

**API for TASK-274d / 274f.** `RoadRibbons.widths(grid)` or `RoadRibbonChunks.widths()`, then `half_at(run, along_m)`, `half_beside(run, point)`, `half(run)` (widest place), `outline(run)` (points and half width per point; shared, read-only). Do not use `run_width_m` for anything that stands beside a drawn road. `TownPavingLook.half_at(interval, along)` gives the same for a look.

**Steps over 0.15 m of full width** (contact cut, 6717 runs, 429 with a taper; tested in `test_road_drawn_widths_suwalki.gd`):

| Pairs | Before | After |
|---|---|---|
| Inside a run | 0 | 0 (largest 0.142 m; the first version of this task had 3) |
| Joint, one street | 119 of 390 | 0 |
| Through road of a junction, one street | 127 of 399 | 0 |
| Through road, other class or kind | 86 of 115 | 0 |
| Joint, other class or kind | 42 of 45 | 0 |
| Joint with a bridge | 5 of 65 | 0 |
| Side arm cut at a junction patch | 74 of 274 (street), 157 of 192 (other) | 74, 72 (by design: another road) |
| Joints and junctions with a foot way | 99 | 99 (by design) |

Carriageways that newly overlap a building: 0. Sidewalks of the cut: none on a footprint (`test_town_parking.gd`, which tested nothing before).

**Frame suite** (RX 580, HIGH, final code, recorded run, exit 0; previous row in brackets):

| View | ms | Draws | Worst frame ms |
|---|---|---|---|
| start | 9.61 (9.58) | 547 (547) | 9.82 (9.9) |
| overview | 8.60 (8.56) | 523 (523) | 8.80 (8.8) |
| mid | 12.74 (12.62) | 726 (726) | 13.26 (13.2) |
| shore | 11.61 (11.58) | 703 (703) | 11.96 (11.8) |
| in_forest | 12.86 (12.97) | 632 (632) | 14.62 (13.8) |
| crop_field | 12.57 (12.61) | 563 (563) | 13.25 (13.3) |
| village | 11.46 (11.50) | 519 (519) | 11.88 (12.0) |
| first_fight | 12.82 (13.36) | 656 (652) | 14.24 (14.6) |
| stress | 15.66 (15.69) | 845 (839) | 99.79 (100.8) |
| town | 10.04 (10.02) | 725 (725) | 12.18 (12.3) |

**Open: a rare slow frame in first_fight.** 2 of 12 suite runs with this task (27.3 and 24.3 ms, both exit 3) had one, 0 of 6 of the parent commit; the last four runs, all on the final code, exit 0. Too few to tell whether it comes from this task; no pipeline compile was counted and the cause was not found. Watch for a single stutter in the playtest.

**Load** (target PC, contact battle, two runs each, seconds until the scene is built):

| Texture cache | Before | After |
|---|---|---|
| Cold (packed) | 39.30, 39.77 | 39.40, 39.94 |
| Warm | 33.33, 33.39 | 33.87, 35.25 |

**Over the 0.2 s limit with a warm cache** (moved to TASK-313). Road stages, warm (slower run of each): main thread `ribbon_plans` 0.70 -> 0.37 s plus 0.38 s waiting for "Road courses" (0.73 s on its worker), so about equal. The rest is `shrubs` 2.45 -> 2.86 s: its masks queue behind the looks of the town streets, which cost 1.0 s more worker time (3.7 -> 4.7 s: twice the cross sections along tapers, the bicycles). The 35.25 s run also had 1.2 s more in `chunk_prebuild` (`plan road_ribbons` 29.5 -> 33.8 s of worker time); the other pairs did not show that.

**Limits**

- Where two junctions lie close together the taper is short and looks steep (62.8;19.44).
- A split into two carriageways right beside a house may keep a step (its taper does not fit); none on this cut.
- At one place a sidewalk still jumps sideways where its green strip begins (64.09;15.55); not changed here.
- A bicycle fades out from about 60 m camera distance.
- No fixture covers a zebra crossing on a taper (it takes the width at its place, `half_at`), so the criterion of junction arms, zebras and kerbs stays open; its building part is tested.
