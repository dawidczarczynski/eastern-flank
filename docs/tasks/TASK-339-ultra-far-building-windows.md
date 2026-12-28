# TASK-339: ULTRA window pattern on buildings beyond 2 km

- **Status**: idea
- **Layers**: presentation
- **Depends on**: – (soft: TASK-317g)
- **Sections**: ARCHITECTURE "Graphics quality", "Chunked world"
- **Model**: sonnet
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

Far buildings on ULTRA read as buildings with windows instead of plain boxes.

## Context

Shortfall noted in TASK-317g: buildings beyond 2 km are plain boxes.

## Decisions so far

- A simple window pattern; budget +0.1 ms (estimate).

## Open questions (for /refine-task)

1. Lit windows at dusk too, following the mood's `window_light`?
2. How to keep the pattern from flickering at sub-pixel size?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- Far buildings on HIGH, facade geometry.

## Implementation notes

_Idea only._
