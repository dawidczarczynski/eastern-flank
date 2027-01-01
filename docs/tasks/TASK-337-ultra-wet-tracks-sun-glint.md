# TASK-337: ULTRA wet surfaces, second pass: wet vehicle tracks and sun glint on roads, lower cost

- **Status**: idea
- **Layers**: presentation
- **Depends on**: – (soft: TASK-317g)
- **Sections**: ARCHITECTURE "Graphics quality", "Terrain rendering", "Unit visuals"
- **Model**: sonnet
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

After rain on ULTRA the vehicle tracks look wet and the sun glints on wet roads, and wet surfaces as a whole cost less.

## Context

TASK-317g made ground, roofs and roads wet (+0.9 to 1.05 ms in the rain mood); tracks are another layer and stay dry and pale. It left out the glint because Godot's specular light made the road shader compile for 50 to 70 s. Lowering the cost of wet surfaces came here from TASK-325 (withdrawn 2026-12-28, ADR 0056): the rain mood is the dearest one, 0.8 to 1.9 ms over the dry picture, `in_forest` 22.7 ms.

## Decisions so far

- Budget of tracks and glint: +0.1 ms (estimate).
- Wet surfaces stay (human, 2026-12-25).
- TASK-324 (2027-01-01) removed most of the cost of wet ground (it made the depth pass compute the ground colour): rain is now within about 0.3 ms of storm. Left here: tracks and glint.

## Open questions (for /refine-task)

1. How to draw the glint without the long compile (own term in the shader instead of specular)?
2. Where does the cost of wet ground, roads and roofs come from, and how much of it must go?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- Weather rules, a mood per battle (TASK-324).

## Implementation notes

_Idea only._
