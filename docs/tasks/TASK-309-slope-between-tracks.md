# TASK-309: No stray slope between neighbouring railway tracks

- **Status**: in progress
- **Layers**: presentation (`RailwayPlanner`, `RailwayMesh`)
- **Depends on**: TASK-305
- **Sections**: TASK-305 Implementation notes; ARCHITECTURE "Railways"
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Found in TASK-306 (2026-12-24). Where two real tracks run beside each other in a cutting but are just too far apart to share a bed, each one draws its own cutting slope up to the old ground between them. It shows as a dark, hard-edged slab standing between the rails.

## Acceptance criteria (testable)

- [ ] Between two tracks in one cutting the ground lies at the height of the beds, or slopes gently from one to the other; no slope rises towards the terrain between them. Test on two parallel exact tracks in a cut, 8 to 20 m apart.
- [ ] The same for two tracks on one embankment: no gap down to the terrain between them when they stand closer than the two slopes need.
- [ ] A slope starts and ends gradually where the tracks part, without a vertical end face.
- [ ] Before / after pair at contact battle 34:34 / 35:34, `at:45.9;17.6;120;0.5` and `at:45.8;17.65;75;0.3`.
- [ ] Frame suite gate, then `--record`.

## Playtest (for the human)

Contact battle 34:34 / 35:34, the tracks north-east of the town: no dark slabs between the rails.

## Player manual

None.

## Out of scope

- Carving the terrain mesh.

## Implementation notes

_Filled in by the agent when done._
