# TASK-343: PERFORMANCE quality level: the full look with less in it

- **Status**: idea
- **Layers**: presentation
- **Depends on**: – (soft: TASK-342, TASK-334, TASK-328)
- **Sections**: ARCHITECTURE "Graphics quality"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

A player with a weaker card gets the same picture with fewer details, and 60 FPS on the RX 580.

## Context

ADR 0056. The level is ULTRA's feature set with switches off or lowered. Costs from TASK-317g (four scene views, ms): sun shafts 0.6 to 0.7, occlusion at door size 0.2 to 0.4, bounced light 0 to 0.2, four shadow cascades -0.7 to +1.0, facades and balconies 1.3 to 2.2, cars and small things 0.5 to 1.7, town green 0.2 to 1.3. The dearest view, `in_forest`, needs about 5.5 ms less, and these switches were not measured there.

Lead from TASK-319 (withdrawn): on the old HIGH, reading the extra vertex attribute CUSTOM1 of the far buildings (LOD1) cost about 0.3 ms at `town` (11.12 against 10.79 ms), more than the window shading itself. ULTRA's facades use the same attribute; not measured there.

## Decisions so far

- Same colours, light, water and buildings as the full look; no art or materials of its own.
- 60 FPS (16.6 ms on average) in every suite view on the RX 580.
- Old HIGH stays until TASK-344.

## Open questions (for /refine-task)

1. Which switches give the most for the least visible loss?
2. May it render at a lower internal resolution (`fsr2_balanced`, 0.59 instead of 0.67)?
3. When does Auto pick it: by card name, video memory or a short measurement?
4. Is there a weaker card to test on?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

docs/MANUAL.md: the new level in the Graphics entry.

## Out of scope

- Removing old HIGH, renaming ULTRA (TASK-344).
- LOW.

## Implementation notes

_Idea only._
