# TASK-307: Gun flash and rocket impact smoke readable from far away

- **Status**: ready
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

_Filled in by the agent when done._
