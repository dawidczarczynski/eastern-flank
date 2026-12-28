# TASK-341: ULTRA river mouth darker than the lake on `suwalki_battle`

- **Status**: idea
- **Layers**: presentation
- **Depends on**: – (soft: TASK-317g)
- **Sections**: ARCHITECTURE "Terrain rendering"
- **Model**: sonnet
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The river mouth at (27.42; 18.99) has the colour of the lake it runs into.

## Context

From TASK-331: river against lake at the same pixels is -7.4, -8.0 and -12.3 % in brightness (other two mouths within 3 %); no edge visible on the stills. River and lake probably lie at different levels there, so a flat view looks at different points; not confirmed on the data.

## Decisions so far

- Target: within 5 %, the limit TASK-331 used for mouths.

## Open questions (for /refine-task)

1. Do the two water levels really differ at this mouth?
2. Is it worth fixing if nothing is visible on the stills?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- Water cost (TASK-334), water on HIGH (TASK-335).

## Implementation notes

_Idea only._
