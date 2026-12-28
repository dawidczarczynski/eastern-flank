# TASK-318: Town fences: worst frame at `town` and chunk plan time

- **Status**: idea
- **Layers**: presentation (`TownFences`, `TownSupply`, `TownFenceSpace`, `TownFenceRows`)
- **Depends on**: – (soft: TASK-274f, TASK-313, TASK-315)
- **Sections**: Implementation notes of TASK-274f ("Frame suite", "CPU plan time")
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Fences and power lines cost no single slow frame in a town and appear without delay when the camera pans fast.

## Context

- Human, 2026-12-24: going over a budget does not stop the town series; the optimisation becomes its own task.
- The recorded suite run of TASK-274f (2026-12-25) exits 3, on the worst single frame only: `town` 15.2 ms (12.3 before; 15.1 in the run before it, so it repeats) and `first_fight` 23.7 ms (15.6 before; 14.6 in the run before it, so it comes and goes, as TASK-314 already noted). The averages stay within the gate.
- The next recorded run (TASK-316, same day) was better: `town` 13.1 ms, `first_fight` 14.9 ms. The values to get back to are those of commit `9cdb2d47+dirty` in `docs/perf/history.csv`: `town` 12.26 ms, `first_fight` 15.57 ms (reached again).
- These are numbers of the old HIGH. Since ADR 0056 ULTRA's look becomes HIGH: on ULTRA `town` has a worst frame of 19.5 ms and 16.6 ms on average (TASK-317g), so set the target from there.
- The layer itself costs 0.32-0.39 ms avg in `town` (budget 0.5).
- Plan time on workers, cold: `contact_battle` 15.7 ms avg, worst 506, 230 of 1290 chunks over 20 ms. The first chunk that touches a border or a row of houses makes all of it; a walk step costs about 35 us in GDScript.

## Open questions (for /refine-task)

1. Which part gives the slow frame at `town`: buffer uploads, the wire meshes or the supply ring?
2. What causes the slow frame at `first_fight`, seen since TASK-314 and not on its parent commit?
3. Make borders and rows in pieces, or prepare them during the import?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

None.

## Out of scope

- The look and the rules of fences, walls, pipes and lines.

## Implementation notes

_Idea only._
