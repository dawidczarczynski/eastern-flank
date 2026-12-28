# TASK-321: Battle graphics: calmer, darker ground and vegetation colours

- **Status**: merged – withdrawn 2026-12-28: ULTRA's look becomes HIGH as a whole (ADR 0056, TASK-344)
- **Layers**: presentation (crop, meadow, satellite and leaf colours)
- **Depends on**: TASK-317a
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Terrain rendering"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

Fields stop glaring orange and lemon, so houses and units stand out from the ground.

## Context

- The human accepted every look and statement on the TASK-317a study page on 2026-12-25 (`/home/dawid/eastern-flank-grafika/index.html`). Values and shader edits: `tools/look_study.gd`; render with `EF_LOOK_STUDY=<name> tools/screenshot.sh`; numbers in the TASK-317a notes.
- Today light fields measure .71-.73, brighter than ordinary town walls (.43-.64) and roads (.44). In the study looks they fall to .40-.59.
- The biggest gain in the step series, at no measured cost (part `tonal`).

- The model scene carries this on ULTRA first (TASK-317b series, ground in 317c); this task then only carries the result to HIGH on all maps.

## Decisions so far (human, 2026-12-25)

- Darker, less saturated ground is a change for the better; the field colours of all looks are natural.
- All follow-ups of TASK-317a and 317b together may cost at most +0.8 ms per frame; dearer work needs an optimisation first.

## Open questions (for /refine-task)

1. One set of ground colours for all moods, taken from which look? The study darkens the ground differently per look (rain darkest, clear lightest).
2. Do town lawns need their own, lighter value? They nearly vanish in shade in the storm look.
3. Ship together with TASK-323, so that the present high-contrast grade does not make the darker ground too dark?

## Acceptance criteria (testable)

To be written in /refine-task (incl. the frame suite gate and before / after pairs).

## Player manual

none

## Out of scope

- The repeating pattern (TASK-322), light and grade (TASK-323), wall and roof colours (TASK-320).

## Implementation notes

Withdrawn 2026-12-28 before any work, see ADR 0056.
