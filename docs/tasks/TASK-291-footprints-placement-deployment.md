# TASK-291: Footprints, placement clear of obstacles and deployment slots per platoon

- **Status**: blocked
- **Layers**: core
- **Depends on**: TASK-208, TASK-281, TASK-283 (soft: TASK-206, TASK-195b)
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Placement and deployment), "Stat derivation rules" → "Single-unit rules" (Footprint radius)
- **Model**: opus
- **Topic**: Tactical rules
- **Tags**: units, continuous-space

## Goal

Units never stand in a tree, a lake or a house, and a battle starts with every platoon in a sensible formation.

## Acceptance criteria (testable)

- [ ] Pure query `PlacementRules.is_clear(pos, radius)`: false if the circle touches a tree trunk (TASK-199b / 221 via the GDScript hash reference), water (TASK-223e), a building footprint (TASK-195b) or another unit's footprint.
- [ ] Moves (TASK-208) end only on clear points; the navigation uses the same circles (TASK-206).
- [ ] Deployment slots: tanks wedge (±50 m, 30 m back), IFV + squad line (60 m apart, squad 20 m behind), MLRS / SP column (40 m), platoon anchors 200 m apart; test with offsets in m.
- [ ] No free slot: rings of 10 m to 100 m, then nearest free point of the zone; none at all → setup error `no_deploy_slot`.
- [ ] Deterministic, no rng; test on a fixture with a tree line, a pond and a house across a slot.
- [ ] Decide whether a wreck's footprint blocks (GDD open point) and record it.

## Playtest (for the human)

1. Flag on, Suwałki battle: tanks start in wedges, IFVs in lines with squads behind, launchers in columns; zoom in near a village and a forest edge – no unit inside a house, a tree or water.

## Player manual

None while behind the flag (TASK-296: units keep clear of obstacles, deployment formations).

## Out of scope

- Formation keeping while moving.

## Implementation notes

_Filled in by the agent when done._
