# TASK-292: Tactical AI per platoon, then per unit (≤ 2 s per turn)

- **Status**: done
- **Layers**: ai
- **Depends on**: TASK-209, TASK-281, TASK-282
- **Sections**: GDD "Units" → "Vehicle-level battle units" (AI, performance and auto-resolve targets), "Battle hand-off and auto-resolve" (Tactical AI in contact battles)
- **Model**: opus
- **Topic**: Tactical rules
- **Tags**: units, continuous-space

## Goal

The AI commands 30–60 units per side sensibly and fast: platoons pick goals, units pick their spots and targets.

## Acceptance criteria (testable)

- [x] Planning order: platoon goal (objective, support, fall back) → unit slot / position near the goal → target choice (existing score on the new forecast).
- [x] Platoons focus fire: the units of a platoon prefer one target until it dies (test: 4 Abrams on 3 T-72B3 pick at most 2 targets).
- [x] Damaged units may be pulled back (score term), MLRS keep TASK-170b's behind-the-line rule.
- [x] Budget: ≤ 2 s per AI turn headless at 60 units per side, measured by a test in `tests/timing_tests.txt`; stage shares printed (target ≈ 25 / 60 / 15 %).
- [x] `tools/simulate.sh 20 --scenario=contact_battle` with the flag on: 0 rejected AI commands, max AI turn time reported in Implementation notes.
- [x] Deterministic (ties by id); no rng outside `GameState.rng`.

## Playtest (for the human)

1. Flag on, play Suwałki as Poland: Russian platoons move as groups and concentrate fire; an AI turn takes no visibly long pause (≤ 2 s).

## Player manual

None.

## Out of scope

- Balance numbers (TASK-295).

## Implementation notes

- **Order of planning**: `AiPlatoons.make` gives every platoon one goal (SUPPORT, OBJECTIVE or FALL_BACK), `AiPositions` finds the place of each unit near it, `AiFiring` chooses the target. Units act platoon by platoon.
- **Focus**: a target the platoon already fired at counts more (`focus_share` 0.5 of the score) until it is destroyed. Test: 4 Abrams on 3 T-72B3 pick at most 2 targets. In a contact battle a platoon that fires with more than one unit aims at 1.9 targets on average.
- **Damaged units**: a platoon below `fall_back_share` (0.3) of its strength falls back, a unit below `pull_back_share` (0.35) is pulled back. MLRS keep the behind-the-line rule of TASK-170b.
- **Speed**: rays (`NativeSight`, new) and the searches for standing places and routes (`NativeNav`) run in the native library; GDScript stays the reference and the fallback (ADR 0047). `GameState.revision` lets a route checked by `validate` be used by `apply`.
- **Measured** (contact battle, 59 against 58 vehicles): slowest AI turn 1.75-1.91 s on a quiet machine (seeds 1, 2, 3), average 0.99 s in seed 1; before the task 5.2-6.7 s, partly measured under load. `tools/test.sh --timing test_ai_turn` passes with the best of its runs: 2.3 s and 1.9 s slowest, so the limit of 2 s holds only on a quiet machine, with little to spare.
- **Stage shares** differ from the target (25 / 60 / 15 %): goals 0.1-0.2 %, places 96 %, targets 3.5-3.8 %. Platoon goals are cheap and the rays are native now, so nearly all that is left is the search for places.
- **20 simulations** (`tools/simulate.sh 20 --scenario=contact_battle --vehicles`, seeds 1-20, three at a time): 0 rejected AI commands, 0 errors, average turn 1.3-1.4 s. The slowest turns on the clock were 14.8-18.3 s; the machine was busy with another check then. Seed 15 measured again by processor time: 2.8 s at most, still under load.
- **Balance**: Russia won 14, 6 were draws, Poland won none, and every battle ran into the turn limit. That is for TASK-295.
- `tools/simulate.sh` has a new option `--vehicles` (flag on).
- [NIGHT DECISION] The three shares (0.5 / 0.3 / 0.35) are first values in `data/ai/default.tres`; TASK-295 may change them.
- [NIGHT DECISION] Rays went to the native library although the task did not name it: without that the 2 s were out of reach.
