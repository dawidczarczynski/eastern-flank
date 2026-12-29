# TASK-346i: HUD v4: the moving map behind the main menu

- **Status**: to playtest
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

- [x] Start: the logo stands where the splash screen shows it, then moves to its place in the menu within 2.6 s while the map fades in; any key or click ends the start at once.
- [x] The map is one picture of the theatre in HUD v4 colours, seen tilted (about 50 degrees); the camera drifts slowly and always comes back, so it looks the same after an hour.
- [x] On it: brigades with their symbols and names standing upright, routes with a light running along them, rockets in an arc with a ring where they land. NATO blue, Russia red.
- [x] Places, routes and rockets are data, not constants in the code; the picture is rendered by `tools/menu_backdrop.sh`.
- [x] Home: logo 330 px wide, entries 16 px. When a page opens, the menu takes the place and size of TASK-346c (logo 195 px) and the map stays behind, dimmed; back at home it returns.
- [x] No operation or battle is loaded for it: the menu appears no later than before (measured, within 0.2 s).
- [x] 60 FPS on the RX 580 at 1920x1080 (measured, ms in the notes); an unfocused window keeps the 5 FPS of `FramePacing`.
- [x] Setting "Moving background" (on by default); off = the same map standing still and no start sequence.
- [x] The old `MenuBackdrop`, `assets/menu/battle.png` and the battle part of `tools/menu_backdrop.sh` are removed when nothing else uses them.
- [x] Screenshots at 1280x720, 1440x900 and 1920x1080 read next to the mock-up; new texts through `tr()` in English and Polish.

## Playtest (for the human)

1. Start the game: the logo does not jump between the splash screen and the menu.
2. Leave the menu open for a few minutes: the movement is calm and nothing drifts away.
3. Switch "Moving background" off.

## Player manual

Settings: Moving background.

## Out of scope

- Menu pages (346c). Showing the player's own saved campaign on the moving map. Music.

## Implementation notes

- `MenuMapCamera` (pure) gives the tilted view at a moment, `menu_map.gdshader` its reverse per pixel, `MenuLivingMap` draws routes, lights, rockets and brigades on it, `MenuIntro` plays the start once per run (not when coming back from the campaign). Everything shown is data in `data/visuals/menu_map.tres`.
- `tools/menu_backdrop.sh` draws `assets/menu/theatre_map.jpg` from `data/maps/suwalki_theatre.tres` (~6 s, headless Chromium); the result matches the mock-up's picture. The old stills `staff_map.png` and `battle.png` are gone; `MenuBackdrop` stays as the holder of the moving and the flat map. `tools/readme_screenshot.sh` no longer renders a menu picture.
- **Frame time** (RX 580, 1920x1080, uncapped, 600 frames): 3.82 ms on average, 4.93 ms at most, GPU 1.11 ms.
- **Load time of the menu** (3 runs, median "scene built"): 22.1 s, with TASK-346c 21.8 s; engine and scripts alone took 21.4 s and 21.3 s, so the menu itself went from about 0.55 s to 0.7 s (0.4 s before HUD v4).
- **Screenshots** read next to the mock-up: 1280x720 and 1920x1080 (Polish), 1440x900 (English), with moments of the map and of the start. The start was checked as single moments, not watched as a film.
- **Deviations from the mock-up**: Settings, Units and the scenario list stand over the moving map without its routes, rockets and brigades (they crossed the texts and the 3D model), Continue and Campaign over the same map seen flat, because they draw formations and routes on it; the keyboard's focus frame shows on the first entry; no names beside the brigades and no campaign name and date in the corner (human, 2026-12-29); scenario list instead of Skirmish (TASK-345d).
