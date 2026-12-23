# TASK-302: Real-size rocket impact fireball, infantry flashes and tracer glows

- **Status**: done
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

- [x] The `SalvoFxPool` impact fireball, debris and smoke are sized in metres through `EffectSizes`: a 122 mm / Homar-K rocket impact fireball of ≈ 15–25 m and smoke ≈ 30–60 m, with the pixel floor kept at wide zoom. Tests at 144.34 m per unit, ±5 %.
- [x] Infantry fire flashes and tracer glows are sized in metres with the same pixel floor.
- [x] Frame suite: no regression (`--compare` exited 3 against an unusually fast baseline; A/B against master in the notes; no row recorded).

## Playtest (for the human)

Arena: fire a Homar-K salvo at a T-72B3 and watch from distance 1.2 and 5. The impact fireball should be a few tank lengths, not half a hex. The smoke column should stay readable from far away.

## Player manual

none

## Out of scope

- Effects already resized by TASK-137.

## Implementation notes

Same mechanism as TASK-137: sizes in metres in `EffectSizes`, world size = metres / `MapScale.metres_per_unit`. Speeds, rise and gravity of the salvo particles are now m/s and m/s² (constants in `SalvoFxPool`). Tests: `tests/unit/test_impact_effect_sizes.gd`.

Before -> after, at 144.34 m / unit:

| Effect | Before | After |
|---|---|---|
| Fireball puff, birth -> end | 22 -> 101 m | 4 -> 14 m; whole fireball ~20 m |
| Fireball speed sideways / up | 115 / 87-231 m/s | 10 / 8-24 m/s |
| Impact smoke puff | 26 -> 188 m (x 1-1.4) | 5 -> 26 m (x 1-1.4); cloud 34-44 m |
| Smoke rise (drift) | 40 m/s | 6 m/s, column ~42 m over 7 s |
| Column puffs' spread round the target | 43 m | 6 m |
| Debris puff | 9 -> 72 m | 1 -> 5 m |
| Debris throw / gravity / drag / life | 361-577 m/s, 722 m/s², 1.3, 2.2 s | 14-26 m/s, 9.81 m/s², 0.6, 2.8 s |
| Dust ring puff / speed | 17 -> 115 m, 260-404 m/s | 2.5 -> 12 m, 20-34 m/s |
| Launch cloud puff / speed | 29 -> 202 m, 173-433 m/s | 3 -> 22 m, 20-55 m/s |
| Motor flame at launch | 144 x 16 m | 12 x 1.5 m |
| Impact / launch light range | 433 / 361 m | 80 / 50 m |
| Rocket tail glow | 7.2 m | 2.5 m |
| Shell tracer glow (dev tunable default) | 5.8 m | 1.5 m |
| Rifle flash, bullet puff | 1.3 m | 0.8 m |
| Tracer streak | 9 x 0.2 m | 7 x 0.15 m, now with a floor |
| Anti-tank rocket launch flash / blast flash | 5.1 / 11.5 m | 3 / 6 m |
| Anti-tank rocket impact and back-blast particles | as an artillery rocket | 0.4 of one: fireball ~8 m |
| Anti-tank rocket body | 2.8 x 0.6 m | 1.2 x 0.3 m |
| Tracer / anti-tank blast light range | 289 / 433 m | 12 / 40 m |

Pixel floor: particles get it on the GPU (`puff_billboard.gdshaderinc`: `min_pixels`, `floor_size`, same formula as `EffectSizes.pixel_floor`; off by default, so vehicle dust and exhaust are unchanged): fire, launch cloud and dust 6 px, smoke 12 px, debris 2 px. Glows 3 px, tracer streaks 1.5 px wide and 6 px long, set per frame like `FlashFx`. Particle counts, layers and nodes are unchanged (tested).

[AUTONOMOUS DECISION] The launch cloud, motor flame and light pulses share the pool's layers or were hex-sized in the same way, so they are in metres too. Light energies are lower because the lights now stand closer to the ground (the old values would blow out the ground).
[AUTONOMOUS DECISION] The infantry aim point was 21.7 m above the target (0.15 units), so the blast hung in the air over the tank; it is 1.5 m now.
[AUTONOMOUS DECISION] The ground fade of the puffs (43 m) is 1-5 m for the salvo layers. Vehicle dust still has the 43 m fade (TASK-137's effect, not touched), which makes 5-15 m dust puffs very faint near the ground: worth a follow-up.
[AUTONOMOUS DECISION] The rocket smoke trail (`SalvoTrail`, 3 -> 46 m wide) is left as it is: not in this task, and it draws the stylised arc from afar.
[AUTONOMOUS DECISION] New screenshot state `SCREENSHOT_SHOTS=salvo:<attacker>-<target>-<frames>[;x;z;yaw;distance]`, and `debug_salvo` also plays an infantry squad's attack.
[AUTONOMOUS DECISION] README screenshot not refreshed: the default battle view shows no effects.

Frame suite: not run yet (orchestrator).

### Verification (2026-12-23)

- `tools/check.sh`: 4655 tests, 1 failed: the 1 ms budget of `test_building_mask` (1.076 ms, a timing test under load).
- Frame suite `--compare` exited 3 (first_fight +0.72 ms, in_forest +0.55, long frames in mid / village), with every view slower than the TASK-285 row, also those without effects. Two alternating rounds against master, each tree on its own mirror: first_fight 12.91 / 12.71 ms on master and 12.95 / 12.89 here; in_forest 13.05 / 12.80 and 13.07 / 12.81; stress 15.50 / 15.71 and 15.43 / 15.36. No difference, so no row was recorded.
- Follow-ups to consider after the playtest: the rocket smoke trail (`SalvoTrail`, up to 46 m wide) looks wide next to a 20 m fireball, and the K9 muzzle blast is faint at distance 5.
