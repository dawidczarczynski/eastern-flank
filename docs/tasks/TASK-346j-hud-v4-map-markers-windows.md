# TASK-346j: HUD v4: installation markers and the remaining windows of the operational map

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: TASK-346g
- **Sections**: ADR 0057; docs/design/hud_v4/README.md ("Installation markers", "Controls", "Windows, cards and messages"); docs/design/hud_v4/installation_markers.html, map_windows.html
- **Model**: opus
- **Topic**: HUD v4

## Goal

Nothing on the operational map keeps the old amber or hexagonal look that no other HUD v4 task names.

## Context

Found in the playtest of TASK-346g (2026-12-29). TASK-346h removes the old look but does not name these parts. Behind the same developer switch as 346g; to be done before 346h.

## Acceptance criteria (testable)

- [x] Installation markers follow `installation_markers.html` (accepted by the human 2026-12-29: round badge): airfield, depot, command post, air defence; pointed at, damaged, destroyed, silenced, strike target.
- [x] Several installations at one place stand side by side, each clickable; no formation symbol or place name covers them (test).

- [x] Map options, turn report, country card, menu and exit confirmation, messages (for example "Belarus joins Russia"), war level ladder, order ring, installation card, border warning and goal tags follow `map_windows.html` (accepted by the human 2026-12-29: variant A, glass panels).

- [x] Texts in English and Polish; read at 1440x900 and at 150 % HUD size; the old look stays as it is while the switch is off (test).

## Out of scope

- Strikes, politics, battle begins, journal, goals window, end of the campaign (346h).

## Implementation notes

**Step 1, installation markers, and step 2, windows, cards and messages: built, waiting for the playtest.**

- `StaffMapInstallationMarker` draws the badge when `StaffMapPalette.hud_v4` is set; `StaffMapSymbolSpread.badges` puts it on its place or, when a goal mark or another badge is there, beside it. Missile traces, bursts and target corners follow the badge (`StaffMapInstallations.shift_at`).
- Place names now keep clear of the goal rings as well, and are measured again when the HUD size changes.
- **Panning and zooming** (RX 580, 1920x1080, 600 frames): old look 16.49 ms on average, 122 frames over 25 ms; v4 with badges 16.49 ms, 82 frames.
- **Screenshots** read next to the design: 1440x900 (English) and 150 % at 1920x1080 (Polish), strike mode at 1440x900.
- **Deviation**: the name does not stand beside a badge that is pointed at. The information card with the name, state and strike notes still opens there in its old look; it belongs to step 2.
- Formations as strike targets keep their round amber and blue rings on the ground (346h).
- `tools/screenshot.sh`: `SCREENSHOT_STAFF_LOOK` now wins over the saved developer switch; new token `integrity:<id>:<0-100>`.

### Step 2, windows, cards and messages

- `FramedPanel.use_glass()` is the shared panel (heading, padding, radius, optional dimming behind a question); `StaffMapWindow` docks it at 14, 78 px. Every window takes `hud_v4` in its constructor; without it nothing changes.
- New: `StaffMapLevelsWindow` (a click on the war level; before, it opened the Politics tab), `StaffMapOrderArc` (stands in for `RadialRing`, same slots and keys), `HudMoveNotice` (instead of `TurnBanner`), `HudRow`, `HudRowButton`.
- One window at a time at the left, also for the report and the country card; the facts of a formation hide while a window is open. Place names make room for the order arc, the words of the main goal for the symbols.
- The border question can now be answered with the mouse as well.
- The rows of the map window follow the keys G, N, B, P and V too (they stayed as they were in the old look as well).
- **Deviations from the design**: the report has no date in its heading and its words may take two lines (real place names are long); the installation card also names the country and, for air defence, its type and radius, so it is 220 px wide; "Info" is a fifth order in the arc; the marks inside the goal rings keep the shapes of the sides instead of a dot.
- Strike windows, Politics, Journal, Goals, battle notices and the end of the campaign keep the old look (346h).
- **Panning and zooming with step 2** (RX 580, 1920x1080, 600 frames, two runs each): v4 16.52 and 15.46 ms, old look 15.74 and 15.29 ms. One frame of 146 ms in the first v4 run did not come back in the second.
- `tools/check.sh`: 5370 tests, 0 failed (the slow ones, only in `--full`, were not run). A second run, after only status and notes had changed, failed two timing tests of `test_building_field.gd` while another session was using the computer (113.8 ms against 50, 2121 ms against 2000). Alone they passed once; the 50 ms one missed by 2 ms the other time. This task does not touch that code.
