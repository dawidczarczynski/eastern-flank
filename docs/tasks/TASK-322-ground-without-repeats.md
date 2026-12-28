# TASK-322: Battle graphics: ground without repeating stripes and blotches (variant B)

- **Status**: merged – withdrawn 2026-12-28: ULTRA's look becomes HIGH as a whole (ADR 0056, TASK-344)
- **Layers**: presentation (terrain and parcel shaders)
- **Depends on**: TASK-317a
- **Sections**: ARCHITECTURE "Terrain rendering"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

Fields show large soft tones and uneven machine streaks instead of regular stripes and blotches.

## Context

- The human accepted every look and statement on the TASK-317a study page on 2026-12-25 (`/home/dawid/eastern-flank-grafika/index.html`). Values and shader edits: `tools/look_study.gd`; render with `EF_LOOK_STUDY=<name> tools/screenshot.sh`; numbers in the TASK-317a notes.
- Study parts `soft+streaks`. Contrast of the fine detail falls 25-35 % at 0.7 km, only 3-14 % at 1.5 km; removing every pattern would give just 4-19 % there.
- Measured step cost +0.1 to +0.2 ms.

- The model scene carries this on ULTRA first (TASK-317b series, ground in 317c); this task then only carries the result to HIGH on all maps.

## Decisions so far (human, 2026-12-25)

- Variant B (soft tones plus machine streaks) over A; the fields are not too smooth close up.
- All follow-ups of TASK-317a and 317b together may cost at most +0.8 ms per frame; dearer work needs an optimisation first.

## Open questions (for /refine-task)

1. What replaces the unmet R target (-30 %) as the test? R also scores the field layout, so raw contrast or a comparison by eye may fit better.
2. Which old samples can be removed from the shader to pay for the new tones?

## Acceptance criteria (testable)

To be written in /refine-task (incl. the frame suite gate and before / after pairs).

## Player manual

none

## Out of scope

- Colours (TASK-321); crop plants close up.

## Implementation notes

Withdrawn 2026-12-28 before any work, see ADR 0056.
