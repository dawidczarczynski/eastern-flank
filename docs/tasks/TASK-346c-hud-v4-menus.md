# TASK-346c: HUD v4 (3/8): main menu, units, settings and loading screen

- **Status**: to playtest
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

- [x] Main menu: logo 195 px wide, entries Continue, Campaign, scenario list, Units, Settings, Quit; the page of the chosen entry opens beside the menu without a new screen; keyboard and mouse both work.
- [x] Continue shows the saved campaign (date, turn, side) on the map and opens it; without a save the entry is disabled.
- [x] Campaign: choice of side, as today, with the texts of the mock-up filled from the operation's data.
- [x] Units: replaces the look of the unit catalog; every function of today's catalog (TASK-084) stays; the ribbon holds the units of both factions.
- [x] Settings: every setting that exists today is still there, plus HUD size.
- [x] Loading: logo, name of the battle, task of the player, real progress with the name of the stage, one hint.
- [x] Load time of the menu and of a battle does not grow (measured before and after, within 0.2 s).
- [x] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [x] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.

## Playtest (for the human)

1. Start the game: splash, menu and loading screen follow each other without a jump in colour.
2. Open every menu entry with the mouse, then with the keyboard only.

## Player manual

Main menu, Settings (HUD size).

## Out of scope

- Skirmish page (TASK-345d), brigade builder (TASK-345c).

## Implementation notes

- **Menu**: `MainMenu` shows the logo and entries over `MenuBackdrop`; the page of the chosen entry (`MenuPage` and its subclasses `menu_*_page.gd`) opens beside them. The windows `side_select_window.gd` and `unit_catalog.gd/.tscn` are gone.
- **Continue** reads `CampaignSummary`, written beside each save as `<save>.summary`; an older save without one shows its turn and side from the save itself. The save is replayed only when the player opens it.
- **Units**: `CatalogStage`, its animations and the orbit camera stay; the picture is transparent, so the page sets MSAA 4x and no TAA / FSR2 / glow (they lose the transparency). The model keeps its real colours on a blue see-through disc (human, 2026-12-29, variant A), instead of the mock-up's blue drawing.
- **Load time** (RX 580, 3 runs each, median). Menu "scene built": 21.8 s before, 21.8 s after; without engine and scripts 0.4 s → 0.6 s, about 0.15 s more. Battle (`suwalki_battle`, `LOAD_FULL=0`): 43.9 s before, 42.8 s after.
- **Screenshots** read next to the mock-up: 1280x720 (Polish), 1440x900 (English), 1920x1080 at 100 % and 150 %, and the loading screen at 1440x900.
- **Deviations from the mock-up**: scenario list instead of Skirmish (TASK-345d); battalions and companies as the game counts them, not brigades, and formations named "2/15"; Graphics Auto / High / Ultra until TASK-344; no Price on the Units page (the game has none), but hit points, model size and all animations of the old catalog; a hint about turning the model above the ribbon; no "Next: … can move" note, flags or seed; the loading screen has no row of unit drawings (load time); formations that the screen edge or the ribbon would cut are left out on the Continue map.
- `assets/menu/staff_map.png`, `battle.png` and `tools/menu_backdrop.sh` are no longer used by the menu; TASK-346i decides about them.
