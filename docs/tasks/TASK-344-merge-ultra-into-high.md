# TASK-344: ULTRA's look becomes HIGH and the default; the old HIGH is removed

- **Status**: idea
- **Layers**: presentation + tools
- **Depends on**: TASK-342, TASK-343 (soft: TASK-328, TASK-334, TASK-336)
- **Sections**: ARCHITECTURE "Graphics quality"; GDD "Visual direction"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

Every player with a real graphics card sees the best picture without looking for a setting, and there is one look to maintain.

## Context

ADR 0056. ULTRA is `features(HIGH)` merged with `_ultra_features()`; shaders have `SCENE_LOOK` variants and readers fall back to HIGH's behaviour with `quality.get(key, …)`.

## Decisions so far

- Levels afterwards: HIGH (default), PERFORMANCE, LOW (WSL and software rendering only).
- Limits on the RX 580, every suite view and mood: HIGH 22.2 ms on average (hard), 16.6 ms (target); PERFORMANCE 16.6 ms.
- A saved or typed `ultra` leads to HIGH.

## Open questions (for /refine-task)

1. What happens to a saved `high`: the new HIGH or PERFORMANCE?
2. How does LOW keep working when the old HIGH code goes?
3. How does the frame history keep old and new HIGH rows apart?
4. How does the suite report a view between 16.6 and 22.2 ms: a warning and exit 0?
5. Which open tasks written for "carry to HIGH" (TASK-321, 322, 323, 325) are then done, and what is left of them?
6. One task, or split into the switch-over and the clean-up of old code?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

docs/MANUAL.md, Graphics entry: levels, default, frame rates; remove ULTRA.

## Out of scope

- Mood per battle (TASK-324).
- New visual features.

## Implementation notes

_Idea only._
