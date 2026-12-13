# TASK-267: Battle HUD zoom indicator (altimeter tape in metres)

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: –
- **Sections**: docs/design/hud_v3/README.md "08 Zoom indicator" (mockup `docs/design/hud_v3/zoom_indicator.html`, variant A, accepted 2026-12-13)
- **Model**: sonnet

## Goal

The player always sees how far the battle camera is, in metres, on a vertical tape at the left edge that slides as they zoom.

## Acceptance criteria (testable)

- [x] The value is the camera distance to its look-at point: `CameraRig.distance() × MapScale.metres_per_unit` (25 m … 6.5 km; the camera limits were changed from 26 m / 6.64 km to round metres, human 2026-12-13); the tape is logarithmic, 150 px per decade, the current value at the tape centre.
- [x] Ticks: labelled majors at 25 / 50 / 100 / 250 / 500 / 1k / 2.5k / 5k m, minors at the other 1–9 × 10ⁿ, only inside [min, max]; outside the range a thin hatch.
- [x] Readout `480 m` below 1 km, `3.46 km` from 1 km (2 decimals below 10 km); `MIN` / `MAX` tag at the zoom limits.
- [x] `ALT` line: camera height above the look-at point in the same format.
- [x] Hex mark at one hex across (√3 × metres_per_unit × HEX_SIZE = 250 m).
- [x] Display only (`MOUSE_FILTER_IGNORE`); readout amber while zooming; 1.5 s after the last change the indicator fades to 55 % in 0.3 s; tape eases to a new value in ~0.12 s.
- [x] Placement: left 18 px, tape centre on the vertical centre of the play area above the bottom bar.
- [x] Pure scale maths (log mapping, ticks, format, limit, idle alpha) in a tested static class.

## Playtest (for the human)

1. Start a battle; the `ZOOM` tape sits at the left edge, middle of the screen, dimmed, reading ~3.46 km.
2. Scroll the wheel in and out: the tape slides (one notch = the same step), the readout turns amber and follows; at the closest zoom it reads `25 m` with `MIN`, at the farthest `6.50 km` with `MAX`.
3. Stop scrolling: after ~1.5 s the indicator dims again. Clicking on it does nothing (clicks pass to the map).

## Player manual

Battle HUD: the zoom tape at the left edge shows the camera distance in metres (and the camera height, ALT); the hex mark on it is one hex (250 m).

## Out of scope

- Zooming by dragging the tape; the staff map.

## Implementation notes

- Design: `/design-ui` proposal, the human picked variant A (altimeter tape), distance to the look-at point as the main number, display only (2026-12-13); spec in docs/design/hud_v3/README.md §08, mockup moved to `docs/design/hud_v3/zoom_indicator.html`.
- `ZoomScale` (pure, `tests/unit/test_zoom_scale.gd`): log mapping 150 px / decade, ticks, readout format, MIN / MAX, idle alpha, hex metres. `ZoomIndicator` draws tab, framed tape, hatch outside the range, ticks / labels with edge fade, hex mark, pointer, chip and ALT in one `_draw`; `BattleHud.set_zoom` feeds it, `BattleController` calls it every frame and after build / debug camera moves (screenshot runs do not process the scene, so it then snaps without easing). `CameraRig.height_above_target()` gives ALT (without shake).
- Deviation from the mockup: when idle only the content (ticks, text, frame, tab) dims to 55 %; the panel fill stays at full opacity, so the tape stays readable over bright fields (whole-element opacity made the map shine through).
- HUD-only: no frame suite run. Screenshots checked at 1440x900 (173 m, 26 m MIN) and the README shot (1.59 km).
- Zoom limits changed to round metres (human 2026-12-13): `CameraMath.MIN_DISTANCE_M` 25 / `MAX_DISTANCE_M` 6500, the world-unit constants derive from them via `MapScale.DEFAULT_METRES_PER_UNIT` (was 0.18 = 26 m / 46 = 6.64 km). No frame-suite view sits between the old and new limits (closer views use the debug override, the overview starts at 24), so the suite pictures are unchanged.
- Known: the ALT line sits on the map without a panel and is faint over bright ground.
