# TASK-346c: HUD v4 (3/8): main menu, units, settings and loading screen

- **Status**: blocked
- **Layers**: presentation
- **Depends on**: TASK-346a, TASK-346b
- **Sections**: ADR 0057; docs/design/hud_v4/README.md; docs/design/hud_v4/screens.html (Continue, Campaign, Units, Settings, Loading)
- **Model**: sonnet
- **Topic**: HUD v4

## Goal

The first thing the player sees has the new look, from the splash screen to the loaded map.

## Context

The splash screen (`assets/branding/splash.png`) and `logo_hud.png` are already in the game's new colours (2026-12-28). The menu entry Skirmish and its page come with TASK-345d; until then the menu keeps the scenario list under its present name. The map behind the menu stands still here; it starts moving with TASK-346i.

## Acceptance criteria (testable)

- [ ] Main menu: logo 195 px wide, entries Continue, Campaign, scenario list, Units, Settings, Quit; the page of the chosen entry opens beside the menu without a new screen; keyboard and mouse both work.
- [ ] Continue shows the saved campaign (date, turn, side) on the map and opens it; without a save the entry is disabled.
- [ ] Campaign: choice of side, as today, with the texts of the mock-up filled from the operation's data.
- [ ] Units: replaces the look of the unit catalog; every function of today's catalog (TASK-084) stays; the ribbon holds the units of both factions.
- [ ] Settings: every setting that exists today is still there, plus HUD size.
- [ ] Loading: logo, name of the battle, task of the player, real progress with the name of the stage, one hint.
- [ ] Load time of the menu and of a battle does not grow (measured before and after, within 0.2 s).
- [ ] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [ ] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.

## Playtest (for the human)

1. Start the game: splash, menu and loading screen follow each other without a jump in colour.
2. Open every menu entry with the mouse, then with the keyboard only.

## Player manual

Main menu, Settings (HUD size).

## Out of scope

- Skirmish page (TASK-345d), brigade builder (TASK-345c).

## Implementation notes

_Not started._
