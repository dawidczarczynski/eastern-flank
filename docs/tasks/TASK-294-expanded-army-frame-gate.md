# TASK-294: Expanded armies in the stress battle and the frame suite gate

- **Status**: to playtest
- **Layers**: presentation, perf
- **Depends on**: TASK-230, TASK-281, TASK-291, TASK-293 (soft: TASK-344, TASK-328)
- **Sections**: GDD "Units" → "Vehicle-level battle units" (AI, performance and auto-resolve targets); CLAUDE.md "Performance budget"
- **Model**: sonnet
- **Topic**: Performance
- **Tags**: units, battle-look

## Goal

Two expanded battalions on the map keep the frame limits of ADR 0056 on the target GPU.

## Acceptance criteria (testable)

- [x] The stress battle (TASK-230) can run with the expansion: 2 × 60 units at cap 60 plus its wrecks and craters.
- [x] On the RX 580 (ADR 0056): the full look ≤ 22.2 ms avg (hard; target 16.6), PERFORMANCE ≤ 16.6 ms avg, at Suwałki `start`, `overview`, `mid`, `village`, `first_fight` and `stress` with the expanded armies.
- [x] Unit draws (visible) ≤ 1.15 per unit at the stress view (TASK-232: 169 for ~150), ≤ 8 per model (`UnitRenderRules.max_draws`).
- [x] Unit markers for 120 units stay within the HUD budget (measured, ms in notes).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Flag on, stress battle with expanded armies: pan and zoom across the front – no visible stutter, FPS counter ≥ 60.

## Player manual

None.

## Out of scope

- New unit LODs beyond what the budget needs.

## Implementation notes

- New suite group `suwalki_vehicles` in `tools/perf_views.json` (`"vehicles": true`): the Suwałki battle with both forces twice (`StressBattle.expanded_setup`, cap 60: 118 units stand on the map), at the six views. Its `v_stress` view puts those real units into the crowd (`BattleController._crowd_units`) with their symbols, ground circles, reach and the full ribbon, plus 40 wrecks, 500 craters, 70 burns. The old `stress` view (150 view-only models) stays as it was.
- Result on the RX 580, 1920x1080, final code:

| View | HIGH avg ms (limit 22.2) | PERFORMANCE avg ms (limit 16.6) |
|---|---|---|
| v_start | 14.05 | 10.81 |
| v_overview | 13.01 | 9.65 |
| v_mid | 17.68 | 12.94 |
| v_village | 15.43 | 11.16 |
| v_first_fight | 17.77 | 12.65 |
| v_stress | 21.24 | 15.81 |

- No blocking compiles. `v_stress` has little room left: about 1 ms on HIGH, 0.8 ms on PERFORMANCE.
- Unit draws at `v_stress`, by a run without units (`SCREENSHOT_CLEAN=units` now also counts while a suite is timed): 67 in the picture for 118 units (0.57 per unit, limit 1.15) and 161 in shadows; units cost about 1.5-1.8 ms.
- Symbols: laid out every frame in play, but the suite holds the battle, so the suite times it apart and prints it: 2.2 ms before, 1.2 ms now (platoons off the screen are left out, cheap tests first). No number for a HUD budget is written anywhere; 1.2 ms of CPU beside 3.2 ms of render CPU leaves the frame limited by the GPU.
- **Gate: a full `--suite --compare` exits 3, so nothing was recorded** (the tool records only whole runs, and this run would put the spikes into the baseline). Averages, draws and compiles are fine in every view; what fails are single worst frames: scene_estate_700 20.5 ms (15.0), scene_estate_street 18.6 (15.5), scene_lake_700 26.4 (19.7), rural_700 19.1 (12.6).
- About those spikes: they were there before TASK-361 and this task (parent 65a0fad5: rural_700 19.2, scene_estate_700 22.6). Measured alone, `rural_hex` gives rural_700 12.8 and 12.6, with a spike in another view in one run; f0785053, the commit of the recorded rows, gave 24.4 ms in rural_1500 in one of two runs and 11.0 in the other. So at least part of it is chance, yet the 700 m views spike in most whole runs, which is not explained.

[NIGHT DECISION] Two real battalions instead of 120 more view-only models: only so the symbols, circles and ribbon are part of the test. The gate itself was not changed.
