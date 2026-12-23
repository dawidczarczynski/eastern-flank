# TASK-302: Real-size rocket impact fireball, infantry flashes and tracer glows

- **Status**: blocked
- **Layers**: presentation (`SalvoFxPool`, infantry fire flashes, tracer glows)
- **Depends on**: TASK-137
- **Sections**: TASK-137 Implementation notes (`EffectSizes`, pixel floor, before/after table)
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Split from TASK-137 ([NIGHT DECISION] 2026-12-23). TASK-137 put the listed effects at real size. Three effects were outside its list and kept their old hex-scale size:
- the rocket impact particles: the fireball is still about 200 m across, half a hex, per the orchestrator's look at `fxs330.png`;
- the infantry fire flashes;
- the tracer glows.

## Acceptance criteria (testable)

- [ ] The `SalvoFxPool` impact fireball, debris and smoke are sized in metres through `EffectSizes`: a 122 mm / Homar-K rocket impact fireball of ≈ 15–25 m and smoke ≈ 30–60 m, with the pixel floor kept at wide zoom. Tests at 144.34 m per unit, ±5 %.
- [ ] Infantry fire flashes and tracer glows are sized in metres with the same pixel floor.
- [ ] Frame suite `--compare` exits 0, then `--record`.

## Playtest (for the human)

Arena: fire a Homar-K salvo at a T-72B3 and watch from distance 1.2 and 5. The impact fireball should be a few tank lengths, not half a hex. The smoke column should stay readable from far away.

## Player manual

none

## Out of scope

- Effects already resized by TASK-137.

## Implementation notes

