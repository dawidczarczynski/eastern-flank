# TASK-234: Baked far sun shadow – cascades only near the camera, relief, forest and towns shadowed from a baked sun-visibility map beyond

- **Status**: to playtest
- **Layers**: presentation (`GraphicsQuality` shadow settings, a new sun-visibility baker on the GPU, terrain / canopy / impostor / building shaders)
- **Depends on**: TASK-230
- **Sections**: ADR 0036 (decision 4); ADR 0030 (real-scale shadows, option B measured); docs/GPU_SCATTER_PATTERNS.md
- **Model**: opus (GPU bake, hand-over band between real and baked shadow, ADR amendment)
- **Tags**: battle-look, perf-scale

## Goal

Shadows as rich as today at every zoom for far less: on 2026-11-30 the `mid` view spent 4.2 ms on sun shadows, drawing 3 M triangles into four cascades that reach 14 km. Every future town, railway and roadside object would add to that.

## Acceptance criteria (testable)

- [ ] The sun is fixed for a battle (ADR 0030 §5), so a sun-visibility map (R8, ~4 m real per texel near the map, coarser in the ring) is baked once per battle on the GPU (compute, no CPU per-texel loop) from the drawn heights, the forest stand mask with canopy height and, when TASK-195 exists, building heights; ray-march along the sun direction; bake time recorded (budget ≤ 1 s for Suwałki behind the loading screen).
- [ ] Terrain, canopy shell, impostors (and later buildings) sample it beyond a hand-over band; the real cascades cover only the near range (`shadow_max_distance_true_m` data, start value 1500 m, 3 splits). In the band the two blend by distance (per-pixel, no visible line); a test checks both shaders use the same band expression.
- [ ] GDScript reference of the bake for one small fixture (a ridge and a forest edge) matches the shader result within 1 texel (tested via the reference; the compute itself checked on the GPU).
- [ ] No GPU (headless / Compatibility): the real cascades keep today's range, nothing else changes.
- [ ] `tools/perf.sh --suite`: shadow cost at `mid` and `overview` before / after; target ≥ 1.5 ms saved at `mid`. **Not met – accepted by the human 2026-12-03, rest in TASK-241** (0.78 ms saved at `mid`; the remaining cost is near casters).
- [ ] Screenshots `overview`, `mid`, a hill with lee slope, a forest edge at 1 / 3 km: shadows read the same (before / after pairs in the notes).
- [ ] ADR 0030 gets an amendment (option B became the far shadow).

## Playtest (for the human)

1. Suwałki, `true`: zoom from the closest level to the widest over a forest edge and a hill – shadows never jump, no line where they change from real to baked.
2. Rotate the camera: far shadows stay put (they belong to the sun, not the camera).

## Player manual

none

## Out of scope

- A moving sun / time of day (would need a rebake; record the cost only).

## Implementation notes

**What exists** (ADR 0030 amendment has the design):

