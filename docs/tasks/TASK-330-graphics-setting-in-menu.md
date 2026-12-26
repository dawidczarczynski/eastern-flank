# TASK-330: Graphics quality in the menu's settings

- **Status**: done
- **Layers**: presentation
- **Depends on**: TASK-317b
- **Sections**: ARCHITECTURE "Graphics quality"
- **Model**: sonnet
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The player picks the graphics level in the game instead of on the command line.

## Context

Human, 2026-12-26: "leave it as it is [building detail on ULTRA only], just add a graphics quality switch in the settings of the game menu".

## Acceptance criteria (testable)

- [x] Settings has a button "GRAPHICS: AUTO (HIGH)" that steps Auto, High, Ultra; in Polish too.
- [x] The choice is stored in `user://settings.cfg` and used at the next start; other settings stay.
- [x] Battle and unit catalog use it; `--quality=` and the dev switch still win.
- [x] Tests, screenshots and the frame suite, which start without the menu, never see the stored choice.

## Playtest (for the human)

1. Main menu, Settings: press Graphics until it says ULTRA, go back and start `contact_battle`: storm light and detailed blocks.
2. Quit, start again: the button still says ULTRA. Set High: the battle looks as before.

## Player manual

Sections 10 and 12: the Graphics button.

## Out of scope

- Changing the level during a battle; offering LOW (slow renderers get it by detection); single effect switches.

## Implementation notes

- `GameSettings.QUALITIES` / `load_quality` / `save_quality`; `MainMenu` puts the choice into `GraphicsQuality.player_choice`; `GraphicsQuality.pick` is the one order of precedence for battle and catalog.
- The button copies the look of the language and sound buttons (no new element).
- Seen on a rendered settings page (Polish); switching to ULTRA in the running game is left for the playtest. `tools/check.sh`: green on the second run; in the first, `test_a_camera_jump_shows_the_crops_within_the_range_in_the_first_frame` failed under load and passed alone.
