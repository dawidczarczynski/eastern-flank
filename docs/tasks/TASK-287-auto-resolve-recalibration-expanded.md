# TASK-287: Auto-resolve recalibration against played vehicle-level battles

- **Status**: blocked
- **Layers**: core (simulation harness), data
- **Depends on**: TASK-282, TASK-284, TASK-286
- **Sections**: GDD "Battle hand-off and auto-resolve" (Vehicle-level battles and auto-resolve), "Units" → "Vehicle-level battle units"
- **Model**: opus
- **Topic**: Two-layer game / balance
- **Tags**: units, tactical-rules

## Goal

Choosing *Auto-resolve* instead of playing an expanded battle gives the same expected losses and winner, so the choice stays fair.

## Acceptance criteria (testable)

- [ ] A harness plays the 5 cases (default battle, `contact_battle`, pairs (a) Abrams v 2 T-72B3, (b) 2 mech v 2 motor rifle, (c) Abrams + Homar-K v 2 motor rifle + Uragan) 200 seeds each, expanded AI v AI and auto-resolved, and prints mean strength loss per side and winner share.
- [ ] Targets: loss within ± 10 % relative, winner share within ± 5 points for every case; table before / after in Implementation notes.
- [ ] Tuning only through `default_rounds` / `break_share` in `data/battle/auto_resolve.tres`; a new `loss_scale` field only if both cannot reach the band (recorded why).
- [ ] Auto-resolve stays company-level and deterministic; `auto_mismatch` re-computation unchanged (existing tests green).

## Playtest (for the human)

None – numbers; the human compares a played and an auto-resolved contact once the flag is default (TASK-296).

## Player manual

Update the auto-resolve paragraph only if the rounds or break share change.

## Out of scope

- A vehicle-level auto-resolve (decision 7: stays company-level).

## Implementation notes

_Filled in by the agent when done._
