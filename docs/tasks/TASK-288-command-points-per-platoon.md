# TASK-288: Command points per platoon

- **Status**: blocked
- **Layers**: core, ai
- **Depends on**: TASK-281
- **Sections**: GDD "Unit orders" → "Command points per platoon (TASK-254, built in TASK-288)"
- **Model**: sonnet
- **Topic**: Tactical rules
- **Tags**: units, tactical-rules

## Goal

With many small units, command points are counted per platoon, so the C2 limit keeps its meaning. Every order costs – there are no free follow-up orders (human 2026-12-22).

## Acceptance criteria (testable)

- [ ] Flag on: every move / attack / order of a unit costs 1 point for its platoon – also a second order to the same platoon (or the same unit) in the same turn; a unit without a platoon is its own platoon.
- [ ] Example test: 3 points; move tank A of p1 → 2 left; tank A fires → 1 left; move tank B of p1 → 0 left; any further order → `no_command_points`, state unchanged.
- [ ] Counterattacks, Ambush reactions, fire support free (as today).
- [ ] N scaled per side: `round_half_up(N × platoons / companies)` (default battle Poland 7 / 4, N 2 → 4; Russia 6 / 6, N 2 → 2).
- [ ] Group cost helper `platoon_cost(unit_ids)` = number of distinct platoons, independent of earlier orders this turn; tests: p1 + p2 + p3 → 3, two units of p1 → 1, p1 already acted → still counts 1.
- [ ] With too few points the caller rejects `no_command_points` atomically (2 left, p1 + p2 + p3 → rejected, 2 left; p1 + p2 → accepted, 0 left; then an order to p1 → rejected).
- [ ] No activated-platoon set in the state (only remaining points); `command_points_changed` unchanged; replay test; flag off = TASK-091 behaviour.
- [ ] AI spends points per platoon, best-scoring platoon order first, and never issues an order it cannot pay (0 rejected AI commands in a 20-match run with N set).

## Playtest (for the human)

1. Flag on, `--scenario=command_points_battle`: the turn bar reads `C2 4/4` for Poland (7 platoons / 4 companies) and `C2 2/2` for Russia (6 / 6); moving one tank uses 1, firing with the same tank uses another 1, moving its platoon mate uses another 1.

## Player manual

None while behind the flag (TASK-296: command points activate platoons).

## Out of scope

- Multi-select UI (TASK-290).

## Implementation notes

_Filled in by the agent when done._
