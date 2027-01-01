# TASK-336: Cheaper ULTRA far forest in `overview`

- **Status**: done
- **Layers**: presentation
- **Depends on**: – (soft: TASK-317g)
- **Sections**: ARCHITECTURE "Graphics quality", "Terrain rendering"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The standing crowns of the ULTRA far forest look the same and cost less in the wide views.

## Context

TASK-317g: the crowns (`canopy.gdshader`, met by the view ray) cost +0.8 ms in `overview` and +0.6 ms in `start` against the parent commit. Since ADR 0056 ULTRA's look becomes HIGH, crowns included. The view from inside a forest is TASK-342.

## Decisions so far

- Target: -0.4 ms in `overview` (target, not measured).

## Decisions (2027-01-01, made in the autonomous run)

1. The picture stays the same pixel for pixel; only work that changes nothing goes.
2. The target of -0.4 ms in `overview` is dropped: not reached without touching the look (see the notes), and the view is at 11.9 ms, far under the 16.6 ms target.
3. The farthest forest that melts into a dark mass is a question of looks for the human, not part of this task.

## Acceptance criteria (testable)

1. Pictures of `start`, `overview` and a forest from 1.7 km are the same as before.
2. `mid` is at least 0.4 ms faster on ULTRA; `start` and `overview` are not slower.

## Player manual

none

## Out of scope

- The view from inside a forest (TASK-342), near tree models (TASK-340).

## Implementation notes

**Done 2027-01-01. The -0.4 ms in `overview` was not reached: -0.1 ms.**

- `canopy.gdshader`: points where the trees still stand for the shell are dropped before any work, not after it; the leaf noise is skipped where it has faded out; the second search round skips crowns the first one met.
- ULTRA, average ms, two runs each in turns: `mid` 17.31 / 17.13 to 16.69 / 16.62, `overview` 11.93 / 11.95 to 11.88 / 11.88, `start` 13.69 / 13.71 to 13.66 / 13.66. Pictures: 0, 0 and 1 pixel differ; in `mid` only the ripples of the water.
- In `overview` the shell costs 1.33 ms, 0.75 ms of it the rays to the crowns. Tried there: a proof that the second round cannot change the hit, and dropping crowns the ray passes by (no gain: a group of pixels takes as long as its slowest); no `discard` (0.15 ms at most); melting the crowns into their mean earlier (0.15 ms, changes the look); one round only (0.3 ms, wrong crowns at low angles).
- Suite: no average more than 0.3 ms up. Two views were flagged for one slow frame each, `shore` 19.2 ms and `town` 23.0 ms; of the day's five earlier runs three had 19.0 to 19.3 ms at `shore` and four had 22.2 to 23.9 ms at `town`; the last recorded row happened to be lower.
