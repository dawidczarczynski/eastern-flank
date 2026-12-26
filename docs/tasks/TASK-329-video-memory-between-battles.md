# TASK-329: Video memory does not grow from battle to battle

- **Status**: idea
- **Layers**: presentation
- **Depends on**: –
- **Sections**: ARCHITECTURE "Graphics quality", "Chunked world"
- **Model**: opus
- **Topic**: Visual realism

## Goal

A long campaign session keeps its video memory: a battle gives back what it took.

## Context

Measured in TASK-317c (2026-12-26): several battles in one process add 228 MB of video memory with the second battle and 138 MB with the third. The commit before that task grows by the same amount, so the cause is older.

## Open questions (for /refine-task)

1. Does it keep growing after the third battle, or level off (caches)?
2. Which resources stay: chunk meshes, impostor atlases, compute buffers, textures?
3. What limit is acceptable per extra battle?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- Memory of a single battle.

## Implementation notes

_Idea only._
