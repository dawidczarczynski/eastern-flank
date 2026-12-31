# TASK-346f: HUD v4 (6/8): deployment, pause and battle result

- **Status**: done
- **Layers**: presentation
- **Depends on**: TASK-346d (soft: TASK-291)
- **Sections**: ADR 0057; docs/design/hud_v4/README.md; docs/design/hud_v4/screens.html (Deployment, Pause, Won, Lost, Draw)
- **Model**: sonnet
- **Topic**: HUD v4

## Goal

The battle starts with placing the units and ends with a clear picture of how it went.

## Context

The placement rules come from TASK-210 and TASK-291. The human accepted placing by hand with a "Place for me" button (2026-12-28). The result screen also gives a single battle its way out (TASK-159).

**Decided by the human 2026-12-31**: this task no longer waits for TASK-291. "Place for me" uses the placement rules of today (`Deployment`, TASK-210); formations per platoon and distance to trees come with TASK-291.

## Acceptance criteria (testable)

- [x] Deployment: choose a unit in the ribbon, click its place; an invalid place shows its reason at the cursor; "Place for me" fills in the rest with valid places; "Start battle" works only when all are placed.
- [x] Pause (`Esc`): Resume, Settings, Leave the battle, with a sentence saying what is lost.
- [x] Result: won, lost or draw with the reason, both sides' units with the lost ones dimmed, strength left, losses per turn; the sums equal `BattleResult` (test).
- [x] After a campaign battle one button leads back to the map; after a single battle: fight again, change setup, main menu.
- [x] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [x] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.

## Playtest (for the human)

1. Place three units by hand, the rest with "Place for me", start.
2. Finish a single battle and a campaign battle: each offers the right way on.

## Player manual

Deployment, pause, battle result.

## Out of scope

- Skirmish setup (TASK-345d).

## Implementation notes

Playtested by the human 2026-12-31.

**Core** (`src/core/`): placing by hand (`BeginDeploymentCommand(players, true)`, `GameState.is_placed` / `unplaced_units`, `PlaceRemainingCommand`, `units_unplaced`, events `unit_deployed` with `newly_placed`, `unit_unplaced`, `units_not_placed`) and `BattleLosses` (strength lost per turn).

**Presentation**:
- Deployment: `DeploymentScreen` / `DeploymentModel` / `DeploymentMarks` / `PlacementTag` (words at the cursor without a panel). Unplaced units have no model, label, minimap dot or pick (`UnitView.off_map`). Ribbon: tick when placed, "n/m" per platoon slot, right end "Still to place: n" or "All in place", "Place for me", "Start battle". The camera centres on the area when the phase starts.
- Pause: `BattlePause` replaces the `BattleMenu` window and its confirm (both removed; `StaffMapMenuWindow` / `StaffMapExitConfirm` stay, the staff map uses them). Settings = `MenuSettingsPage` with `in_battle` (HUD size, sound, volumes and a note; language and graphics are left out).
- Result: `BattleResultScreen`, `BattleFleetStrip`, `BattleLossChart`, `battle_result_backdrop.gdshader`, pure `BattleSummaryModel` (tests compare it with `BattleResult`). The banner is gone from the battle HUD; `TurnBanner` is the staff map's only.

**Old place -> new place**: banner and "Report to staff" -> result screen, "Back to the map" (`Enter`); battle menu -> pause panel; "Deployment, before turn n" in the time line -> "Place your units" with the mission sentence; "n units to place" bar -> ribbon's right end; placement card at the cursor -> two lines of text.

**Decisions**: leaving takes two clicks in the same panel (the red "Yes, leave" replaces the rows); the save row reads "Save record", because a single battle cannot be continued from it; after `game_over` the pause closes and `Esc` does not open it.

**Deviations from the mock-up**: no "Enemy expected" arrow; no unit symbol on the ghost; no readiness and no retreat town (no data); the chart shows strength lost, not units, has no event labels and names the sides "You" / "Enemy"; the deployment keeps the prompt line, the idle prompt and "Reset places"; the sight area is the existing range overlay with its rings.

**Screenshot shots**: `deploy:partial|placed`, `pause`, `leave`, `settings`, `result:<kind>`, `report:<kind>` (several kinds per run get their own file).

**Frame budget**: HUD only; on the 3D map only the deployment area and ghost colours changed, nothing during play, so `tools/perf.sh` was not run.

**After the review** (2026-12-31): the next unit's ghost now waits for a move of the mouse (it stood on the unit just placed); the result screen's buttons click; the empty part of the strength bar is pale, not blue; "Yes, leave" during the enemy's playback leaves once the events were shown; no Save button in a battle from a setup, where it did nothing; tooltip and loading hint describe placing by hand. TASK-159 (way out after a single battle) is covered here.

**Checks**: last full `tools/check.sh`: 5365 tests, 2 failed: a missing text row (fixed, its test file passes) and `test_unit_model_contract.gd:test_every_model_builds_cold_within_the_time_budget`, a time budget in code this task does not touch, run on a loaded computer (the file passes alone). Frame suite not run: nothing drawn in the 3D scene during play changed.
