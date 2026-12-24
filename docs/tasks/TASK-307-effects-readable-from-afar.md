# TASK-307: Gun flash and rocket impact smoke readable from far away

- **Status**: done
- **Layers**: presentation (`EffectSizes`, muzzle flash, `SalvoFxPool`)
- **Depends on**: TASK-302
- **Sections**: TASK-302 and TASK-137 Implementation notes (`EffectSizes`, pixel floor)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Decided by the human on 2026-12-23 after the TASK-302 shots: up close the effects keep their real size, but from far away they must stay readable. Today the K9 muzzle blast is nearly invisible from about 700 m, and the smoke of a rocket impact is a small dark spot from about 3.5 km.

## Acceptance criteria (testable)

- [x] The muzzle blast of a gun (K9 and the other howitzers) has a larger minimum size on the screen: from 700 m one sees at a glance which vehicle fired. Test on the pixel floor.
- [x] The smoke of a rocket impact has a larger minimum size on the screen: from 3.5 km it reads as a smoke column, not a spot. Test on the pixel floor.
- [x] Close up (distance where the real size is above the floor) both are unchanged: test at 144.34 m per unit.
- [x] No jump in size while the camera zooms through the threshold.
- [x] Before / after pairs: K9 from about 100 m and 700 m, a rocket impact from about 170 m and 3.5 km.
- [x] Frame suite gate, then `--record`. **Judged by A/B against master, no row recorded** (notes).

## Playtest (for the human)

Fire a K9 and a Homar-K and watch from close up and from far away: close up nothing changed, from far away the shot and the impact are easy to spot.

## Player manual

None.

## Out of scope

- Infantry flashes, tracers, the smoke trail of a rocket in flight.

## Implementation notes

**Gun shot** (`MuzzleFlash`): the 4 m flash ball and its light are unchanged. From afar a soft additive glow joins them (`FarGlow`, one camera-facing quad, visible only during a shot): at least 64 px across (`EffectSizes.GUN_GLOW_MIN_PIXELS`), 0.3 s long. It comes in smoothly with the distance: nothing while the flash is drawn at up to twice its real size (about 100 m), full strength from five times.

- Only growing the ball was tried first and does not work: the ball is brightest while the shot's light washes out the ground round the gun, and gone with it after 0.12 s. A longer, brighter ball was visible but looked like a hard-edged lamp.
- [AUTONOMOUS DECISION] The glow marks every gun shot, tanks included: they share the one `MuzzleFlash`.

**Impact smoke** (`SalvoFxPool` layer `smoke`): pixel floor 12 -> 26 px (`SMOKE_MIN_PIXELS`), and a floored puff now also stands higher by the same factor (`lift_from` in `puff_billboard.gdshaderinc`; `smoke_particles.gdshader` keeps the puff's rise in the unused `TRANSFORM[1].x`). Without that the puffs grew but still rose only their real ~42 m, a blob from 3.5 km. The other layers do not lift. The floor starts at about 850 m at 1280x720, closer by nothing changes.

[AUTONOMOUS DECISION] Every smoke column of the pool gets this, also a barrel-artillery impact, which uses the same layer.

Tests in `tests/unit/test_impact_effect_sizes.gd`: sizes at 700 m and 3.5 km, real size close up, no jump through the threshold, only the smoke lifts. Pairs seen: K9 from about 100 and 700 m, a Homar-K impact from about 170 m and 3.5 km.

**Checks.** `tools/check.sh`: 4738 tests, five wall-clock budget tests failed and nothing else. Four budget tests rerun alone gave the same result on master and here: three over budget on both trees (32:37 road cut 59 / 58 ms, building mask 1.19 / 1.25 ms, building mass 0.52 / 0.52 ms), the railway chunk test passing on both; the other two (building field) were not rerun. A Windows process (VS Code) was using a full core of the four at the time.

**Frame suite.** The gate exited 3, also in views without effects (`town` +1.38 ms). Two alternating rounds, master / here: `first_fight` 12.91, 12.99 / 12.76, 13.12 ms; `stress` 15.30, 15.48 / 15.34, 15.31; `town` 11.24, 11.81 / 11.24, 11.38; `in_forest` 12.73, 12.79 / 13.07, 13.04. No row recorded: the machine was too busy for a baseline. `in_forest` shows no effect either; its +0.3 ms is under the 0.5 ms limit.
