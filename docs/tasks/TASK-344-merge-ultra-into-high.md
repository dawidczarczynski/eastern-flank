# TASK-344: ULTRA's look becomes HIGH and the default

- **Status**: in progress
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
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 against the rows of ULTRA, recorded.
- [ ] `in_forest` in the rain mood stays under 22.2 ms.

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

_Idea only._
