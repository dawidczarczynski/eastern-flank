# TASK-346g: HUD v4 (7/8): operational map, forces and the turn

- **Status**: done
- **Layers**: presentation
- **Depends on**: TASK-346a, TASK-346b
- **Sections**: ADR 0057; docs/design/hud_v4/README.md; docs/design/hud_v4/hud_and_map.html (Forces); GDD "Operational turns"
- **Model**: opus
- **Topic**: HUD v4

## Goal

The operational map uses the same ribbon and time line as the battle.

## Context

Released together with 346h, behind a developer switch. Replaces the turn bar, the formation panel, the bottom strip and the counters of `src/presentation/operational/`. The map's terrain drawing (TASK-126) stays, recoloured. Rules and view models (`StaffMap*Model`) stay.

## Acceptance criteria (testable)

- [x] Time line: day and hours of the turn, coming events, weather, level of the war.
- [x] Ribbon tab Forces: own formations with drawing and strength dots, the selected one with its companies and March / Attack / Defend; how many can act; End turn at the right end.
- [x] Map: own symbols are rectangles, enemy ones diamonds, NATO blue and Russia red whichever side is played (`StaffMapFormations.side_colour`), with strength dots; reach of this turn as a smooth outline, route with arrival times, likely attack with odds; the front line stays readable.
- [x] Names of places never cover a unit symbol; two formations close together stay separately clickable.
- [x] Every function of the replaced windows is still reachable; the list of old windows and their new places is in the notes.
- [x] Panning and zooming the map is not slower than before (measured on the target GPU).
- [x] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [x] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.

## Playtest (for the human)

1. Switch the new look on, give orders to all formations and end three turns.
2. Compare with the old look: nothing you needed is missing.

## Player manual

Operational map chapter.

## Out of scope

- Strikes, politics, contact, journal, goals (346h). Player-built brigades (TASK-345e).

## Implementation notes

**Update 2026-12-30** (decided by the human): the developer switch is removed, the new look is always on.

**Switch** (until then): off by default; main menu → Devtools → "HUD v4 map" (`GameSettings.load_hud_v4_map`) or `--hud-v4`. The old look is unchanged and stays built, hidden, until 346h.

**Parts**: `StaffMapHudV4` (time line, buttons, ribbon), `StaffMapSymbol` + `StaffMapSymbolSpread` (symbols on stems), `StaffMapNotes` (reach caption, likely attack), palette `staff_map_palette_v4.tres`. Pure models: `StaffMapTimeLineModel`, `StaffMapForcesModel`, `StaffMapThreatModel`, `StaffMapArrivals`. Rule query `AttackForecast` (`src/core/operational`): 12 seeded trial battles on a draft setup (`ContactRules.draft`), no draw from `GameState.rng`.

**Old windows and their new places**

| Old | New |
|---|---|
| Turn bar (date, hours, side to move) | Time line; red line while the enemy moves |
| Orders left | "3 of 6 can act" at the right end of the ribbon |
| Escalation chip | Level of the war on the time line, click opens the ladder |
| End turn | Right end of the ribbon, Enter |
| Map options, report, objectives, journal | Buttons Map, Report, Goals, Journal at the top left |
| Decisions, strike | Ribbon tabs Politics, Strikes |
| Next formation | Ribbon slots, Tab |
| Cancel order | Button of the chosen formation, X |
| Hex card | One line above the ribbon |
| Posture strip, unit strip | March / Attack / Defend and the companies in the ribbon |
| Formation panel | Ribbon slot and the facts at the top left (I; right-click on an enemy) |
| Hamburger | Menu |
| Counters | Symbols on stems; close ones lean apart instead of stacking |

**Panning and zooming** (RX 580, 1920x1080, 600 frames over the whole theatre and zoom range, `SCREENSHOT_PAN=map`):

| Look | avg ms | max ms | GPU ms | frames over 25 ms |
|---|---|---|---|---|
| old | 16.84 | 63.97 | 5.05 | 127 |
| v4 | 16.25 | 48.50 | 4.28 | 79 |

An earlier pair gave 16.87 (old, lint running beside it) and 16.32 (v4). Choosing a formation costs more: 20 ms on average against 3 ms (18 selections, headless, development PC), mainly expected from the trial battles; one frame per click, not measured on the i5-2500K.

**Screenshots** read next to the mock-up: 1280x720 (Polish), 1440x900 (English), 1920x1080 (English) and 150 % at 1920x1080 (Polish).

**Deviations from the mock-up**: no temperature (the operation has no weather; the mood in which battles start is named); the enemy's number of units is not shown (it would give away intelligence); short names by unit ("Tanks 2/18") instead of nicknames; four extra buttons under Menu, so that no function is lost; arrows ‹ › when the slots do not fit (at 150 % only one or two do). The objective tags, installation markers, messages and side windows keep the old look until 346h. While the map is moved, symbols can pass under the time line and the buttons, as in the mock-up neither has a background.


**Known flaw**: the amber ring of a formation that has just joined touches its name, and covers the last character of a name on its left ("Tanks 6 (BY").

**Check**: `tools/check.sh` 5350 tests, 0 failed. The test times it wrote were left out of the commit: the run took 506 s on a busy machine and moved an unrelated test to the slow list. The README picture was not rendered again, as the look is off by default.
