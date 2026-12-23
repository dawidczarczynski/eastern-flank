# TASK-280: Battle HUD minimap with navigation and the zoom strip (bottom-right)

- **Status**: done
- **Layers**: presentation
- **Depends on**: – (builds on TASK-267, done)
- **Sections**: docs/design/hud_v3/README.md "09 Minimap with zoom strip" and "08 Zoom indicator" (mockup `docs/design/hud_v3/battle_minimap.html`, variant B with buttons B1 "end caps", accepted 2026-12-22)
- **Model**: sonnet
- **Topic**: UI

## Goal

The player sees the whole battle map in the bottom-right corner, where the camera is looking, and moves the camera by clicking or dragging on it; the zoom tape moves from the left edge into the same block.

## Acceptance criteria (testable)

- [x] Block per §09: `MAP · ZOOM` tab + extent meta, framed panel 306 px wide at right 18 / bottom 98 px; nothing in the header row besides tab and meta.
- [x] Map rect 292 × 202, letterboxed to the map's aspect, north up; the terrain raster (open / forest / water / built-up / roads / rail in the §09 colours) is baked once when the battle loads, not per frame; its bake time is logged and stays under 50 ms on Suwałki (or runs on `WorkerThreadPool` behind the loading screen).
- [x] Units: own squares, enemy diamonds (the same units the 3D map shows), selected unit bracketed; positions update after every move event; a unit newly appearing / spotted gets the 1.5 s red ring pulse.
- [x] Camera footprint = the 4 corners of the screen projected to the ground plane (ray-plane at the target height), drawn as a trapezoid; it turns with Q/E and scales with zoom; target dot and dashed line to the camera.
- [x] Pure maths in a tested static class (`MinimapMath`, `tests/unit/test_minimap_math.gd`): world ↔ minimap point (with letterbox), footprint corners for a given target / yaw / distance / pitch / FOV, click → camera target clamped to `CameraRig.bounds()`.
- [x] LMB click on the map → `CameraRig` target eases there in 0.25 s, yaw and distance unchanged; LMB drag moves the target live; the click does not reach the 3D map (no selection / deselection under the HUD).
- [x] Wheel over the block zooms by one notch, the same as over the map; `−` / `+` end caps zoom one notch, disabled at MAX / MIN.
- [x] Round controls: north arrow (shows yaw; click turns the camera to yaw 0), reset `⌂` (same as Home / bottom-bar RESET).
- [x] Zoom strip per §09: horizontal log tape 120 px / decade with the §08 ticks, labels, hex mark, readout format, MIN / MAX, ALT and idle fade (only the strip dims, the map never does); `ZoomScale` reused, `ZoomIndicator` at the left edge removed.
- [x] Hover: frame line amber .7, `HEX cc·rr` under the cursor in the strip; button hover / pressed / tooltip as the bottom bar's icon buttons (texts via `tr()`, en + pl).
- [x] `M` collapses the block to its header and back (battle only; the staff map's `M` is untouched).
- [x] Screenshot at 1440×900 compared with the mockup's context frame (B); deviations listed in Implementation notes.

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


- Design: `/design-ui` proposal 2026-12-22, the human picked variant B and, after a revision of the buttons (the key-cap buttons above the frame did not fit HUD v3), the B1 "end caps" placement: `−` / `+` as the zoom strip's end caps, reset as a round map control next to the north arrow. Spec in docs/design/hud_v3/README.md §09.
- Human 2026-12-22 (playtest follow-up, TASK-280b): `M` / the handle slide the block out to the right edge (0.2 s ease out) instead of folding it to its header; a narrow `◂ MAP` handle (22 × 80, amber tab) stays at the edge, a `▸` button at the header's right end hides it; the fold state is gone (`BattleMinimap.collapsed` = slid out, `slide_progress()`, `advance_slide()`, `handle_rect()`, `hide_rect()`). Key pan speed now follows `CameraMath.key_pan_speed` (1 at the ~3.46 km start view and farther, `(d / 24)^0.25` closer; 29 % of the old linear speed at 25 m); mouse-drag pan is unchanged on purpose (it is a "grab the ground" gesture: scaling it would make the ground slide under the cursor). `tools/screenshot.gd` got the state `minimap_out`.
- Code: `MinimapMath` (pure: letterbox fit, world ↔ minimap, click → clamped target, footprint = 4 screen corners cut with the look-at plane, capped at a reach when a ray misses the ground), `BattleMinimap` (block, layers, input, tooltips, `M` collapse), `MinimapStrip` (zoom strip: − / + caps, horizontal log tape 120 px / decade via `ZoomScale.x_of`, readout row, idle fade), shader `minimap_cover.gdshader` (land-cover R8 texture coloured by palette, 4×4 taps). `ZoomIndicator` removed. `CameraRig`: `yaw()`, `pitch()`, `fov_degrees()`, `look_height()`, `zoom_step()`, `ease_to()` (smoothstep, 0.25 s, shortest yaw turn only when a yaw is given), `is_easing()`; `set_target`, key pan and drag cancel a glide, Q/E during a glide is kept. Wiring in `BattleController._setup_minimap` / `_view_key` (`M`).
- Raster: `MapView.land_cover` uploaded as R8 and cropped to the map bounds: 3.1–5.3 ms on Szurpiły Lakes (logged as `Minimap bake`); grids without a raster sample `class_at` at ¼ resolution (~18 ms). Roads rasterised once on `WorkerThreadPool`, applied when done; the task is awaited on exit / predelete / a second `setup_map`.
- Review (reviewer agent): fixed – Q/E lost during a glide, camera glide tests (`test_camera_ease.gd`), minimap unit / pulse tests, road task cleanup, ⌂ tooltip renamed `RESET TILT` (⌂ calls `reset_tilt` = Home, tilt only; the mockup said "reset view").
- Deviations from the mockup: no rail layer (no rail geometry in `HexGrid` yet); all real roads drawn 1 px at ~0.8 alpha (mockup: two stylised roads); open ground blended 85 % (spec 70 % made it as dark as forest); hex mark sits left of the `250` label; ALT shows its unit; a footprint whose far corners miss the ground is drawn open, clipped to the map rect (a "V" at shallow views); north-arrow tick shows the true camera facing.
- Known for the playtest: water and forest are low-contrast against open ground on the minimap; the footprint is a wide "V" when the view reaches the horizon.
- HUD-only: no frame suite run. `tools/check.sh` green (4231 tests). README shot refreshed (`docs/images/gameplay.png`).
- Human 2026-12-22: ⌂ / Home / RESET restore the full start view (CameraRig.reset_view; remembered by BattleController after the initial set_view). Tooltip is RESET VIEW again.

Follow-up 2026-12-22 (human: the small ▸ at the row end was too hard to find): the whole amber `MAP · ZOOM ▸` header tab is now the hide button, with an ink triangle in the tab and a lighter tab on hover; the extent meta moved to the row end. Test `test_the_whole_amber_header_tab_hides_the_map`.

Closed as done 2026-12-23 on the human's instruction (autonomous run; the human reviews everything later – playtest steps above).
