# TASK-335: HIGH takes the lake and river water

- **Status**: merged – withdrawn 2026-12-28: ULTRA's look becomes HIGH as a whole (ADR 0056, TASK-344)
- **Layers**: presentation + data
- **Depends on**: TASK-334, TASK-328
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality", "Terrain rendering"
- **Model**: sonnet
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

HIGH shows the lakes and rivers of ULTRA.

## Context

**Not decided:** the human decides in review 2 (`scena-2.html`, 2026-12-28) whether this happens at all. TASK-317g verdict: "to HIGH only when 0.4 ms cheaper"; with mood and ground the water reaches up to +1.18 ms at the lakes, over the +0.8 ms sum.

## Decisions so far

- Only after TASK-334.
- Budget: +0.1 ms on HIGH (estimate).

## Open questions (for /refine-task)

1. Do the reed belts and bank dressing come with the water?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

To be checked in /refine-task: docs/MANUAL.md section 10, if High and Ultra are compared there.

## Out of scope

- Planar mirror (dropped in TASK-317e).

## Implementation notes

Withdrawn 2026-12-28 before any work, see ADR 0056.
