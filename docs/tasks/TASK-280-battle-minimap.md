# TASK-280: Battle HUD minimap with navigation and the zoom strip (bottom-right)

- **Status**: ready
- **Layers**: presentation
- **Depends on**: – (builds on TASK-267, done)
- **Sections**: docs/design/hud_v3/README.md "09 Minimap with zoom strip" and "08 Zoom indicator" (mockup `docs/design/hud_v3/battle_minimap.html`, variant B with buttons B1 "end caps", accepted 2026-12-22)
- **Model**: sonnet
- **Topic**: UI

## Goal

The player sees the whole battle map in the bottom-right corner, where the camera is looking, and moves the camera by clicking or dragging on it; the zoom tape moves from the left edge into the same block.

## Acceptance criteria (testable)

- [ ] Block per §09: `MAP · ZOOM` tab + extent meta, framed panel 306 px wide at right 18 / bottom 98 px; nothing in the header row besides tab and meta.
- [ ] Map rect 292 × 202, letterboxed to the map's aspect, north up; the terrain raster (open / forest / water / built-up / roads / rail in the §09 colours) is baked once when the battle loads, not per frame; its bake time is logged and stays under 50 ms on Suwałki (or runs on `WorkerThreadPool` behind the loading screen).
- [ ] Units: own squares, enemy diamonds (the same units the 3D map shows), selected unit bracketed; positions update after every move event; a unit newly appearing / spotted gets the 1.5 s red ring pulse.
- [ ] Camera footprint = the 4 corners of the screen projected to the ground plane (ray-plane at the target height), drawn as a trapezoid; it turns with Q/E and scales with zoom; target dot and dashed line to the camera.
- [ ] Pure maths in a tested static class (`MinimapMath`, `tests/unit/test_minimap_math.gd`): world ↔ minimap point (with letterbox), footprint corners for a given target / yaw / distance / pitch / FOV, click → camera target clamped to `CameraRig.bounds()`.
- [ ] LMB click on the map → `CameraRig` target eases there in 0.25 s, yaw and distance unchanged; LMB drag moves the target live; the click does not reach the 3D map (no selection / deselection under the HUD).
- [ ] Wheel over the block zooms by one notch, the same as over the map; `−` / `+` end caps zoom one notch, disabled at MAX / MIN.
- [ ] Round controls: north arrow (shows yaw; click turns the camera to yaw 0), reset `⌂` (same as Home / bottom-bar RESET).
- [ ] Zoom strip per §09: horizontal log tape 120 px / decade with the §08 ticks, labels, hex mark, readout format, MIN / MAX, ALT and idle fade (only the strip dims, the map never does); `ZoomScale` reused, `ZoomIndicator` at the left edge removed.
- [ ] Hover: frame line amber .7, `HEX cc·rr` under the cursor in the strip; button hover / pressed / tooltip as the bottom bar's icon buttons (texts via `tr()`, en + pl).
- [ ] `M` collapses the block to its header and back (battle only; the staff map's `M` is untouched).
- [ ] Screenshot at 1440×900 compared with the mockup's context frame (B); deviations listed in Implementation notes.

## Playtest (for the human)

1. Start a battle: the `MAP · ZOOM` block sits in the bottom-right corner above End turn; the left edge has no zoom tape any more.
2. The amber trapezoid on the minimap covers the part of the map on screen; press Q/E – it turns; scroll – it grows / shrinks and the strip's readout follows.
3. Click somewhere on the minimap: the camera glides there, nothing on the map gets selected. Drag on the minimap: the view follows the cursor.
4. Click `+` / `−` at the strip's ends, the round `⌂` (view resets) and the north arrow (camera turns to north). Hover a button: tooltip with its key.
5. Move a unit: its square moves on the minimap. Press `M`: the block folds to its header; `M` again restores it.

## Player manual

Battle HUD: minimap in the bottom-right corner (click / drag to move the camera, wheel to zoom, `M` to fold, `⌂` reset, north arrow faces north); the zoom tape now sits under the minimap.

## Out of scope

- Last-known enemy positions / fog of war (the battle has no spotting yet – the minimap shows what the 3D map shows).
- Hex grid on the minimap; orders from the minimap (RMB); minimap on the staff map.
- Variants A, C and button rail B2 of the mockup (reference only).

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations._

- Design: `/design-ui` proposal 2026-12-22, the human picked variant B and, after a revision of the buttons (the key-cap buttons above the frame did not fit HUD v3), the B1 "end caps" placement: `−` / `+` as the zoom strip's end caps, reset as a round map control next to the north arrow. Spec in docs/design/hud_v3/README.md §09.
