# TASK-314: Real-scale look: Towns: steady street width and asphalt cycle paths with a bicycle symbol

- **Status**: in progress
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

- [ ] Fixture street of runs 7.0 / 8.5 (default) / 7.0 m gives one width along its whole length.
- [ ] A 30 m piece one lane narrower between two equal parts takes their width.
- [ ] A change from 2 to 3 lanes gives a taper: no step over 0.15 m between neighbouring cross sections, full width at the junction.
- [ ] On the Suwałki town cut no two joined cross sections of one street differ by more than 0.15 m outside junctions (count before / after in the notes).
- [ ] Junction arms, zebras, kerbs, sidewalks and bridges meet the new edge without gaps or overlaps (fixtures); no sidewalk or carriageway overlaps a footprint that it did not overlap before.
- [ ] Chunk plans add up to the whole-cut plan and are identical on two runs.
- [ ] Bicycle symbols: spacing 40 m along a path, independent of chunk borders and of the split of the OSM way; none within 5 m of a junction; only on cycle paths.
- [ ] No new node, material or draw call; load grows by ≤ 0.2 s; ≤ 0.1 ms at every suite view.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [ ] Before / after images: 63.02;10.35, 64.856;14.233, a turn lane, a cycle path close up, a village with a cycle path.

## Playtest (for the human)

1. `contact_battle`, Suwałki main road: the edge runs straight; before junctions it widens smoothly for the turn lane.
2. Zoom in on a cycle path: grey asphalt, a white bicycle every 40 m; zoom out: no shimmer.

## Player manual

None (the line of TASK-274b still holds).

## Out of scope

- Turn arrows, lane counts of the rules, movement costs.

## Implementation notes

_Filled in by the agent when done._
