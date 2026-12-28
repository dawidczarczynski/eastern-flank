# TASK-346i: HUD v4: the moving map behind the main menu

- **Status**: blocked
- **Layers**: presentation
- **Depends on**: TASK-346c
- **Sections**: ADR 0057; docs/design/hud_v4/README.md ("Main menu"); docs/design/hud_v4/main_menu.html
- **Model**: sonnet
- **Topic**: HUD v4

## Goal

The game opens with a living map of the Suwałki Gap instead of a still picture.

## Context

Accepted by the human on 2026-12-28 (variant B, "living map"; a flight over the battlefield and a dive from the map into the battle were not chosen). Replaces `MenuBackdrop` with its two stills and the jagged shard. TASK-346c builds the menu itself on a still map.

## Acceptance criteria (testable)

- [ ] Start: the logo stands where the splash screen shows it, then moves to its place in the menu within 2.6 s while the map fades in; any key or click ends the start at once.
- [ ] The map is one picture of the theatre in HUD v4 colours, seen tilted (about 50 degrees); the camera drifts slowly and always comes back, so it looks the same after an hour.
- [ ] On it: brigades with their symbols and names standing upright, routes with a light running along them, rockets in an arc with a ring where they land. NATO blue, Russia red.
- [ ] Places, routes and rockets are data, not constants in the code; the picture is rendered by `tools/menu_backdrop.sh`.
- [ ] Home: logo 330 px wide, entries 16 px. When a page opens, the menu takes the place and size of TASK-346c (logo 195 px) and the map stays behind, dimmed; back at home it returns.
- [ ] No operation or battle is loaded for it: the menu appears no later than before (measured, within 0.2 s).
- [ ] 60 FPS on the RX 580 at 1920x1080 (measured, ms in the notes); an unfocused window keeps the 5 FPS of `FramePacing`.
- [ ] Setting "Moving background" (on by default); off = the same map standing still and no start sequence.
- [ ] The old `MenuBackdrop`, `assets/menu/battle.png` and the battle part of `tools/menu_backdrop.sh` are removed when nothing else uses them.
- [ ] Screenshots at 1280x720, 1440x900 and 1920x1080 read next to the mock-up; new texts through `tr()` in English and Polish.

## Playtest (for the human)

1. Start the game: the logo does not jump between the splash screen and the menu.
2. Leave the menu open for a few minutes: the movement is calm and nothing drifts away.
3. Switch "Moving background" off.

## Player manual

Settings: Moving background.

## Out of scope

- Menu pages (346c). Showing the player's own saved campaign on the moving map. Music.

## Implementation notes

_Not started._
