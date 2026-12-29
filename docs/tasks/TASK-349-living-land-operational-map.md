# TASK-349: The operational map as a living land in 3D

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: TASK-346j
- **Sections**: ADR 0058; docs/design/hud_v4/README.md; docs/design/hud_v4/living_map.html
- **Model**: opus
- **Topic**: HUD v4

## Goal

The operational map is a landscape worth looking at for hours, and the symbols stand out on it.

## Acceptance criteria (testable)

- [x] The ground shows woods, fields, towns and waters of the real map layers in evening light; the land is not coloured by side.
- [x] Perspective camera, tilt 0 to 58 degrees, 52 at the start; the maths agrees with the engine's camera (test).
- [x] Dragging holds the ground under the cursor and the wheel zooms towards it at every tilt; all edges of the map can be reached (tests).
- [x] No developer switch: old HUD and HUD v4 both show it.
- [x] Political tint (P) is off at the start and still shows sides and closed countries.
- [x] Small places in the distance have no name; a name too near a more important one is dropped, not moved (tests).
- [x] Panning on the RX 580 at 1920x1080 takes at most 16.6 ms on average.

## Playtest (for the human)

1. Main menu, Campaign, start as NATO. Drag the map, zoom with the wheel towards a town, tilt with Ctrl + wheel, press V twice.
2. Click a brigade, point at a place, send it there, end the turn.
3. Zoom out fully and pan to all four edges.
4. Press P: the countries take the colours of their sides; press it again.
5. Expect a smooth picture, clicks that hit what is under the cursor, and rivers without zigzag.

## Player manual

Operational map: camera, what you see, political tint.

## Out of scope

- Time of day by turn and traces of war on the land (ideas; a shader study is in `docs/design/hud_v4/living_map/`).
- The moving map behind the main menu keeps its own picture (TASK-346i).

## Implementation notes

- `staff_map_terrain.gdshader` rewritten. `StaffMapTerrain.build_mask` packs woods, towns, marsh and water into one texture with mipmaps on the worker threads; `build_noise` makes the random texture that replaced most hashing (GPU 10.3 ms in the prototype, 6.0 now).
- `StaffMapProjector` holds one view of the camera for the many points placed on every move; the cursor ray takes fewer steps.
- River lines are relaxed (`StaffMapLayers.relax`): the source lines zigzag by some hundred metres.
- Symbols are spread again when the badges around them changed (they could overlap before).
- Enemy names only when pointed at or selected; the words of a chosen target stand beside it, not under it.
- **Panning and zooming**, RX 580, 1920x1080, 600 frames, HUD v4: 14.60 ms on average, GPU 6.0 ms (before the task 16.49 and 4.3 ms). Closest zoom at 58 degrees over the Masurian woods: 6.0 ms, GPU 5.4 ms.
- `tools/check.sh`: 5377 tests, 0 failed (65 slow ones, only in `--full`, were not run). Clicks, dragging and zooming are covered by tests, not yet tried by hand.
- `tools/screenshot.sh`: new staff token `tint` (key P).
- Not measured by `tools/perf.sh`: the battle scene is not touched.
- Known: streets and houses are made up; the words of a goal can lie under the buttons at the top.

**Playtest 1 (2026-12-29): symbols and place names jumped while the map was dragged.** The perspective changes the distances on the screen with every move, and the layout was worked out from them each time. Now `StaffMap._refresh_plan` works it out on plans of the whole map without perspective (`StaffMapProjector.plan`), at five scales between the distance and the near edge, so one lean fits everywhere; dragging only adds it to the projected places (test). A new plan is made when the zoom or tilt has rested for 0.12 s and passed a step, or when a formation moved; symbols and badges then glide, names fade. A plan takes about 25 ms. Panning and zooming: 16.3 and 16.7 ms on average, longest frame 22 and 23 ms (36 before).
