# TASK-230: Frame budget suite – fixed benchmark cameras, a stress battle and a per-commit history

- **Status**: done
- **Layers**: tools (`tools/perf.sh`, `tools/perf_profile.gd`, `tools/screenshot.gd`), presentation (debug-only stress setup)
- **Depends on**: –
- **Sections**: ADR 0036 (read first); ADR 0023 (perf.sh); docs/TOOLS.md `tools/perf.sh`; CLAUDE.md performance budget
- **Model**: sonnet
- **Tags**: battle-look, perf-scale

## Goal

Every later performance task (and every visual task) is judged on the same views and the same crowded battle, so a regression shows up the day it is made, not months later when cities, rail, more units and destruction have piled up.

## Acceptance criteria (testable)

- [x] `tools/perf.sh --suite` runs a fixed list of named views in one Godot process and prints one row per view (avg / max / GPU / render-CPU ms, draws, triangles). Views (Suwałki, `true`, HIGH, 1920×1080): `overview` (default camera), `mid` (`28.0,1.72,180,0.6`, forest + lake, 23.0 ms on 2026-11-30), `shore` (`28.0,1.72,180,0.13`), `in_forest` (camera inside a forest stand, ~22 m), `stress` (below); plus the default battle overview (10.9 ms on 2026-11-30). The list lives in one data file, not in code.
- [x] **Stress battle** (`SCREENSHOT_STRESS=1`, debug only, no rules changed): ~150 units of the existing models in company groups, 40 wrecks with smoke, 500 craters and 30 burnt circles placed through the same view paths the battle uses (the views' own methods, as the existing `debug_wreck_demo`; no state shortcut that a real battle cannot reach). The `stress` view looks at its densest part from 1.2 units. *(Amended at implementation: the view path keeps at most `decals_max` decals (64 on HIGH), so 500 craters asked leave 64 live decals – the note under the table says so; that is the game's real cost today.)*
- [x] `--suite --record` appends the rows with the commit hash and date to `docs/perf/history.csv` (committed); `--suite --compare` prints the delta to the last recorded row of each view and flags any view that got > 0.5 ms or > 10 % draws worse.
- [x] `perf_profile.gd` gets the missing breakdown rows: reeds / lake-shore layers, riparian belt, shrubs (GPU layer), grass (GPU layer), wrecks + smoke, ground marks, unit labels. *(The riparian belt has no node of its own – it shapes the shrub / tree masks – so it is inside the shrub row.)*
- [x] A window smaller than the asked resolution (desktop size) no longer prints `ERROR: screenshot is (1920, 1061)` in a perf run: the perf run does not check the PNG size, or reports the real size as a note.
- [x] First recorded baseline of all views in `docs/perf/history.csv`; the numbers also in Implementation notes.

## Playtest (for the human)

1. Run `tools/perf.sh --suite --windows` and look at the table: one row per view, nothing failed.
2. Run `SCREENSHOT_STRESS=1 SCREENSHOT_SCENARIO=suwalki_battle SCREENSHOT_SCALE_PRESET=true SCREENSHOT_TIME_LIMIT=300 tools/screenshot.sh --windows` and open `.screenshots/battle.png`: a crowded field with many company groups (one marker per group), wrecks smoking and glowing, craters.
3. Optional: `tools/perf.sh --suite --compare` – every row says `+0.xx ms` against the baseline, no `REGRESSION`.

## Player manual

none

## Out of scope

- Optimising anything (TASK-231 … TASK-236 do that against this suite).

## Implementation notes

