# ADR 0049: ULTRA quality level and battle moods

- **Status**: accepted (2026-12-25; the level, its frame limit and the model scene decided by the human in the interview of TASK-317b); decisions 1 and 2 (separate level, 30 FPS floor) are superseded by ADR 0056 once TASK-344 is done
- **Date**: 2026-12-25
- **Task**: TASK-317b (level, light and air); TASK-317c to 317g add ground, buildings, water, life and units. Extends ADR 0030 and ADR 0036.

## Context

The human wants one model scene (an estate and a lake shore in Suwałki town) polished as far as Godot goes. HIGH has to hold 60 FPS on the RX 580 and has less than 1 ms left in the worst suite view, so nothing heavy fits there. The shipped light also had faults that could not be fixed inside HIGH without changing its picture: the ambient occlusion radius is one world unit (144 m), the grade clips dark tones, and the far land is painted as water.

## Decision

1. **A third level, `GraphicsQuality.Level.ULTRA`**, chosen only by hand (`--quality=ultra`, the dev "Quality" switch). `detect` never returns it. Limits on the RX 580 at 1920x1080, checked by the frame suite: average 28 ms, 95th percentile 33.3 ms (at least 30 FPS), a hitch is a frame over 50 ms.
2. **ULTRA is HIGH plus `_ultra_features()`.** `features(HIGH)` is pinned by a test, key by key. A reader asks `quality.get(key, <what HIGH does>)`; no key means HIGH's behaviour, so the later parts add switches without touching HIGH. Ranges are in metres (`_m`) and go through `MapScale`.
3. **Light and air are data: `BattleMood`** (`src/core/data/battle_mood.gd`, `data/visuals/moods/*.tres`: storm, haze, clear, rain, dusk). `MoodAir.prepare(mood)` puts it over `LookPreset`'s sun, clouds, air, grade and water sky before anything reads them, so every existing consumer (far shadow, cloud shadows, caster rules, water) follows it. Default `storm`; `EF_MOOD=<name>` picks another; a mood per battle is TASK-324. HIGH has no mood.
4. **Sky: photographed cloud panoramas** (Poly Haven, CC0), recoloured by a brightness ramp in the mood's colours and drifting with the wind of the ground's cloud shadows. Ray-marched clouds were built and dropped: noisy at an affordable step count. The battle camera sees only the lowest degrees of the sky, so the panorama's lower part is stretched into them (`panorama_lift`, `panorama_base_deg`).
5. **Ambient light is not the sky's picture.** The light-map pass of `mood_sky.gdshader` draws three mood colours (above, horizon, below) and a glow from the sun's side. The clouds can be dramatic without turning the shade black, and because the drift is a global uniform the light map is rendered once, not every frame.
6. **Land to the horizon** (`FarLand`): one coarse ring outside the backdrop with the satellite colours mirrored at the edge, melting into the haze before the far plane. It covers the sea plane that lies under every map.
7. **Lit air** (`cloud_shafts.gdshader`): volumetric fog that only a world-sized fog volume fills, lit where the cloud-shadow noise leaves the sun free. The cloud globals are registered before its shader is loaded; Godot compiles it without them otherwise. It gives a warm glow towards the sun, no single shafts (tried and rejected, TASK-317b).
8. **Four near shadow cascades** in the range the far bake leaves (1.5 km), in the same 4096 atlas as HIGH: with four cascades an 8192 atlas is not visibly finer and costs 6 ms inside a forest. `ShadowCasterRules` keeps its two classes (the first cascade, all later ones); a rule for each of the four saved only 0.5 ms on ULTRA inside a forest and would have sat in the vertex code HIGH runs too, so it was dropped.
9. **Renderer-wide settings go back at the end of the battle.** Shadow filter, occlusion quality and fog volume size belong to the whole renderer, so `MoodAir.release` restores the project's own when the battle that set them is freed.

## Tried and rejected

Numbers and views are in TASK-317b. Screen-space reflections (nothing opaque reflects, water is blended), SDFGI (+2.4 ms, +410 MB, black shade, descriptor errors on D3D12), a reflection probe (+430 MB, no visible gain, the same errors), 4x MSAA, native-resolution FSR2 and TAA (3 to 16 ms; TAA erases windows). Godot 4.5 has no contact shadows for directional lights. `SHADOW_QUALITY_SOFT_ULTRA` breaks every material on D3D12 (Godot 4.5.1).

## Consequences

- The suite records ULTRA rows beside HIGH's (`ULTRA/fsr2_quality`); each level is compared only with itself. Visual tasks that touch shared code run both.
- What ULTRA shows to be cheap can move to HIGH in follow-up tasks, first the water-paint fix (free) and the land to the horizon.
- The panoramas add 91 MB of 4k HDR sources to the repository; only the chosen one is loaded.
