# TASK-346j: HUD v4: installation markers and the remaining windows of the operational map

- **Status**: in progress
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

- [ ] Map options, turn report, country card, menu and exit confirmation, messages (for example "Belarus joins Russia"), war level ladder, order ring, installation card, border warning and goal tags follow `map_windows.html` (accepted by the human 2026-12-29: variant A, glass panels).

- [ ] Texts in English and Polish; read at 1440x900 and at 150 % HUD size; the old look stays as it is while the switch is off (test).

## Out of scope

- Strikes, politics, battle begins, journal, goals window, end of the campaign (346h).

## Implementation notes

**Step 1, installation markers: built, waiting for the playtest.** Step 2, the windows: not started, needs its scope and designs.

- `StaffMapInstallationMarker` draws the badge when `StaffMapPalette.hud_v4` is set; `StaffMapSymbolSpread.badges` puts it on its place or, when a goal mark or another badge is there, beside it. Missile traces, bursts and target corners follow the badge (`StaffMapInstallations.shift_at`).
- Place names now keep clear of the goal rings as well, and are measured again when the HUD size changes.
- **Panning and zooming** (RX 580, 1920x1080, 600 frames): old look 16.49 ms on average, 122 frames over 25 ms; v4 with badges 16.49 ms, 82 frames.
- **Screenshots** read next to the design: 1440x900 (English) and 150 % at 1920x1080 (Polish), strike mode at 1440x900.
- **Deviation**: the name does not stand beside a badge that is pointed at. The information card with the name, state and strike notes still opens there in its old look; it belongs to step 2.
- Formations as strike targets keep their round amber and blue rings on the ground (346h).
- `tools/screenshot.sh`: `SCREENSHOT_STAFF_LOOK` now wins over the saved developer switch; new token `integrity:<id>:<0-100>`.
