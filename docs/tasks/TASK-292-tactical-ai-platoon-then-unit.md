# TASK-292: Tactical AI per platoon, then per unit (≤ 2 s per turn)

- **Status**: blocked
- **Layers**: ai
- **Depends on**: TASK-209, TASK-281, TASK-282
- **Sections**: GDD "Units" → "Vehicle-level battle units" (AI, performance and auto-resolve targets), "Battle hand-off and auto-resolve" (Tactical AI in contact battles)
- **Model**: opus
- **Topic**: Tactical rules
- **Tags**: units, continuous-space

## Goal

The AI commands 30–60 units per side sensibly and fast: platoons pick goals, units pick their spots and targets.

## Acceptance criteria (testable)

- [ ] Planning order: platoon goal (objective, support, fall back) → unit slot / position near the goal → target choice (existing score on the new forecast).
- [ ] Platoons focus fire: the units of a platoon prefer one target until it dies (test: 4 Abrams on 3 T-72B3 pick at most 2 targets).
- [ ] Damaged units may be pulled back (score term), MLRS keep TASK-170b's behind-the-line rule.
- [ ] Budget: ≤ 2 s per AI turn headless at 60 units per side, measured by a test in `tests/timing_tests.txt`; stage shares printed (target ≈ 25 / 60 / 15 %).
- [ ] `tools/simulate.sh 20 --scenario=contact_battle` with the flag on: 0 rejected AI commands, max AI turn time reported in Implementation notes.
- [ ] Deterministic (ties by id); no rng outside `GameState.rng`.

## Playtest (for the human)

1. Flag on, play Suwałki as Poland: Russian platoons move as groups and concentrate fire; an AI turn takes no visibly long pause (≤ 2 s).

## Player manual

None.

## Out of scope

- Balance numbers (TASK-295).

## Implementation notes

_Filled in by the agent when done._
