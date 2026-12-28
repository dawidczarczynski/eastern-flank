# TASK-332: HIGH takes the mood light, cloud sky and grade

- **Status**: merged – withdrawn 2026-12-28: ULTRA's look becomes HIGH as a whole (ADR 0056, TASK-344)
- **Layers**: presentation + data
- **Depends on**: TASK-328
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality"
- **Model**: sonnet
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

HIGH shows the light, sky and grade of the battle's mood that ULTRA has.

## Context

**Not decided:** the human decides in review 2 (`scena-2.html`, 2026-12-28) whether this happens at all. Technique table of TASK-317g, verdict "goes to HIGH (after TASK-328)": +0.06 ms on average over the eight scene views (-0.11 to +0.25), about 20 MB of video memory; other suite views not measured. HIGH `stress` stands at 16.3 of 16.6 ms, hence TASK-328 first.

## Decisions so far

- Budget: about +0.1 ms on HIGH.

## Open questions (for /refine-task)

1. Which moods and parts does the human accept for HIGH (review 2 notes)?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

To be checked in /refine-task: docs/MANUAL.md section 10, if High and Ultra are compared there.

## Out of scope

- Ground, streets and far land (TASK-333), water (TASK-335), a mood per battle (TASK-324).

## Implementation notes

Withdrawn 2026-12-28 before any work, see ADR 0056.
