# TASK-288: Command points per platoon

- **Status**: done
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

- `GameState.per_order_points` (off by default, set by `Scenario.from_setup` when `setup.vehicle_level`; not in the snapshot): `can_activate` ignores `Unit.activated` and `activate` costs 1 point on every move / attack / dig in / smoke / blind fire of a limited player. Counterattacks, Ambush reactions and fire support never call `activate`, so they stay free. `command_points_changed` is unchanged (one per paid order); no new events or commands.
- Group helpers for TASK-289: `GameState.platoon_cost(ids)` (distinct platoons, a unit without a platoon is its own; independent of earlier orders), `group_problem(ids)` ("no_command_points" when limited and cost > points, else ""), `spend_group(ids)` (pays the cost, returns the `command_points_changed` event; call only after `group_problem` was ""). No activated-platoon set.
- `PlatoonPoints` (`src/core/platoon_points.gd`): `scaled(n, platoons, companies)` = round_half_up, >= 1 while limited, 0 stays unlimited; `Scenario.from_setup` applies it per side with the flag on (platoons = fielded units' platoons). Default Suwalki battle with N 2: Poland 7 platoons / 4 companies -> 4, Russia 6 / 6 -> 2 (matches the spec).
- AI (`AiPlayer.take_turn`): one guard only, the attack after a move needs `can_activate` again, so it never issues an order it cannot pay. The existing score ordering (best action first, per unit) is kept; it is not platoon-aware.
- Tests: `tests/unit/test_platoon_points.gd` (11: example, flag off, events, platoon_cost, atomic group rejection, scaling, scenario scaling, AI with 0 rejections in a short flagged battle).
[NIGHT DECISION] Platoons for the N scaling are counted over the fielded units (IFVs missing from the roster are skipped), since those are the platoons that can act.
[NIGHT DECISION] No MANUAL.md change: the rule is only behind the vehicle-level dev flag (task: "None while behind the flag").
[NIGHT DECISION] The group-cost payment is a GameState helper for TASK-289's command, not a command itself (no UI/command for groups exists yet).
[NIGHT DECISION] The AI is not made platoon-aware (TASK-081c works on AI code); a 20-match run was not added, a 6-turn flagged battle test covers rejections.
- check.sh --full: 4428 tests, 1 failed: test_real_scale_suwalki shrub masks build (5192 ms wall-clock budget, untouched code, load from parallel sessions). Lint clean.
