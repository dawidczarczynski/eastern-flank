# TASK-223i: Water look: reflections of the banks, colour per water type, flow speed from the current

- **Status**: to playtest
- **Layers**: presentation (`water_surface.gdshader`, `WaterSurfaces`, environment)
- **Depends on**: TASK-223e
- **Sections**: ADR 0034 decision 4; CLAUDE.md performance budget
- **Model**: sonnet
- **Tags**: battle-look

## Goal

Lakes and rivers look like water in a Masurian-Suwałki landscape, not a pale sheet: dark reflections of the forest along the shores, believable colour, water that visibly flows.

## Acceptance criteria (testable)

- [x] Bank reflections: near a shore the sky reflection is replaced by the dark reflected tree line – SSR on HIGH if it holds 60 FPS, else a cheap fake (reflection darkened by canopy height / forest + belt mask within ~1.5x the tree height of the shore); LOW keeps the sky-only look.
- [x] Colour per water type from data (`WaterBankSettings` or a new water look `.tres`): lowland rivers olive / tea-brown, lakes dark blue-green, ponds green; rivers also use the scene depth for shallow vs deep where the bed is resolved.
- [x] Flow: ripple speed and direction per vertex from `Reach.current` (already solved, Manning) and the reach tangent – faster in narrows, calm in wide / flat reaches; lakes drift with the wind only.
- [x] Ripple detail fades with distance (no shimmer / banding at the default camera).
- [x] 60 FPS on HIGH kept (`SCREENSHOT_MEASURE_FRAMES`, numbers in the notes); screenshots `lake_shore_close` and `lake31_inlet` (focus in TASK-223e findings) Read and compared before / after.

## Playtest (for the human)

1. Battle on Suwałki, zoom to a forest lake shore: the trees show as a dark band in the water at the shore.
2. Zoom to a stream: it is darker / browner than the lakes and its surface moves downstream.

## Player manual

None.

## Out of scope

- Shape of the water (223j), shore vegetation (223k).

## Implementation notes

### Implemented (TASK-223i)

- **Look data**: new `WaterLookSettings` (`src/core/data/water_look_settings.gd`, `data/map/water_look.tres`): colours per type (river dark olive-teal, lake dark blue-green, pond green; pond = still body of at most 15000 m2), `river_deep_m` / `lake_deep_m`, bank reflection numbers (`tree_height_m` 20, `reflect_reach` 2.5, `reflect_strength` 0.85, `tree_color`), flow numbers (`flow_gain`, `flow_min`, `flow_max`). The ground shader's far-view river paint (`TerrainGround.set_water`) reads the same river colours (the old `WaterSurfaces.SHALLOW_COLOR` / `DEEP_COLOR` constants are gone). The river colours are deliberately darker than "tea brown": a lighter olive vanished against the green riparian belts in the far view (stream_bend).
- **Bank reflection (cheap fake, not SSR)**: Godot's SSR only reflects onto opaque surfaces, not onto a blend_mix water mesh, so it is not an option here. The water shader samples the forest stand mask of `ForestFill` (the one the GPU trees use; L8, bilinear) at 4 taps along the view ray mirrored on the water (away from the camera), up to `min(tree_height / tan(view elevation), tree_height * reflect_reach)` metres away, ripple-jittered; the share of trees replaces the sky emission by `tree_color`, kills 85 % of the environment specular and darkens the albedo. `WaterSurfaces.bind_forest_of` (called by `MapView` after `build_forest`) hands the mask to the reach and lake materials. GraphicsQuality `water_reflections` (HIGH on, LOW off = the old sky-only look). Deviation: reach 2.5 tree heights instead of ~1.5 (at 1.5 the band was a few pixels at grazing angles); the belt mask is not used (the stand mask is enough and `vegetation_masks.gd` belongs to the vegetation work).
- **Colour per type**: lakes / ponds per vertex (`CUSTOM0.x` = pond share of the lake mesh), rivers from the look; rivers use the scene depth where the bed is resolved (`river_deep_m`), the across-the-channel gradient elsewhere. Lake colour needs the deep colour within 1 m (`lake_deep_m`), lake alpha is 1.0 from there down.
- **Flow**: `WaterSurfaces.reach_plan` carries `Reach.current` (interpolated), `reach_arrays` writes the ripple speed `WaterLookSettings.ripple_speed(current)` per vertex into UV2.x; the shader scrolls both ripple layers along the reach with a two-phase (6 s sawtooth, triangle cross-fade) flow map, so reaches of different speeds never shear. Lakes drift with the wind only (same two-phase scroll). `river_flow` quality off = still (`flow_scale` 0).
- **Tests**: `tests/unit/test_water_look.gd` (7: shipped data valid, colour families, ripple speed from current, pond rule, current per plan vertex, quality switch, `bind_forest` gating).

