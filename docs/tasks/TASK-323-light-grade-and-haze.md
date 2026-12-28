# TASK-323: Battle graphics: soft shadows, low-contrast grade, sky and haze that follows the camera height

- **Status**: merged – withdrawn 2026-12-28: ULTRA's look becomes HIGH as a whole (ADR 0056, TASK-344)
- **Layers**: presentation (`LookPreset`, `ColorGrade`, sky, environment)
- **Depends on**: TASK-317a (soft: TASK-321)
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

Shadows keep their detail, the horizon loses its white band and the view from 5 km is no longer grey.

## Context

- The human accepted every look and statement on the TASK-317a study page on 2026-12-25 (`/home/dawid/eastern-flank-grafika/index.html`). Values and shader edits: `tools/look_study.gd`; render with `EF_LOOK_STUDY=<name> tools/screenshot.sh`; numbers in the TASK-317a notes.
- Grade contrast 1.3 clips everything below about 11.5 % to black; the study uses 1.02-1.06. `ambient_energy` has no effect, because the sky supplies all the ambient light.
- The haze is as dense at every camera height; the study makes it follow the height. Cost within the measuring noise.

- The model scene carries this on ULTRA first (TASK-317b); this task then only carries the result to HIGH on all maps.

## Decisions so far (human, 2026-12-25)

- The lower contrast is a change for the better; dark places stay readable; the haze adds depth.
- All follow-ups of TASK-317a and 317b together may cost at most +0.8 ms per frame; dearer work needs an optimisation first.

## Open questions (for /refine-task)

1. Which mood is the default until TASK-324 gives each battle its own?
2. Remove the dead `ambient_energy` value or make it work?
3. Do effects, markers and the staff-map backdrop need retuning for the new grade?

## Acceptance criteria (testable)

To be written in /refine-task (incl. the frame suite gate and before / after pairs).

## Player manual

none

## Out of scope

- A mood per battle (TASK-324), real night.

## Implementation notes

Withdrawn 2026-12-28 before any work, see ADR 0056.
