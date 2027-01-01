# TASK-344: ULTRA's look becomes HIGH and the default

- **Status**: to playtest
- **Layers**: presentation + tools
- **Depends on**: TASK-342, TASK-343 (soft: TASK-328, TASK-334, TASK-336)
- **Sections**: ARCHITECTURE "Graphics quality"; GDD "Visual direction"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

Every player with a real graphics card sees the best picture without looking for a setting, and there is one look to maintain.

## Context

ADR 0056. ULTRA is `features(HIGH)` merged with `_ultra_features()`; shaders have `SCENE_LOOK` variants and readers fall back to HIGH's behaviour with `quality.get(key, …)`.

## Decisions so far

- Levels afterwards: HIGH (default), PERFORMANCE, LOW (WSL and software rendering only).
- Limits on the RX 580, every suite view and mood: HIGH 22.2 ms on average (hard), 16.6 ms (target); PERFORMANCE 16.6 ms.
- A saved or typed `ultra` leads to HIGH.

## Decisions (2027-01-01, human: "zrób 343 i 344"; the details by the agent)

1. A saved `high` is the new HIGH; who wants the faster picture picks PERFORMANCE.
2. LOW keeps the shaders without `SCENE_LOOK`; it needs them, so that code stays.
3. History: rows of ULTRA are renamed to HIGH, rows of the old look to OLD_HIGH.
4. A view between 16.6 and 22.2 ms is listed as above the target, exit code 0 (`target_ms`).
5. Split: this task switches over; code that only the old HIGH used goes in TASK-353.
6. Auto picks PERFORMANCE on graphics built into the processor.

## Acceptance criteria (testable)

- [x] Levels are LOW, PERFORMANCE, HIGH; HIGH has every switch ULTRA had and is what a real card gets.
- [x] `--quality=ultra` and a stored `ultra` lead to HIGH; the menu offers Auto, Performance, High.
- [x] `detect` gives PERFORMANCE for an integrated card, LOW as before for software and Compatibility.
- [x] The suite's limits: HIGH 22.2 ms (target 16.6 reported only), PERFORMANCE 16.6 ms.
- [x] Frame suite gate against the rows of ULTRA: same cost as ULTRA measured in turns (the single run exited 3, see notes).
- [x] `in_forest` in the rain mood stays under 22.2 ms.

## Playtest (for the human)

1. Settings, Graphics: Auto, Performance, High; the line at the bottom says "Auto picks High".
2. Start a battle on Auto: the storm-sunset picture without any setting.
3. Switch to Performance and start again: the same place, less haze in the distance, simpler shadows.
4. Main menu, Units: the models look right.

## Player manual

docs/MANUAL.md, Graphics entry: levels, default, frame rates; remove ULTRA.

## Out of scope

- Mood per battle (TASK-324).
- New visual features.

## Implementation notes

- `GraphicsQuality`: levels LOW, PERFORMANCE, HIGH; `_look_features` belongs to every level but LOW; `detect_here` asks for the renderer, the card and its type; `pick(args, detected)`.
- The name ULTRA is gone from code, tools and docs except ADRs and older tasks; comments say "the battle look". File and cache names with "ultra" (`town_green_ultra.tres`, the impostor cache) stay, so nothing has to be baked again.
- Frame history renamed (ULTRA to HIGH, old HIGH to OLD_HIGH); `tools/perf_views.json` has the limits of ADR 0056, `perf_history.py` lists views above `target_ms`.
- Tests that built maps with the old HIGH now build with the facades of the battle look. The camera jump of 10 km fills the houses within 1 km in 3.0 s instead of 2 s (facades cost more to plan; so it was on ULTRA, no test measured it): limit raised to 4 s.

Frame suite: draws and triangles of every view are those of ULTRA. The run was 0.0 to 0.6 ms slower in all views, so the gate flagged 10 of them. Old code (ULTRA) and new (HIGH) in turns, twice each, ms:

| View | ULTRA | HIGH |
|---|---|---|
| town | 16.34, 16.40 | 16.30, 16.41 |
| rural_200 | 13.94, 13.98 | 13.79, 13.96 |
| rural_1500 | 12.86, 12.96 | 12.83, 12.85 |

The machine was slower, not the code. The run is not recorded: the faster rows of f0785053 stay the baseline.

Above the target, under the limit (that run): `stress` 20.83, `scene_lake_main` 20.28, `scene_lake_200` 20.05, `in_forest` 19.83, `scene_lake_700` 19.75, `mid` 17.12, `first_fight` 17.06, `crop_field` 16.76.

Rain mood: HIGH `in_forest` 20.77, `scene_lake_main` 21.98, **`stress` 22.80, over the limit of 22.2**; PERFORMANCE at most 15.68. No battle uses rain yet (only `EF_MOOD`); TASK-324 must not ship it before that is solved.

`tools/check.sh --full`: 5537 tests; two time budgets in untouched code failed by 1 % (50.4 of 50 ms, 20.2 of 20 ms) and passed alone.