### Numbers (Windows GPU, RX 580, HIGH, 300 frames)

| view | before | after |
|---|---|---|
| default (no focus) | 9.20 ms avg | 9.12 ms avg (GPU 8.75 ms) |
| stream_bend (13.6, 6.45, 0, 1.2) | 13.10 ms avg | 13.29 ms avg |

The fake costs 4 texture taps (+ 4 for the two-phase flow) per water pixel: not measurable.

### Screenshots (`.screenshots/pt4/`)

- `lake31.png` (vs pt2 `lake31_after`): the lake is a deep blue-green slate instead of a pale sheet, the far shore and the right inlet carry a dark reflected tree line that fades into the lake within ~50 m of the shore. Open grass shores stay plain.
- `lake_shore_close.png` (vs pt2 `lake_shore_close3`): darker slate lake. No visible tree band: from this camera the forest stands at the side of the view ray, and the mirror image of a side shore is not on the view ray (physically right); the far shore here is meadow.
- `stream_bend.png` (vs pt2): the river is dark olive-teal and still reads against the green belts and the fields.
- **The faint horizontal lines on the lakes are not water**: they are the HUD scanline overlay (`ScreenDecor`, `scanline_alpha`) – they stay with the water forced to a constant colour and opaque. Nothing to fix in the water shader; the overlay is a design item. (A lake bed showing through the 4 % transparency was ruled out by making deep lake water opaque.)

### Seam fix (coordinator review)

- The reach mesh was light blue near the camera and the ground paint dark olive: the mesh added sky emission and specular on a dark albedo. Reaches now scale both down (`reach_sky_share` 0.2, `reach_specular` 0.1, both in `WaterLookSettings` / `water_look.tres` and set as uniforms), so the mesh and the paint show the same colour; lakes keep the full sky look. Re-shot `stream_bend.png` (no seam, one dark olive-teal stream from the camera to the horizon) and `confl_pond.png` (continuous dark stream through the confluence). `tools/test.sh test_water`: 125 tests, 0 failed.
- The straight reach at the left and the dark strip ending in the field at ~(600,500) in stream_bend are data: unnamed 2 m reaches (ids 4, 9, 15, 16 near world 13.6, 6.45) with source ends and no junction. They are drainage ditches of the import, not a rendering fault; closing or shortening them is a 223h / 223j data question.

### Sun glare fix

The far (ripple-faded) roughness was 0.2, which widened the sun lobe into a white sheet looking towards the sun (`pt5/lake_mouth_high.png`). It is now `roughness_far` 0.07 (shader uniform, near roughness 0.04): `pt5/lake_mouth_fix.png` shows a tight glint patch on a blue-grey lake, `pt5/lake31_fix.png` is unchanged otherwise. Stripe / shimmer fix kept (ripples still fade by footprint).

### Open

- A shore mirror needs the camera to look across the lake onto a forest edge; a side shore is not mirrored (correct).
- The movement of the ripples (speed per reach, calm lakes) and the tree-line look are for the playtest; a still image cannot show the flow.
- The forest mask ignores parcels that block standing; the dark band can appear in front of a shore field behind which the stand mask says forest.

