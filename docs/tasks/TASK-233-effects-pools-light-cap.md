# TASK-233: Wreck smoke, fire lights and motion dust that scale – shared pools and a light cap

- **Status**: to playtest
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

### What exists

- `FxBudget` (`src/presentation/fx_budget.gd`, pure, tests in `tests/unit/test_fx_budget.gd`): `pick_nearest` (in view + range, nearest first, a holder counts 20 % nearer so slots do not swap), `pick_lights` (distance + 0.5 per second of age, so a young blaze beats an old one), `fade_toward` (`FADE_SECONDS` 0.8), `motion_allowed`, `limit()` reading quality data with `DEFAULTS`.
- `WreckSmokePool` (`wreck_smoke_pool.gd`): `wreck_smoke_emitters` (8) shared `GPUParticles3D` lent to the nearest in-view wrecks within `wreck_smoke_range` (30); the next nearest in view (up to `wreck_billboards_max` 24, within `wreck_billboard_range` 90) get a flat three-puff column of ONE `MultiMesh` (one draw); the rest nothing. Emission ramps in / out and the column cross-fades (0.8 s); puffs already emitted stay in world space when an emitter moves on. Selection runs every 0.1 s, fades every frame, the multimesh is rewritten only while something fades.
- `FireLightPool` (`fire_light_pool.gd`): `fire_lights_max` (8 HIGH, 2 LOW) `OmniLight3D` for ALL fire glows (`WreckView`) and death flashes (`UnitView`, via `light_pool`; without a pool the view keeps its own light, as tests / catalog do). Sources are registered with `set_source`; fade in (flash 0.04 s, fire 0.6 s) / out 0.5 s.
- `MotionFxPool` (`motion_fx_pool.gd`) + `MotionFx` pooled mode: `motion_fx_sets` (6) sets of 3 emitters (2 dust, 1 exhaust); a vehicle leases one only while it moves within `motion_fx_range` (30; released beyond 1.2x), the emitters follow the vehicle's anchors each step, a returned set rests for the puff lifetime before it is lent again (no re-tint under a lingering cloud). A standing vehicle owns no emitter node. `ParticleFx.puff_configure` was split out of `puff_emitter` for the re-configuration.
- `WreckField` builds the pools lazily from `quality` (`light_pool()`, `smoke_pool()`, `motion_pool()`, `settle()` for tests / screenshot hooks); `BattleController` gives the pools to every `UnitView`. `WreckView` is only a reporter (`smoke_point`, `smoke_factor`, fire energy). The tunables are `GraphicsQuality.features` keys (the existing home of effect budgets such as `decals_max`, `fx_lights`).
- Tools: `SCREENSHOT_STRESS_WRECKS=<n>` overrides the stress view's wreck count (`tools/perf_suite.gd`, `tools/screenshot.sh`; docs/TOOLS.md).

### Review fixes

- `FireLightPool` owns 2 x `fire_lights_max` lights: at most `fire_lights_max` serve a wanted source, a light that lost its claim keeps fading out (0.5 s) in a spare, never cut; selection is throttled to 0.1 s (`SELECT_INTERVAL`), fades and apply run every step; `set_source` updates its entry in place. `live_count()` counts claimed lights, `lit_count()` all lit ones.
- `UnitView` releases its motion set on `NOTIFICATION_PREDELETE` (works outside the tree); `MotionFx._release` guards freed pool / emitters.
- The tunables have one source: `FxBudget.DEFAULTS` is merged into `GraphicsQuality.features` (LOW overrides `fire_lights_max` = 2).

### Measurements (stress view, Suwalki true preset, 1920x1080, RX 580, HIGH/fsr2_quality, `tools/perf.sh` rows: avg ms / GPU ms / render-CPU ms / draws)

| wrecks | before | after | after, effects off (hulls and burns only) |
|---|---|---|---|
| 10 | 18.23 / 17.53 / 2.51 / 890 | 17.99 / 17.38 / 2.02 / 883 | 17.55 / 17.01 / 1.97 / 881 |
| 40 | 20.60 / 19.46 / 2.81 / 944 | 19.42 / 18.71 / 2.01 / 913 | - |
| 80 | 24.56 / 22.62 / 2.63 / 1007 | 21.12 / 20.37 / 2.13 / 936 | 19.23 / 18.71 / 2.07 / 928 |
| 160 | - | 22.27 / 21.47 / 2.18 / 950 | 20.21 / 19.74 / 2.14 / 942 |

(40 before = `--suite` row; 10 / 80 before and all after rows come from the same single-group run; the 40-after row was measured before the billboard cap of 24 was added, the 10 / 80 / 160 rows after it.) The effects' own cost (after minus effects off) is 0.4 ms GPU at 10 wrecks and 1.7 ms at 80 and at 160: it stops growing once the pools are full. Before, the effects part at 80 wrecks was about 3.9 ms and kept growing. What still grows with the wreck count is the hulls (+0.6 M triangles at 160) and the burnt circles, which are out of scope.

### Deviations

- The pool sizes and ranges are `GraphicsQuality.features` entries (with `FxBudget.DEFAULTS`), not a `.tres`: that is where the other effect budgets already live and where LOW / HIGH differ.
- Far wrecks beyond the billboard cap get no smoke at all (allowed by the criterion); the glow of a far wreck is gone too when 8 nearer fires exist, so a distant fire that burned in the old build no longer lights its surroundings (visible only as a missing orange spot in the stress screenshot far from the camera).
- LOW has no particles: no smoke, motion dust or pools of them (as before); it only keeps the death flash, now from a pool of 2 lights.
- The frame-suite stress view is measured with the scene's processing off; the pools are `PROCESS_MODE_ALWAYS` and `WreckField.settle()` is called by the screenshot hooks so the first frame is already at full strength.

### Playtest hints

1. Arena / battle: destroy 20+ vehicles in one area, zoom around: the nearest 8 wrecks in view smoke as before, the next ones show a flatter grey column, far ones none; panning must not pop (columns and emission ramp over under a second).
2. Fire glow: only the nearest 8 fires / flashes glow; kill a vehicle in front of the camera, the white-orange flash must still appear instantly.
3. Move several vehicles at once: dust and exhaust appear behind those close to the camera (within ~30 units); vehicles far away drive without dust.
4. Unverified by me: motion dust in a live match (only unit tests and the headless pool tests), the pop-free feel while panning (a still image cannot show it), LOW behaviour (no run on a LOW device).

