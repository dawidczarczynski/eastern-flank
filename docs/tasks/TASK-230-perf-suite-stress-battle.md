# TASK-230: Frame budget suite – fixed benchmark cameras, a stress battle and a per-commit history

- **Status**: ready
- **Layers**: tools (`tools/perf.sh`, `tools/perf_profile.gd`, `tools/screenshot.gd`), presentation (debug-only stress setup)
- **Depends on**: –
- **Sections**: ADR 0036 (read first); ADR 0023 (perf.sh); docs/TOOLS.md `tools/perf.sh`; CLAUDE.md performance budget
- **Model**: sonnet
- **Tags**: battle-look, perf-scale

## Goal

Every later performance task (and every visual task) is judged on the same views and the same crowded battle, so a regression shows up the day it is made, not months later when cities, rail, more units and destruction have piled up.

## Acceptance criteria (testable)

- [ ] `tools/perf.sh --suite` runs a fixed list of named views in one Godot process and prints one row per view (avg / max / GPU / render-CPU ms, draws, triangles). Views (Suwałki, `true`, HIGH, 1920×1080): `overview` (default camera), `mid` (`28.0,1.72,180,0.6`, forest + lake, 23.0 ms on 2026-11-30), `shore` (`28.0,1.72,180,0.13`), `in_forest` (camera inside a forest stand, ~22 m), `stress` (below); plus the default battle overview (10.9 ms on 2026-11-30). The list lives in one data file, not in code.
- [ ] **Stress battle** (`SCREENSHOT_STRESS=1`, debug only, no rules changed): ~150 units of the existing models in company groups, 40 wrecks with smoke, 500 craters and 30 burnt circles placed through the same view paths the battle uses (events into the views, no state shortcut that a real battle cannot reach). The `stress` view looks at its densest part from 1.2 units.
- [ ] `--suite --record` appends the rows with the commit hash and date to `docs/perf/history.csv` (committed); `--suite --compare` prints the delta to the last recorded row of each view and flags any view that got > 0.5 ms or > 10 % draws worse.
- [ ] `perf_profile.gd` gets the missing breakdown rows: reeds / lake-shore layers, riparian belt, shrubs (GPU layer), grass (GPU layer), wrecks + smoke, ground marks, unit labels.
- [ ] A window smaller than the asked resolution (desktop size) no longer prints `ERROR: screenshot is (1920, 1061)` in a perf run: the perf run does not check the PNG size, or reports the real size as a note.
- [ ] First recorded baseline of all views in `docs/perf/history.csv`; the numbers also in Implementation notes.

## Playtest (for the human)

1. Run `tools/perf.sh --suite --windows` and look at the table: one row per view, nothing failed.
2. Run `SCREENSHOT_STRESS=1 tools/screenshot.sh --windows` and Read the PNG: a crowded battlefield with many company groups, wrecks smoking, craters.

## Player manual

none

## Out of scope

- Optimising anything (TASK-231 … TASK-236 do that against this suite).

## Implementation notes

_Filled in by the agent when done._