**What was done**
- `tools/perf_views.json`: the one views file (groups = map + scale preset; views = name, `focus` like SCREENSHOT_FOCUS, optional `stress`, always last). Groups `default_battle` (overview) and `suwalki` (`true`: overview, mid `28.0,1.72,180,0.6`, shore `…,0.13`, in_forest `8.08,20.97,0,0.15` – a full forest stand found on the land-cover raster, stress `20,22,30,1.2` – open field).
- `tools/perf_suite.gd` (`PerfSuite`): one group per Godot process, the camera jumps from view to view (`debug_focus_point` builds the chunks at once), 40 settle + 150 timed frames per view, prints `SUITE_ROW` / `SUITE_INFO` / `SUITE_NOTE`. Hooked into `tools/screenshot.gd` (`SCREENSHOT_SUITE=<group>`, uncapped); `SCREENSHOT_STRESS=1` photographs the stress view.
- Stress battle: `StressBattle` (pure plan, own seeded RNG, never `GameState.rng`) + `BattleController.debug_stress`: 150 models in 43 groups of 4/3 (slots 0.35–0.55 units from the hex centre, as TASK-136), 40 vehicle wrecks through the real wreck path (`begin_wreck_death`, `WreckField.adopt`, `_burn_ground`), craters + impact scorch through `GroundMarks` / `GroundMarksView.add_marks`, 30 extra burns (`burn_ground` + grass clearing). View-only: the extra `Unit`s never enter `GameState`, the views stay out of `_unit_views`. Only a group's lead keeps the hex marker and label (`UnitView.hide_markers`, tested) – with a marker per model the field was covered in overlapping hex fills.
- `tools/perf_history.py` (+ 14 tests in `tools/test_perf_history.py`, run by `tools/check.sh`): table, `--record` (refuses a run with a missing view or groups on another device / viewport / quality), `--compare` (key = device, viewport, quality, group, view, `view_hash` of the view definition; > 0.5 ms or > 10 % draws → `REGRESSION`, exit 3; warns when nothing matched). `tools/perf.sh --suite [--record] [--compare]` loops over the groups and refuses `--scenario` / SCREENSHOT_FOCUS / SCREENSHOT_CAMERA.
- `perf_profile.gd` rows: shrubs (GPU near + impostors), grass (GPU near + far), reeds (lake reeds + impostors) by chunk-node name prefix, wrecks + smoke + fire, ground marks, unit labels.
- Perf runs (probe, breakdown, suite) print `NOTE: the window is (1920, 1061), not (1920, 1080)` instead of failing; the real viewport is part of the history key.

**Finding: shader instance-uniform buffer overflow.** The stress view logged ~3 700 × "Too many instances using shader instance variables": every unit part carries camo's 3 instance uniforms, and ~190 models overflowed Godot's default global buffer (65 536), so parts lost their camo / burnt values. Stop-gap: `rendering/limits/global_shader_variables/buffer_size=262144` in project.godot (~4 MB GPU); the real fix (fewer parts per model) is now a criterion of TASK-232.

**Deviations**
- Craters: the view path keeps at most `decals_max` decals (64 on HIGH; the oldest craters are evicted first), so 500 craters asked leave 64 live decals. Kept on purpose – that is what the game draws today; the note under the table says it. TASK-238 removes the cap.
- "Events into the views": the stress battle calls the views' own methods (like `debug_wreck_demo`), not simulation events – same drawing paths, no state.
- The riparian belt has no node of its own (it shapes the shrub / tree masks), so it is inside the shrub row.
- Screenshot runs keep the scene's processing off, so per-frame script CPU of units (labels, `_process`) is not in these numbers.

**Baseline** (`docs/perf/history.csv`, RX 580, D3D12, HIGH, viewport 1920×1061; re-recorded after the commit on `7b6bf9a`, within ±0.1 ms of the table):

| group / view | avg ms | max ms | GPU ms | CPU ms | draws | k tris |
|---|---|---|---|---|---|---|
| default_battle / overview | 10.84 | 11.12 | 10.36 | 2.29 | 1335 | 347 |
| suwalki / overview | 15.79 | 17.83 | 15.26 | 2.75 | 1409 | 1265 |
| suwalki / mid | 22.95 | 23.28 | 22.39 | 3.97 | 1711 | 7651 |
| suwalki / shore | 21.61 | 22.02 | 21.07 | 3.37 | 1638 | 7225 |
| suwalki / in_forest | 20.37 | 20.79 | 19.81 | 2.48 | 927 | 7421 |
| suwalki / stress | 27.10 | 28.77 | 25.85 | 6.09 | 3155 | 5492 |

Repeatability: a second run compared +0.00…+0.09 ms on every view except in_forest (−0.25 ms; it ranged 19.8–20.6 ms over four runs), all well under the 0.5 ms flag. Four of the six views are over the 16.6 ms budget; stress doubles the render CPU (6.1 ms) and adds ~1 450 draws for 190 models and 40 wrecks.

**Tests / checks**: `tools/check.sh` green except `test_staff_map_journal_window.gd:test_a_long_operation_opens_fast` (a 50 ms wall-clock limit, 56 ms under the parallel test load; passes alone 4/4; not touched by this task). New: `test_stress_battle.gd` (8), `test_perf_suite.gd` (6), `test_unit_marker.gd` +1, `tools/test_perf_history.py` (14). Reviewed by the `reviewer` agent; its points 1–7 are fixed or recorded above.
