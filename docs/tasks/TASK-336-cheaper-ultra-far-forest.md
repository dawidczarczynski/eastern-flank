# TASK-336: Cheaper ULTRA far forest in `overview`

- **Status**: idea
- **Layers**: presentation
- **Depends on**: – (soft: TASK-317g)
- **Sections**: ARCHITECTURE "Graphics quality", "Terrain rendering"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The standing crowns of the ULTRA far forest look the same and cost less in the wide views.

## Context

TASK-317g: the crowns (`canopy.gdshader`, met by the view ray) cost +0.8 ms in `overview` and +0.6 ms in `start` against the parent commit. Since ADR 0056 ULTRA's look becomes HIGH, crowns included. The view from inside a forest is TASK-342.

## Decisions so far

- Target: -0.4 ms in `overview` (target, not measured).

## Open questions (for /refine-task)

1. Can crowns under a pixel skip the ray work earlier?
2. Fix in the same task that the farthest forest melts into a dark mass seen from above?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- The view from inside a forest (TASK-342), near tree models (TASK-340).

## Implementation notes

_Idea only._
