# TASK-337: ULTRA wet surfaces, second pass: wet vehicle tracks and sun glint on roads

- **Status**: idea
- **Layers**: presentation
- **Depends on**: – (soft: TASK-317g, TASK-325)
- **Sections**: ARCHITECTURE "Graphics quality", "Terrain rendering", "Unit visuals"
- **Model**: sonnet
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

After rain on ULTRA the vehicle tracks look wet and the sun glints on wet roads.

## Context

TASK-317g made ground, roofs and roads wet (+0.9 to 1.05 ms in the rain mood); tracks are another layer and stay dry and pale. It left out the glint because Godot's specular light made the road shader compile for 50 to 70 s. Related: TASK-325 (wet surfaces at a lower cost); refine the two together so the work is not done twice.

## Decisions so far

- Budget: +0.1 ms (estimate).

## Open questions (for /refine-task)

1. How to draw the glint without the long compile (own term in the shader instead of specular)?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- Wet surfaces on HIGH, lowering the cost of the existing wetness (TASK-325).

## Implementation notes

_Idea only._
