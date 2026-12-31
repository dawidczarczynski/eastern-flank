# TASK-291: Footprints, placement clear of obstacles and deployment slots per platoon

- **Status**: to playtest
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

**Parts** (all in `src/core/`; company-level battles do not use them, their snapshots after three AI turns are the same as before):

- `PlacementRules`: `is_clear(p, radius)`, `problem(p)` for one unit, `settled(p)`. Used by `Movement.route`, `refusal` and `execute`, the move preview (through `route`), `Deployment.check`, the AI and the formations.
- `StandingGround` (`TacticalMap.standing()`): water, buildings and trunks, one per map, remembers its answers.
- `TreeTrunks`, `CellHash`, `CoverNoise`, `SegmentCells`: the pure part of the GPU tree placement, moved from the vegetation code, which now takes its constants and hash from core.
- `PlatoonFormation`: wedge, line, column; rings; nearest point of the zone; `no_deploy_slot`.

**Decisions**

- *A wreck blocks standing, not driving*; a squad leaves nothing.
- *Trunks of a wood count within 2 m only.* The trees stand 5.2 m apart: of the points of a wood 45 % are 2 m clear of every trunk, 0.7 % are 4 m clear and none 5 m, so a whole footprint (5 to 7 m) would close every wood. Single trees and tree rows count with the whole footprint.
- *A squad keeps 4 m* from obstacles, not its 15 m footprint: its figures stand within about 1.2 m of the centre.
- *A squad and the IFV of its own platoon stand 18 m apart or more* (`carrier_distance_m`): the 20 m slot is nearer than both footprints + 10 m (30 m).
- *A move beside an obstacle ends at the nearest free point within 16 m*, else it is refused. By hand a unit is never shifted on deployment: the place is refused (`water`, `buildings`, `trees`; words "Water", "Buildings", "Too many trees" already in `strings.csv`).
- The navigation search itself is unchanged: units drive through trees and past wrecks.

**Numbers** (i5, 2 x 60 units, before -> after; the two battles play out differently, so the turns are not the same work)

| | Suwalki | contact battle |
|---|---|---|
| `from_setup`, first / later | 81 / 48 ms -> 619 / 550 ms | 93 / 50 ms -> 701 / 617 ms |
| one turn of both AI sides | 5.6 s -> 6.6 s | 9.8 s -> 10.6 s |
| longest AI turn | 2.9 s -> 3.5 s | 5.1 s -> 5.1 s |

Reach area 3.6 -> 3.8 ms a unit, route 1.4 -> 2.1 ms a call. `from_setup` pays once per map for reading the building and road geometry (which the view reads anyway, from the same map) and the water network; the formations themselves take 50 to 70 ms.

**Known limits**

- Trees only the view works out are unknown to the rules: hedges and field belts, trees along roads, town greenery, orchards, copses. A unit can still stand in one of those.
- A few trunks have no drawn tree (the view keeps trees off crops and buildings), so a spot may be refused or shifted without a visible tree.
- A unit cannot end its move on a bridge (its footprint touches the water); it crosses as before.

The aim marker of the move preview stands where the unit really ends (`MovePreviewModel.build`, `target`).

**After the review**: the AI no longer takes a spot beside an obstacle that lies outside the objective it goes for (it would not have held it). Follow-ups: the debug contact preview of the staff map (F9) starts a battle on the main thread and now takes about 0.7 s for a vehicle-level one; records of vehicle-level battles from before this task replay differently, because units start elsewhere.

Final `tools/check.sh --full` after the merge with master: 5555 tests, 1 failed (`test_building_field` plan job 52.3 ms against 50, another session was testing at the same time); that file alone: 30 / 0.
