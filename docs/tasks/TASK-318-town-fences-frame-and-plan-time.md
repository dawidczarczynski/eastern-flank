# TASK-318: Town fences: worst frame at `town` and chunk plan time

- **Status**: done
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

1. Once the town is chosen ahead (TASK-315), no fence or supply chunk of `contact_battle` plans longer than 20 ms (`tools/town_plan_cost.sh`).
2. Every fence, wall, pipe, pole and wire stands where it stood: the hashes of the plans are unchanged.
3. ULTRA `town` and `first_fight`: the worst frame is not worse than the last recorded row (`tools/perf.sh --suite --quality=ultra --compare`), and no frame over 50 ms (the level's hitch limit).

## Player manual

None.

## Out of scope

- The look and the rules of fences, walls, pipes and lines.

## Implementation notes

- **Plan time**: solved with TASK-315 by `TownAhead` (open question 3: neither pieces nor the import - chosen in the idle time after loading). Before: cold 18.7 to 24.8 ms avg, worst 140 to 172 ms, 26 to 34 of 89 chunks over 20 ms. After: 0.2 ms avg, worst 1.0; supply 0.1, worst 0.3. Hashes 1192552662 (fences) and 559372202 (supply) before and after.
- **Frame suite, ULTRA, RX 580**: `town` 17.11 ms avg, worst frame 19.7 (recorded 16.90 / 28.9); `first_fight` 17.76 avg, worst 23.8 (17.30 / 22.2; 18.4 to 20.5 in two more runs). No frame near 50 ms, so the slow frames of open questions 1 and 2 are gone on this level; the cause was not looked for further.
- `--compare` exits 3 on `start`, `overview`, `crop_field`, `village` and `stress` against the rows of 2026-12-31 (+0.45 to +0.77 ms, more draws). Not from this task: the parent commit 35832ae9 and this tree, two runs each in turns, differ by at most 0.15 ms and by no draw call in every `suwalki` view. The fields of TASK-350 (+0.5 to +1.1 ms) were accepted; TASK-351 is there to win them back. Not recorded here: TASK-328 makes the new baseline.
- **Checks**: tools/check.sh passed (5446 tests, 0 failed); tools/memory_loop.sh level over four battles (1382 MB video, 655 to 657 MB RAM after each).
