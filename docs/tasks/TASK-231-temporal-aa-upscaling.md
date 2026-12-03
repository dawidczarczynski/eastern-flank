# TASK-231: Temporal antialiasing / FSR2 instead of 4x MSAA, dynamic resolution as a safety net

- **Status**: done
- **Layers**: presentation (`GraphicsQuality`, project settings, foliage / vegetation shaders if motion vectors are needed)
- **Depends on**: TASK-230
- **Sections**: ADR 0036 (decision 2); ADR 0023 (MSAA cost)
- **Model**: opus (motion vectors of shader-placed vegetation, ghosting judgement)
- **Tags**: battle-look, perf-scale

## Goal

The same picture at a much lower pixel cost: on 2026-11-30 the `mid` view spent ~7 ms on resolution-bound work (half resolution saved 7.0 ms) and 1.6 ms on 4x MSAA, which does not even smooth the alpha-scissor leaf cards.

## Acceptance criteria (testable)

- [x] Candidates measured with `tools/perf.sh --suite` on the RX 580 and recorded: (a) MSAA 4x (today), (b) TAA at native resolution, (c) FSR2 quality (0.67), (d) FSR2 balanced (0.59), (e) MSAA 2x + FXAA. Table of ms per view in the notes.
- [x] Screenshots of every candidate at `overview`, `mid`, `shore`, `in_forest` and a moving pan (`SCREENSHOT_SHOTS` with camera motion) in `.screenshots/aa/`; the human picks the variant (no default chosen by the agent).
- [x] Ghosting check for anything moved in a vertex shader (wind on grass / trees / shrubs, hash placement following the camera, unit wheels / tracks): if TAA / FSR2 smears it, the shaders write the previous-frame position (or the effect is excluded) – what was done and why in the notes.
- [x] Optional dynamic resolution (HIGH only, off by default until the human decides): the 3D scale drops in steps of 0.05 (floor 0.67) only while the 1 s average frame is above 16.6 ms and climbs back with hysteresis; pure step function tested in `tests/unit/`.
- [x] HUD stays at native resolution; LOW unchanged.
- [x] The chosen variant brings `mid` at least 3 ms down, or the task records why not.

## Playtest (for the human)

1. Compare the screenshot sets in `.screenshots/aa/` and pick one.
2. In the game (HIGH): pan and zoom over a forest edge and a field with grass in wind – look for smearing, trailing leaves, flicker of thin lines (roads, power lines, unit barrels).

## Player manual

Graphics options: name of the antialiasing / upscaling setting if one is exposed; otherwise none.

## Out of scope

- A graphics options menu beyond the existing quality preset.

## Implementation notes

