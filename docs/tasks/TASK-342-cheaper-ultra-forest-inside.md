# TASK-342: Cheaper ULTRA forest seen from inside

- **Status**: idea
- **Layers**: presentation
- **Depends on**: – (soft: TASK-317g, TASK-328)
- **Sections**: ARCHITECTURE "Graphics quality"; docs/GPU_SCATTER_PATTERNS.md
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

A battle inside a forest runs clearly above 45 FPS with the full look, in every mood.

## Context

First step of ADR 0056. TASK-317g on the RX 580, ULTRA `in_forest`: 21.9 to 22.2 ms in storm, 22.7 ms in rain (the new minimum allows 22.2), 11.3 million triangles; HIGH draws the same view with 3.5 million in 13.2 ms. The fuller trees of TASK-317c are the first suspect, not yet measured. Near trees cost only 0.2 to 0.7 ms in the four scene views, which are not inside a forest.

TASK-317g recorded no ULTRA rows, and `overview`, `mid` and `start` were 0.52 to 0.54 ms above the recorded ones, so the first ULTRA `--compare` may exit 3 without any new change: measure the parent commit first.

## Decisions so far

- Hard limit: average 22.2 ms or less in every mood; target 16.6 ms (ADR 0056).
- The trees keep their look close up.

## Open questions (for /refine-task)

1. Where does the time go: triangles, shadow cascades or overdraw of leaf cards? Measure first.
2. How far below 22.2 ms must this task get to leave a reserve (proposal: 20 ms or less in rain)?
3. At what distance may the fuller trees hand over to a lighter LOD or impostors?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- Far forest crowns from above (TASK-336), new tree models (TASK-340).

## Implementation notes

_Idea only._