- `FarSunShadow` (`src/presentation/far_sun_shadow.gd`) + `assets/shaders/far_shadow_bake.glsl`: once per battle, after `MapView.build` behind the loading screen (`BattleController`: `start_for`, then `bind` once the render thread reports it done – at most `FAR_SHADOW_FRAMES` = 30 drawn frames, else a warning and the far cascades stay), a compute pass marches every texel towards the sun over the drawn casters (lattice ground as drawn, no lower than the water; forest stand mask lifted by `far_shadow_canopy_share` = 1.3 x the mean tree height) and stores the **light height** (R32F) in two levels: the playable mesh at 4 m (`far_shadow_texel_m`), the forest ground incl. the ring's tree band at 16 m (`far_shadow_ring_texel_m`). No CPU per-texel loop. Bake time on Suwałki: **54–85 ms** (2346 x 1769 + 670 x 524 texels), default battle 34 ms (1227 x 1011 + 391 x 334); budget 1 s. The time is measured on the render thread from loading the shader to the GPU having finished: a one-texel copy of the near level is read back (the main RenderingDevice has no `sync()`), so it covers recording, upload and GPU work; the whole 16 MB level is read back only under `FAR_SHADOW_VERIFY`. `_done` is set last, after `_ok`. Resource failures (spirv, shader, pipeline, level texture) `push_error` and leave the cascades as they were. Teardown: globals off first, the levels (and their `Texture2DRD` wrappers) freed after the next drawn frame.
- `FarShadowMap` (`src/presentation/far_shadow_map.gd`): the GDScript reference (same casters, march, bias, level layout); `tests/unit/test_far_shadow_map.gd` (ridge + forest edge fixture, band expression shared by the four receiver shaders, bake shader expressions, cascades with / without bake, a never-baked sun keeps its own mode / fade, the hand-over band starting before the shell fades in (0.65 x 1500 <= 0.72 x 1400 <= 1500), headless = no bake). `test_gpu_bake_matches_the_reference` (skipped without a RenderingDevice, i.e. in `tools/test.sh`) bakes the fixture on the GPU and compares every texel; run with the Windows Godot it passed: 8000 texels, 0 beyond one texel. GPU check: `FAR_SHADOW_VERIFY=1` (passed through `tools/screenshot.sh`) compares 600 GPU texels with the reference: **0 beyond one texel, max difference 0.00000** on Suwałki.
- `assets/shaders/far_shadow.gdshaderinc`, included by `terrain`, `canopy`, `forest_impostor`, `tree_impostor`: hand-over weight = Godot's own directional shadow fade (`smoothstep(fade_start x max, max, view depth)`), so the faded real shadow (in Godot's light) and the baked one add up per pixel; the baked part removes the sun's direct diffuse (Godot's Burley term, energy x π, plus impostor backlight) as negative emission – no custom `light()`, nothing changes in front of the band. Canopy shell and forest impostors read the map `far_shadow_canopy_rise` higher (caster above shell + soft ramp) so a forest's own crowns are not self-shaded.
- `GraphicsQuality`: `far_shadow` (HIGH), `shadow_near_distance_true_m` = 1500, `shadow_near_split_true` = 0.25, `shadow_near_fade_start_true` = 0.65 (band 975–1500 m), texel sizes; `apply_sun(sun, quality, far_baked)`. With a bake: 2 splits to 1.5 km, the playable canopy shell stops casting. Without (headless, Compatibility, LOW, other presets): untouched – 4 splits to 14 km (`shadow_max_distance_true_m`), fade 0.8.
- `LookPreset.sun_toward()` (shared toward-sun vector), `far_shadow_canopy_share` look value.
- Tools: `SCREENSHOT_SHOTS=at:<x>;<z>;<yaw>;<distance>` (any camera in a gallery run), `FAR_SHADOW_VERIFY`, `FAR_SHADOW_NEAR_M=<m>` (cuts the cascades to compare the baked darkness with the real one close up – used once: forest-edge darkness matched); new `tools/perf.sh` breakdown rows: forest impostor / canopy shell / shrub (near, impostor) / grass shadows. docs: ADR 0030 amendment, ARCHITECTURE (Graphics quality), TOOLS.

**Deviations** (with reasons):

- New quality key `shadow_near_distance_true_m` (1500) for the baked case; the old `shadow_max_distance_true_m` stays 14000 as the no-bake fallback (the criterion named the old key).
- Tuning constants of the bake (`FarShadowMap.BIAS_M` / `SOFT_M` / `FLOOR_M`, texel sizes in `GraphicsQuality`, `far_shadow_canopy_share` in `LookPreset`) live in code, as `decals_max` and the other LookPreset / GraphicsQuality look values do – they are look tuning, not balance data.
- A texel with no caster up-sun stores a floor 10 m under the lowest caster, not a sentinel, so the linear filter never blends a lit fringe beside a shading texel.

- Light height (R32F) instead of an R8 visibility: one map serves the ground, the canopy top and every height of an impostor card (and later buildings).
- 2 cascade splits, not 3: Godot's DirectionalLight3D has 1, 2 or 4 (no 3-split mode).
- Fade start 0.65 instead of Godot's 0.8: the baked forest shadow is in from ~1 km, where the canopy shell takes over from the impostors, so the shell (0.9 ms of shadow pass) need not cast; single trees keep a fading real shadow to 1.5 km. 1000 m / 0.8 cost the same at `mid` but dropped single-tree shadows from 1 km.
- Not baked: single trees off the stand mask, scrub, units, wrecks (beyond ~1.5 km they cast nothing now); no towns yet (TASK-195 can add building heights to the casters).

**Frame suite** (RX 580, 1920 x 1061, HIGH/fsr2_quality; avg ms, before -> after):

