# TASK-307: Gun flash and rocket impact smoke readable from far away

- **Status**: in progress
- **Layers**: presentation (`EffectSizes`, muzzle flash, `SalvoFxPool`)
- **Depends on**: TASK-302
- **Sections**: TASK-302 and TASK-137 Implementation notes (`EffectSizes`, pixel floor)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Decided by the human on 2026-12-23 after the TASK-302 shots: up close the effects keep their real size, but from far away they must stay readable. Today the K9 muzzle blast is nearly invisible from about 700 m, and the smoke of a rocket impact is a small dark spot from about 3.5 km.

## Acceptance criteria (testable)

- [ ] The muzzle blast of a gun (K9 and the other howitzers) has a larger minimum size on the screen: from 700 m one sees at a glance which vehicle fired. Test on the pixel floor.
- [ ] The smoke of a rocket impact has a larger minimum size on the screen: from 3.5 km it reads as a smoke column, not a spot. Test on the pixel floor.
- [ ] Close up (distance where the real size is above the floor) both are unchanged: test at 144.34 m per unit.
- [ ] No jump in size while the camera zooms through the threshold.
- [ ] Before / after pairs: K9 from about 100 m and 700 m, a rocket impact from about 170 m and 3.5 km.
- [ ] Frame suite gate, then `--record`.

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

Tests in `tests/unit/test_impact_effect_sizes.gd`: sizes at 700 m and 3.5 km, real size close up, no jump through the threshold, only the smoke lifts. Pairs seen: K9 from about 100 and 700 m, a Homar-K impact from about 3.5 km; the close impact pair was captured before the rockets landed, so closeness there rests on the size test.
