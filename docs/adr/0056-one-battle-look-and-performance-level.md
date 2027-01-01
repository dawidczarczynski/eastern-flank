# ADR 0056: One battle look; ULTRA becomes HIGH, a PERFORMANCE level for weaker cards

- **Status**: accepted (2026-12-28, decided by the human after the model scene, TASK-317b to 317g); implemented 2027-01-01 (TASK-342 to 344)
- **Date**: 2026-12-28
- **Task**: TASK-342, TASK-343, TASK-344. Supersedes the level and frame-limit parts of ADR 0049 (decisions 1 and 2); its light, sky and mood decisions stay.

## Context

ADR 0049 made ULTRA a separate level, picked only by hand, with a floor of 30 FPS, and kept HIGH at 60 FPS with the old picture. Everything good was then to be carried to HIGH in small tasks. In play the human finds ULTRA smooth on the RX 580, at about 50 FPS most of the time.

Measured in TASK-317g (RX 580, 1920x1061, storm, average): 11 of 18 suite views are within 16.6 ms, `mid` and `first_fight` take about 17 ms, `stress` and the lake views 19 to 20.5 ms, `in_forest` about 22 ms (22.7 ms in the rain mood, 44 FPS).

Two looks cost more than they give: every visual change is built, measured and judged twice, shaders carry two variants, and automatic detection never shows the better picture.

## Decision

1. **One look.** The picture of ULTRA becomes HIGH, the default on a real graphics card. The old HIGH picture is removed.
2. **PERFORMANCE is the same look with less in it.** Same colours, light, water and buildings; expensive extras are off or reduced (candidates: sun shafts, shadow cascades and samples, occlusion and bounced light, density and reach of details). It has no art, colours or materials of its own.
3. **LOW stays for WSL and software rendering only**; its look is not maintained.
4. **Frame limits on the RX 580 at 1920x1080**, average of every suite view in every mood: HIGH aims at 60 FPS (16.6 ms) with a hard minimum of 45 FPS (22.2 ms); PERFORMANCE holds 60 FPS. The regression gate of the frame suite stays for both.
5. **Order**: forest first (TASK-342), then the PERFORMANCE level (TASK-343), then the merge (TASK-344). So the default never breaks the minimum, and weaker cards always have a level to use.
6. **Until TASK-344 is done** the levels keep today's names and pictures: HIGH holds 60 FPS, ULTRA must not get slower.

## Rejected

- **Keep two looks and carry parts to HIGH** (TASK-332, 333, 335): the double work goes on, and facades, trees and cars would never reach most players.
- **Make ULTRA the default today**: `in_forest` in rain is below 45 FPS and weaker cards would lose the only lighter GPU level.
- **Demand 60 FPS of the full look on the RX 580**: the forest would need 22 ms cut to 16.6 ms, probably at the price of the picture. In a turn-based game 45 to 60 FPS is acceptable.

## As built (TASK-343, TASK-344)

- PERFORMANCE drops occlusion and bounced light together (3.4 to 3.6 ms; each alone saves 0.4 to 0.5 ms, because both need the same extra picture of the surfaces), two of four near shadow cascades and the sun shafts. Resolution, plants, buildings and ranges stay: a lower resolution (0.59) saved only 0.9 to 1.5 ms and blurs everything.
- Automatic detection picks PERFORMANCE for graphics built into the processor, by the card's type; no measuring at the start. Untested: no such computer at hand.
- A saved or typed `high` is the new HIGH; `ultra` leads to HIGH.
- In the frame history the rows of ULTRA are renamed to HIGH and those of the old look to OLD_HIGH, so the comparison goes on without a gap.
- LOW keeps the shaders without `SCENE_LOOK`. It needs them, so that code stays.

## Consequences

- TASK-332, 333 and 335 are withdrawn.
- The `SCENE_LOOK` variants and the `quality.get(key, <HIGH behaviour>)` fallbacks can go in TASK-344; LOW needs a check there, because it shares HIGH's old code.
- The frame history starts a new baseline for HIGH; old HIGH rows show another picture and must not be compared with it.
- The menu's saved choice, `--quality=`, the manual and the tools change with TASK-344. A saved "ultra" must lead to HIGH.
- How cards weaker than the RX 580 cope is unknown; none has been measured.
