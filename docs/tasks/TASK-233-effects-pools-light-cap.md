# TASK-233: Wreck smoke, fire lights and motion dust that scale – shared pools and a light cap

- **Status**: blocked
- **Layers**: presentation (`WreckField`, `WreckView`, `WreckLife`, `MotionFx`, `ParticleFx`, `UnitView` death flash)
- **Depends on**: TASK-230
- **Sections**: ADR 0036 (decision 3); TASK-065 (wrecks), TASK-075 (`SalvoFxPool` as the pattern)
- **Model**: sonnet
- **Tags**: battle-look, perf-scale

## Goal

A long battle that leaves dozens of burning wrecks and many driving vehicles keeps its smoke and fire at a fixed cost: today every wreck owns a `GPUParticles3D` and an `OmniLight3D`, every driving vehicle its dust and exhaust emitters.

## Acceptance criteria (testable)

- [ ] Wreck smoke comes from a shared pool (like `SalvoFxPool`): a fixed number of emitters assigned to the wrecks nearest the camera / in view; a wreck far away or out of view keeps a cheap smoke billboard (or nothing beyond a distance), with no pop (fade over ≥ 0.5 s).
- [ ] At most `MAX_FIRE_LIGHTS` (data, default 8) fire / death-flash lights are live, chosen by distance to the camera and age; the rest have none. Pure selection function tested.
- [ ] Motion dust / exhaust: emitters live only while the vehicle moves and is within a distance from the camera; pooled.
- [ ] Stress view (TASK-230, 40 wrecks): GPU and render-CPU ms before / after in the notes; the frame does not grow with the wreck count beyond the pool size (measure 10 / 40 / 80 wrecks).
- [ ] Screenshots of the result states (`SCREENSHOT_SHOTS`) show the same smoke and fire near the camera as before.

## Playtest (for the human)

1. Arena: destroy 20+ vehicles in one area, zoom around – near wrecks smoke and glow as before, nothing pops when panning.

## Player manual

none

## Out of scope

- The look of the smoke itself.

## Implementation notes

_Filled in by the agent when done._
