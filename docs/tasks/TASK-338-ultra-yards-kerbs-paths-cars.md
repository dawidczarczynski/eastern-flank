# TASK-338: ULTRA yards: kerbs, natural path ends, more yard cars

- **Status**: idea
- **Layers**: presentation
- **Depends on**: – (soft: TASK-317g)
- **Sections**: ARCHITECTURE "Graphics quality", "Terrain rendering"
- **Model**: sonnet
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

Yards on ULTRA look finished: asphalt has an edge, paths fade out naturally and cars stand there.

## Context

Shortfalls noted in TASK-317g: asphalt patches in yards have no kerb, worn paths end in a round blob, few cars in yards and none visible from afar.

## Decisions so far

- Budget: +0.2 ms (estimate).

## Open questions (for /refine-task)

1. From what distance must the cars still be visible?
2. Split cars from kerbs and paths if too large for one session?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none (parked cars are decoration; check in /refine-task if the manual counts them).

## Out of scope

- Yards on HIGH, new car models.

## Implementation notes

_Idea only._
