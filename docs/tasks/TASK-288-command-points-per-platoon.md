# TASK-288: Command points per platoon

- **Status**: blocked
- **Layers**: core, ai
- **Depends on**: TASK-281
- **Sections**: GDD "Unit orders" → "Command points per platoon (TASK-254, built in TASK-288)"
- **Model**: sonnet
- **Topic**: Tactical rules
- **Tags**: units, tactical-rules

## Goal

With many small units, a command point activates a whole platoon, so the C2 limit keeps its meaning.

## Acceptance criteria (testable)

- [ ] Flag on: the first move / attack / order of a unit of a not-yet-activated platoon costs 1 and activates the platoon; its other units are free that turn; a unit without a platoon is its own platoon.
- [ ] Counterattacks, Ambush reactions, fire support free (as today).
- [ ] N scaled per side: `round_half_up(N × platoons / companies)` (default battle Poland, N 2 → 4).
- [ ] Group cost helper `platoons_to_activate(unit_ids)` for TASK-289; with too few points the caller rejects `no_command_points` atomically (example: 2 left, 3 platoons → rejected; p1 already active → cost 2, 0 left).
- [ ] Activated platoons in `snapshot()`, survive replay; `command_points_changed` unchanged; flag off = TASK-091 behaviour.
- [ ] AI spends points per platoon, best-scoring platoon first.

## Playtest (for the human)

1. Flag on, `--scenario=command_points_battle`: the turn bar reads `C2 4/4` for Poland (7 platoons / 4 companies) and `C2 2/2` for Russia (6 / 6); moving one tank uses 1, moving its platoon mates is free.

## Player manual

None while behind the flag (TASK-296: command points activate platoons).

## Out of scope

- Multi-select UI (TASK-290).

## Implementation notes

_Filled in by the agent when done._
