# TASK-334: Cheaper lake and river shader

- **Status**: idea
- **Layers**: presentation
- **Depends on**: – (soft: TASK-317g)
- **Sections**: ARCHITECTURE "Graphics quality", "Terrain rendering"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The ULTRA water of lakes and rivers looks the same and costs less at the lake views.

## Context

TASK-317g: water and reeds cost 0.6 ms in `scene_lake_200` on ULTRA; on HIGH they would cost 0.5 ms at `scene_lake_main` and `_200` and 0.2 ms at `_700`, too much together with mood and ground. The cost to cut is in the mirror and shore lookups. Since ADR 0056 ULTRA's look becomes HIGH; the lake views stand at 19 to 20.5 ms (target 16.6, minimum 22.2).

## Decisions so far

- Target: -0.4 ms at the lake views (target, not measured).

## Open questions (for /refine-task)

1. Which lookup costs most: tree-line mirror, bank mirror or shore field?
2. What difference in picture is acceptable?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- Mirroring houses, bridges or jetties.

## Implementation notes

_Idea only._
