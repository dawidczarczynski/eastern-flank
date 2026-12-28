# TASK-333: HIGH takes the ground, street and far-land look and the water paint cap

- **Status**: merged – withdrawn 2026-12-28: ULTRA's look becomes HIGH as a whole (ADR 0056, TASK-344)
- **Layers**: presentation + data
- **Depends on**: TASK-328 (soft: TASK-332)
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality", "Terrain rendering"
- **Model**: sonnet
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

HIGH shows ULTRA's ground and street materials, far land and water paint cap, with the old far forest.

## Context

**Not decided:** the human decides in review 2 (`scena-2.html`, 2026-12-28) whether this happens at all. TASK-317g measured the part with the far forest crowns, on top of the mood: +0.5 / 0.3 / 0.1 / 0.6 ms in `scene_estate_main` / `_200` / `_street` / `scene_lake_200`, +0.8 in `_1500`, +0.9 in `scene_lake_700`; mood and this part together +0.63 on average over eight scene views. `stress`, `in_forest` and the other suite views were not measured. The crowns stay ULTRA.

## Decisions so far

- Old far forest on HIGH (no standing crowns).
- Budget: +0.4 to 0.5 ms (estimate, without the crowns); mood and this part within +0.8 ms.

## Open questions (for /refine-task)

1. Which of the parts does the human accept for HIGH (review 2 notes)?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

To be checked in /refine-task: docs/MANUAL.md section 10, if High and Ultra are compared there.

## Out of scope

- Far forest crowns, lake and river water (TASK-335), facades, props and tree models.

## Implementation notes

Withdrawn 2026-12-28 before any work, see ADR 0056.
