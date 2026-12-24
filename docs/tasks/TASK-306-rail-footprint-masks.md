# TASK-306: Plants, crops and roads respect railway cuttings and embankments

- **Status**: in progress
- **Layers**: presentation (vegetation masks, crops, `RoadElevation`)
- **Depends on**: TASK-219b
- **Sections**: TASK-219b Implementation notes ("Decisions"), docs/GPU_SCATTER_PATTERNS.md
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Split from TASK-219b (2026-12-23). Plants keep clear only of a strip along the track (bed + 3 m). Crops, bushes and houses inside the footprint of a cutting stand at the old ground level over its slope. A road that OSM marks as a bridge over the railway is drawn at grade.

## Acceptance criteria (testable)

- [ ] Grass, crops, shrubs and trees keep off the whole footprint of a cutting; test on a 3 m cut fixture against the masks.
- [ ] An embankment slope carries grass or stays bare on purpose, and nothing pokes through it.
- [ ] Buildings inside a footprint are listed for the Suwalki theatre cut; the footprint gives way to them (steeper slope or retaining wall) instead of cutting under them.
- [ ] `RoadElevation` knows the rail height: a road flagged as a bridge over the rails rises over them.
- [ ] No new per-chunk CPU plan above the current mask build; frame suite gate, then `--record`.
- [ ] Before / after pairs of the cutting at (50.44, 13.08) and one road over rail.

## Playtest (for the human)

Contact battle 34:34 / 35:34, the cutting east of the town: no crops or bushes hang over the slope.

## Player manual

None.

## Out of scope

- Carving the terrain mesh.

## Implementation notes

_Filled in by the agent when done._
