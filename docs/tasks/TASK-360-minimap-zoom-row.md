# TASK-360: Zoom row above the battle minimap

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: TASK-346d
- **Sections**: docs/design/hud_v4/minimap_zoom.html (clickable) and the line "Zoom row" of its README
- **Model**: opus
- **Topic**: Battle HUD
- **Tags**: battle, hud, camera

## Goal

Human, 2027-01-01: the HUD v4 change (TASK-346d) took away the zoom indicator at the minimap; it comes back in the new design. Variant A of three was chosen.

## Acceptance criteria

- [x] A row above the minimap shows the camera distance and its place between 6.5 km and 25 m, as in the mock-up; also over the big map (M).
- [x] − and + zoom one wheel notch and are dimmed at the limit; the wheel works over the row.
- [x] A click or drag on the line sets the distance.
- [x] The row is drawn again only when the distance or what is pointed at changes.
- [x] HUD sizes 100, 125 and 150 %; the big map leaves room for the row under the time line.

## Playtest (for the human)

1. Start a battle and turn the wheel: the distance and the mark above the minimap follow.
2. Click − and +, then drag the mark from one end to the other: the camera follows, the button at the end is dimmed.
3. Press M: the row stands above the big map, at its right edge.

## Player manual

Minimap paragraph and the Zoom row of the controls table.

## Out of scope

- The operational map.

## Implementation notes

- `MinimapZoomRow` (child of `BattleMinimap`), `ZoomScale` (pure maths), `CameraRig.set_distance`.
- Frame suite: not run, only the HUD changed.
