# TASK-293: Wrecks per vehicle and casualty figures per squad

- **Status**: blocked
- **Layers**: presentation
- **Depends on**: TASK-281, TASK-282 (soft: TASK-065)
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Damage states), "Visual direction"
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: units, battle-look

## Goal

Every destroyed vehicle leaves its wreck where it stood, a squad shows its losses, and a damaged unit looks damaged.

## Acceptance criteria (testable)

- [ ] `unit_died` of a vehicle → a wreck at its position (TASK-065 look, one per vehicle); of a squad → casualty figures, no wreck.
- [ ] A squad shows soldiers in proportion to HP (4 HP → full squad, 1 HP → a quarter, at least 1 figure).
- [ ] A damaged vehicle (HP ≤ half) smokes lightly (no rule effect).
- [ ] Wrecks have no rule effect (test: line of sight and moves unchanged).
- [ ] Draws: a wreck within the wreck budget of the stress view (TASK-230).

## Playtest (for the human)

1. Flag on: destroy a T-72B3 – its wreck stays; destroy a squad – figures lie on the ground; hit an Abrams twice – it smokes.

## Player manual

None while behind the flag (TASK-296: wrecks and damaged look).

## Out of scope

- Frame suite gate (TASK-294).

## Implementation notes

_Filled in by the agent when done._