**Status: done – the human picked `fsr2_quality` (2026-12-03), now the HIGH default**
(`GraphicsQuality.AA_DEFAULT`). `mid` 22.92 -> 19.33 ms (-3.6 ms), which meets the 3 ms criterion.
LOW is unchanged (bilinear half resolution, no temporal AA; a test guards that LOW does not inherit
the FSR2 default). project.godot keeps 4x MSAA for the scenes without a preset (menu, staff map).
docs/perf/history.csv: the quality key stays plain `HIGH` only for 4x MSAA (`AA_HISTORY_BASE`), so
runs of the new default are recorded as `HIGH/fsr2_quality` and never compared with the old rows.
Dynamic resolution stays opt-in (`--dynres`); with the FSR2 default it is a no-op (its floor 0.67
equals FSR2 quality's own scale) and only acts with `--aa=msaa4|taa|msaa2_fxaa`. No player-facing setting, so no MANUAL change.

### What exists

- `GraphicsQuality` (src/presentation/graphics_quality.gd): `AA_MODES` = `msaa4` (the look before TASK-231),
  `taa` (native, no MSAA), `fsr2_quality` (FSR2 at 0.67, no MSAA / TAA), `fsr2_balanced` (FSR2 at
  0.59), `msaa2_fxaa`; picked by the user argument `--aa=<mode>` or `EF_AA=<mode>` (no options menu,
  per Out of scope). `aa_settings(mode)` is the pure table, `apply_viewport` sets `msaa_3d`,
  `use_taa`, `screen_space_aa`, `scaling_3d_mode` and `scaling_3d_scale` on the battle viewport only:
  the 2D canvas (HUD) stays native. LOW ignores the mode (no MSAA, bilinear half resolution, as
  before). Unit portraits (`PortraitRenderer`, one-off SubViewport renders without temporal history)
  keep 4x MSAA through `portrait_msaa`. The `Graphics quality:` line reads `HIGH/taa`,
  `HIGH/fsr2_quality+dynres`, ... so `docs/perf/history.csv` never compares a candidate with plain
  HIGH rows.
- Dynamic resolution (optional, HIGH only, off unless `--dynres` / `EF_DYNRES=1`):
  `DynamicResolution` (pure step function: 1 s average frame cost, -0.05 per window above 16.6 ms,
  floor 0.67 or the mode's own scale if lower, +0.05 back only when the frame predicted at the higher
  scale fits 90 % of the budget, capped at the mode's scale) and `DynamicResolutionDriver` (feeds it
  max(GPU, CPU) frame time – not the frame interval, which FramePacing pins at 16.7 ms). Tests:
  tests/unit/test_dynamic_resolution.gd, tests/unit/test_graphics_quality_aa.gd.
- `tools/screenshot.gd`: `SCREENSHOT_SHOTS=view:<name>` jumps to a view of tools/perf_views.json and
  settles 90 frames (chunks, LOD fades, TAA history); `pan:<name>` then pans sideways for 40 frames
  (1.2 % of the camera distance per frame) and captures mid-move. `EF_AA` / `EF_DYNRES` are passed to
  the Windows Godot by tools/screenshot.sh (and so by tools/perf.sh).

### Ghosting check (shader-moved geometry)

Checked against the engine itself: the Forward+ scene shader embedded in the Godot 4.5.1 binary
runs every vertex shader twice when motion vectors are on – once with `scene_data_block.prev_data`
(previous camera, projection, `MAIN_CAM_INV_VIEW_MATRIX`, TAA jitter and `TIME`), the instance's
`prev_transform` and the MultiMesh's previous buffer half, once with the current ones – and the
motion vector is the difference of the two clip positions. Material uniforms and global shader
uniforms are the current values in both passes. What that means for each case:

| Geometry | Driven by | Motion vectors | Action |
|---|---|---|---|
| Wind on grass, reeds, shrubs, full trees, leaf flutter (wind.gdshaderinc) | `TIME` + constant global uniforms | correct (prev pass gets the previous TIME) | none |
| GPU hash placement around the camera (grass_gpu, shrub_mesh / shrub_impostor, forest_tree, forest_impostor, `veg_instance_cell`) | ring origin `cells` / `parcel_origin_m` material uniforms | correct: both passes use the same (current) uniform, so a clump maps to the same world cell in both and only the camera moves it; a ring shift re-maps slots but every slot is world-anchored | none |
| Camera-facing impostors (tree / shrub / forest impostors, reed cards) | `MAIN_CAM_INV_VIEW_MATRIX` | correct: the prev pass turns them to the previous camera, i.e. the real on-screen rotation | none |
| Compacted full-tree lists (ForestFullTrees, compute writes the MultiMesh buffer) | compute shader, no `multimesh_set_buffer` | the buffer has no previous half, so the prev pass reads the current transforms: right for static trees even when slots are reshuffled | none |
| Distance culling / LOD bands / dithered thinning (`alive`, `grass_keep_share`, `impostor_in_band`, `lod_in/out`) | `MAIN_CAM_INV_VIEW_MATRIX` | **wrong for one frame** for an instance that crosses a band edge between two frames: in the prev pass it is collapsed to a point, so its velocity is garbage; TAA's neighbourhood clamp / FSR2's invalid-motion handling turn that into a one-frame soft pixel on something that is popping anyway | not fixed (see below) |
| Units, turrets, wheels (Locomotion.wheel_angle), wrecks | node transforms | correct (`prev_transform`) | none |
| Water / river ripples, cloud shadows (fragment `TIME` UV scrolling) | fragment shader | no geometry motion; the scrolling texture can soften slightly under TAA (slow, clamped) | none; watch in playtest |
| Smoke, fire, salvo trails / plumes (blend_mix / blend_add, depth_draw_never) | transparent pass | transparent geometry writes no motion vectors: reprojected with what is behind it, a fast puff can leave a short trail | none (standard TAA limitation); watch in playtest |

Not fixed: the band-edge case would need the culling decisions to read a CPU-set "current camera"
uniform instead of `MAIN_CAM_INV_VIEW_MATRIX` in ~6 shaders (grass, shrubs, forest, impostors), one
more per-frame uniform write per material and a camera position that lags one frame behind the
render; the artifact sits on instances that pop in/out by design, so it is not worth it before the
human has seen TAA / FSR2 in motion. If the playtest shows sparkle at the grass / shrub / tree band
edges while panning, that is the fix to make.

### Measurements (2026-12-03, RX 580, `tools/perf.sh --suite --resolution=1920x1080`)

The window came out 1920x1061 (taskbar), the same for every mode. Avg ms (GPU ms in brackets);
raw tables in `.screenshots/aa/perf_<mode>.txt`. Not recorded in docs/perf/history.csv.

| Mode | default overview | suwalki overview | mid | shore | in_forest | stress |
|---|---|---|---|---|---|---|
| msaa4 (today) | 10.84 (10.35) | 15.72 (15.21) | 22.92 (22.38) | 21.52 (20.98) | 20.37 (19.81) | 26.96 (25.77) |
| taa | 10.08 (9.65) | 14.22 (13.75) | 25.54 (25.01) | 24.01 (23.48) | 22.05 (21.49) | 28.18 (26.96) |
| fsr2_quality (0.67) | 7.49 (7.03) | 10.05 (9.59) | 19.33 (18.91) | 18.34 (17.92) | 17.45 (17.01) | 20.74 (19.65) |
| fsr2_balanced (0.59) | 7.00 (6.28) | 9.08 (8.60) | 18.61 (18.08) | 17.64 (17.13) | 16.92 (16.39) | 19.57 (18.53) |
| msaa2_fxaa | 10.27 (9.79) | 14.76 (14.33) | 22.78 (22.22) | 21.75 (21.21) | 20.58 (20.01) | 26.06 (24.88) |

Against msaa4 at `mid`: taa +2.6 ms (motion vectors re-run every vertex shader, which the
vegetation-heavy views pay for), fsr2_quality -3.6 ms, fsr2_balanced -4.3 ms, msaa2_fxaa -0.1 ms.
Only the two FSR2 modes meet the "`mid` at least 3 ms down" criterion; none of them gets `mid`,
`shore` or `in_forest` under 16.6 ms on its own – that remaining gap is geometry / vertex cost, not
pixels (FSR2 pays the motion-vector pass too, which eats part of the resolution saving).

Commands to repeat it:

```sh
for aa in msaa4 taa fsr2_quality fsr2_balanced msaa2_fxaa; do
  EF_AA=$aa tools/perf.sh --suite --resolution=1920x1080 2>&1 | tee .screenshots/aa/perf_$aa.txt
done
for aa in msaa4 taa fsr2_quality fsr2_balanced msaa2_fxaa; do
  EF_AA=$aa SCREENSHOT_SCENARIO=suwalki_battle SCREENSHOT_SCALE_PRESET=true SCREENSHOT_TIME_LIMIT=500 \
    SCREENSHOT_RESOLUTION=1600x900 \
    SCREENSHOT_SHOTS=view:overview,view:mid,view:shore,view:in_forest,pan:mid \
    tools/screenshot.sh .screenshots/aa/$aa.png
done
```

Screenshot sets (2026-12-03): `.screenshots/aa/<mode>_view_{overview,mid,shore,in_forest}.png` and
`<mode>_pan_mid.png` for all five modes (not committed). Seen by the agent: at `mid` FSR2 quality
smooths the reed and leaf-card edges and the hex lines that 4x MSAA leaves stair-stepped (MSAA
does not touch alpha-scissor cards); the TAA pan capture shows no visible trails. The pick is the
human's. Screenshots are taken at 1600x900: at 1920x1080 the Windows window is cut to 1920x1061 by the
taskbar and tools/screenshot.sh rejects the capture.

### Playtest (in addition to the steps above)

- Run the game with `tools/run_windows.sh --local --scenario=suwalki_battle --aa=taa`, then
  `--aa=fsr2_quality` / `--aa=fsr2_balanced` / `--aa=msaa2_fxaa` (and `--dynres`; both added to
  run_windows.sh as user arguments), HIGH: the log shows `Graphics quality: HIGH/taa (...)`.
- Pan slowly and fast over the forest edge and a grass field in wind: smearing of leaves / grass tips
  (should be none), sparkle or soft blips at the grass / shrub / tree distance bands (the known
  one-frame case above), thin lines (roads, power lines, barrels) flickering less than with MSAA.
- Fire a salvo / watch burning wrecks while panning: smoke and fire trails (transparent, no motion
  vectors).
- Water and river ripples, cloud shadows: should not look blurred.
- HUD text and the unit portraits must stay sharp in the FSR2 modes.
- `EF_DYNRES=1`: in a heavy view the picture gets slightly softer within a few seconds and sharpens
  again after leaving it; no visible pumping every second.
