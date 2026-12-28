# TASK-325: Battle graphics: wet ground, roads and roofs at a lower cost

- **Status**: merged – withdrawn 2026-12-28: ULTRA's look becomes HIGH as a whole (ADR 0056, TASK-344); the cost of wet surfaces goes to TASK-337
- **Layers**: presentation (terrain, road and building shaders)
- **Depends on**: TASK-324
- **Sections**: ARCHITECTURE "Terrain rendering", "Graphics quality"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The morning after rain looks wet and stays within the frame budget.

## Context

- The human accepted every look and statement on the TASK-317a study page on 2026-12-25 (`/home/dawid/eastern-flank-grafika/index.html`). Values and shader edits: `tools/look_study.gd`; render with `EF_LOOK_STUDY=<name> tools/screenshot.sh`; numbers in the TASK-317a notes.
- Study part `wet`: costs +1.0 ms (village) and +0.6 ms (town) and is hardly visible; the rain look then breaks the +0.8 ms limit at `village` and `crop_field` and the 16.6 ms limit at `stress` (17.47 ms).
- We advised against it on the page; the human wants to keep it.

- The model scene carries wet surfaces on ULTRA first (TASK-317g); this task then only carries them to HIGH on all maps at a lower cost.

## Decisions so far (human, 2026-12-25)

- Wet surfaces are worth keeping; the wet ground looks credible.
- All follow-ups of TASK-317a and 317b together may cost at most +0.8 ms per frame; dearer work needs an optimisation first.

## Open questions (for /refine-task)

1. Where does the 1 ms come from (own specular per pixel, extra texture samples)? Measure before designing.
2. Which part gives the most for the least: only darkening, only roads and roofs, or puddles?
3. What is the cost limit for this mood, given what TASK-321 to 324 already used?

## Acceptance criteria (testable)

To be written in /refine-task (incl. the frame suite gate and before / after pairs).

## Player manual

none

## Out of scope

- Falling rain, wetness that changes during a battle.

## Implementation notes

Withdrawn 2026-12-28 before any work, see ADR 0056.
