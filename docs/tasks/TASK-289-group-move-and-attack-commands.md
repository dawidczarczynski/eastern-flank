# TASK-289: Group commands: move keeping the layout, attack with all that can

- **Status**: done
- **Layers**: core
- **Depends on**: TASK-281, TASK-288, TASK-208
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Control), "Unit orders" → "Command points per platoon"
- **Model**: opus
- **Topic**: Tactical rules
- **Tags**: units, tactical-rules, continuous-space

## Goal

One order moves a selection of units to a point keeping their relative layout, or makes every unit of it that can fire attack one target.

## Acceptance criteria (testable)

- [x] `move_group {unit_ids, target}`: each unit's destination = target + (its position − the selection's centroid); a destination that is unreachable or blocked is moved to the nearest free reachable point (deterministic order); units out of reach stop at their furthest reachable point on the way.
- [x] `attack_group {unit_ids, target_id}`: units in range and sight attack in ascending id order, each with its normal roll; units that cannot are skipped (reported), the counter rules apply per attack.
- [x] Cost: one point per distinct platoon in the selection, every time (no discount for platoons that already acted this turn – TASK-288 `platoon_cost`); not enough → `no_command_points`, nothing happens; other rejections (`unit_not_found`, `not_your_unit`, empty selection `empty_selection`).
- [x] Example test: 3 points, `move_group` of p1 + p2 → 1 left; `attack_group` with the same units → rejected `no_command_points`, no rng drawn.
- [x] Both commands are replayable (record + replay test) and go through `GameSimulation.execute()`.
- [x] Rng draws = the sum of the single attacks' draws, in id order.

## Playtest (for the human)

None alone – the human checks it with the multi-select of TASK-290.

## Player manual

None while behind the flag (TASK-296: group orders).

## Out of scope

- Formation keeping on the march, follow-the-leader, platoon hotkeys (later, not chosen).

## Implementation notes

- **Core**: `MoveGroupCommand`, `AttackGroupCommand`, `GroupOrders` (selection, price), `GroupMovePlan` (who goes where; also for the preview of TASK-361). `MoveUnitCommand.walk` and `AttackCommand.fire` are taken out of the single commands and shared, so both follow the same rules.
- **Move**: the foremost unit goes first, so a column can take its own places. No free place near = the nearest point it reaches; the whole order is refused (`blocked_destination`) only when nobody finds room, e.g. the middle of a lake. Units without movement left stay and do not count for the middle.
- **Out of reach**: the group shares one way; each stops at the furthest point of it that it reaches, in the layout where there is room.
- **Attack**: new event `group_attacked` with who was skipped and why. Once the target is destroyed the rest keep their attack.
- **Price**: a move an enemy interrupted goes on without a point, as for a single unit (not in the criteria).
- **Cost of a plan** (WSL, `contact_battle` at vehicle level, 7 platoons, 60 points each): median 24 ms at 300 m, 46 ms at 1 km, 35 ms at 3 km; 0.5 s at most, for the first plan from a new place.
