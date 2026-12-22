# TASK-289: Group commands: move keeping the layout, attack with all that can

- **Status**: blocked
- **Layers**: core
- **Depends on**: TASK-281, TASK-288, TASK-208
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Control), "Unit orders" → "Command points per platoon"
- **Model**: opus
- **Topic**: Tactical rules
- **Tags**: units, tactical-rules, continuous-space

## Goal

One order moves a selection of units to a point keeping their relative layout, or makes every unit of it that can fire attack one target.

## Acceptance criteria (testable)

- [ ] `move_group {unit_ids, target}`: each unit's destination = target + (its position − the selection's centroid); a destination that is unreachable or blocked is moved to the nearest free reachable point (deterministic order); units out of reach stop at their furthest reachable point on the way.
- [ ] `attack_group {unit_ids, target_id}`: units in range and sight attack in ascending id order, each with its normal roll; units that cannot are skipped (reported), the counter rules apply per attack.
- [ ] Cost: one point per distinct platoon in the selection, every time (no discount for platoons that already acted this turn – TASK-288 `platoon_cost`); not enough → `no_command_points`, nothing happens; other rejections (`unit_not_found`, `not_your_unit`, empty selection `empty_selection`).
- [ ] Example test: 3 points, `move_group` of p1 + p2 → 1 left; `attack_group` with the same units → rejected `no_command_points`, no rng drawn.
- [ ] Both commands are replayable (record + replay test) and go through `GameSimulation.execute()`.
- [ ] Rng draws = the sum of the single attacks' draws, in id order.

## Playtest (for the human)

None alone – the human checks it with the multi-select of TASK-290.

## Player manual

None while behind the flag (TASK-296: group orders).

## Out of scope

- Formation keeping on the march, follow-the-leader, platoon hotkeys (later, not chosen).

## Implementation notes

_Filled in by the agent when done._