| view | before | after | draws | k tris |
| --- | --- | --- | --- | --- |
| default_battle overview | 7.39 | 7.28 | 369 -> 299 | 351 -> 129 |
| suwalki overview | 9.84 | 9.50 | 569 -> 368 | 1268 -> 377 |
| suwalki mid | 19.59 | 18.68 | 1008 -> 749 | 7655 -> 6583 |
| suwalki shore | 18.42 | 17.40 | 977 -> 732 | 7234 -> 5975 |
| suwalki in_forest | 17.84 | 18.13 | 928 -> 698 | 7421 -> 5927 |
| suwalki stress | 19.69 | 18.41 | 913 -> 805 | 5606 -> 4542 |

default_battle runs at `true` scale too (its log prints `Far sun shadow: ok=true, 34 ms`), so its lower draw / triangle count is the bake itself: two cascades to 1.5 km instead of four to 14 km and no canopy-shell shadow pass – not an unrelated change (an earlier version of these notes wrongly called it the balanced preset). `apply_sun` now touches the shadow mode / fade only on a sun it baked (meta `far_shadow_baked`), so scenes without a bake are exactly as before.

After the review fixes, three suite runs (avg ms): default 7.14 / 7.15 / 7.13; overview 9.32 / 9.35 / 9.28; mid 18.49 / 18.46 / 18.40; shore 17.32 / 17.19 / 17.22; **in_forest 17.66 / 17.68 / 17.90** (before 17.84: the earlier +0.3 ms was noise); stress 18.18 / 18.05 / 18.19. Draws / triangles as in the table.

`tools/check.sh` after the review fixes: 3645 tests, 2 failures – the known load-sensitive `test_chunk_manager` (threaded instant layer) and `test_operational_map_layers` (load speed); both pass alone (18 / 18, 6 / 6). The review fixes also moved MapView's bush helpers (`_tree_transforms`, `_tree_colors`, `_scatter_material`, used only by FoliageChunks) into `FoliageChunks`, which gives map_view.gd headroom (970 lines) without reflowing the TASK-204 comment. `tools/check.sh` (first version): 3643 tests, 1 failure – the known load-sensitive `test_real_scale_suwalki` shrub-mask timing (3.9 s under load), which passes alone (11 / 11). README shot refreshed (`tools/readme_screenshot.sh`; the default battle is `true`, the bake is on in it; no visible change beyond the far trees' shadows).

Shadow breakdown (`tools/perf.sh --only=shadow`, "without all shadows (sun)"): `mid` **3.85 -> 3.07 ms** (−0.78 ms; frame −0.91 ms), `overview` **1.09 -> 0.56 ms**. **Target ≥ 1.5 ms at `mid` not reached**: the far cascades were not where `mid`'s shadow cost was. What remains at `mid` is near casters: near GPU shrubs 1.23 ms (1.9 M triangles), map trees 0.75, forest impostors 0.60, terrain 0.38, full trees 0.16. The human accepted the missed target on 2026-12-03; the near-caster shadow cost moves to TASK-241.

**Screenshot pairs** (Suwałki `true`, 1280 x 720; `.screenshots/t234_before/s_*.png` vs `.screenshots/t234_after/s_*.png`, luminance diffs `t234_after/diff_*.png`): `view_overview`, `view_mid`, `at_3.4_10_180_5` (hill with lee slope, ~700 m), `at_3.4_10_90_12` (hill area, ~1.7 km), `at_28_1.72_180_7` (forest edges, ~1 km), `at_28_1.72_180_21` (~3 km). Mean |Δ| per pixel 1.9–3.6 of 255 (clouds drift between runs), no line at the band; forest shadows have the same length and darkness. Visible difference: small field-tree shadows beyond ~1.5 km are gone (bright dots in `diff_at_3.4_10_90_12.png`).

**For the human to playtest** (Suwałki, `true`, `tools/run_windows.sh`): zoom from the closest level to the widest over a forest edge and a hill – far shadows should not jump and there should be no line at ~1–1.5 km where they change from real to baked; rotate the camera – far shadows stay put; check the canopy far away still shows its lit crown pattern (not flat dark); load time should not change noticeably (bake ~0.1 s). Not seen by the agent: motion (TAA/FSR2 history at the band while panning), 1080p native window.
