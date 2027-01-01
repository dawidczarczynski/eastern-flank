# TASK-353: Remove the code that only the old HIGH used

- **Status**: idea
- **Layers**: presentation
- **Depends on**: TASK-344
- **Sections**: ARCHITECTURE "Graphics quality"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

One look to maintain: less code, no picture change.

## Context

TASK-344 made ULTRA's look the only one on real cards. LOW still uses the shaders without `SCENE_LOOK` (ground, water, buildings, roads), but draws no trees, grass or crops. So the shipped tree set (`TreeMeshes` with `rich` off, its leaf cards and impostor atlas), the plant shaders without `SCENE_LOOK` and the two-set switch `SceneTrees.use` serve only tests and the menus. Many tests build maps with HIGH's switches but without a mood, so with the old trees.

## Open questions (for /refine-task)

1. Give LOW the same shaders, so that `SCENE_LOOK` goes altogether, or keep its plain ones? How slow is it then in WSL?
2. Should the tests build their maps with the mood and look of the battle?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

None.

## Out of scope

- Any change of the picture on HIGH or PERFORMANCE.

## Implementation notes

_Idea only._
