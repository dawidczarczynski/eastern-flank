# ADR 0055: Weather on the ground and the last tonal fixes of the ULTRA level

- **Status**: accepted (2026-12-27, decided during TASK-317g; the human delegated the choices)
- **Date**: 2026-12-27
- **Task**: TASK-317g. Extends ADR 0049, 0050, 0052 and 0054.

## Context

TASK-317b to 317f and 331 built the parts of the model scene one by one, all judged in the storm mood. Seen together and in the other four moods, single parts stood out: black shade, a far forest of scales, near-white rivers, dashes and barriers of far roads brighter than sunlit walls, lit windows at noon, and a "morning after rain" with nothing wet.

## Decision

1. **A mood is tuned as data.** Ambient light, exposure, haze, the band at the horizon (`horizon_deg`, `horizon_light`) and the share of lit windows (`window_light`) are fields of `BattleMood`. The order to keep in every view: open ground darker than roads, roads darker than sunlit walls. Storm keeps the light the human approved (pinned by a test).
2. **Wet surfaces are compiled in only when a mood is wet.** `BattleMood` group "Wet" (`wet_ground`, `wet_roads`, `wet_roofs`, `puddles`) goes into the global `scene_wet`; `SceneGround.weather` turns on the wet variants before anything is built. Only the shaders of `SceneGround.WET_SHADERS` (terrain, road, three building levels) are compiled with `SCENE_LOOK` + `SCENE_WET`; all others keep their `SCENE_LOOK` variant, and dry moods pay nothing. The far land (ULTRA only) reads `scene_wet` directly, so the tonal step at the edge of the drawn world stays small. No texture and no sampler: film and puddles come from the noise the shaders have already.
3. **The road computes its reflection by hand.** With Godot's specular light switched on, the road shader took 50 to 70 s to compile on D3D12 on the first start (dry: 9 s). It keeps `specular_disabled` and adds the mood's sky by Fresnel as emission: 10 s, and the picture is the same in kind. The sun has no glint on wet roads.
4. **The far forest is standing crowns, not a flat pattern.** The canopy shell's fragment shader meets the view ray with egg-shaped crowns in two 3 x 3 cell blocks. On the side of a stand it first goes back along the ray to the height of the tops, so the pattern neither stretches nor slants there. From 2.5 to 10 m per pixel shape, colour, shade and gaps of the crowns melt into their mean, so they do not shimmer.
5. **A narrow river mirrors its bank.** Reeds and bushes on the bank (`river_bank_m`, `river_bank_share`) hide the pale low sky from the water; without that a river from above was a white ribbon.
6. **Road furniture is as light as real material on ULTRA.** Its colours were linear 0.6 to 0.7, brighter than plaster in the sun: the barriers of the expressway drew a white band across the picture. `road_furniture.gdshader` holds back only the part of the luminance above 0.15 (to 30 %, on sign plates to 60 %), so dark posts keep their tone and signs stay readable.

## Rejected

- **One shader with a branch on `scene_wet` for all moods**: no second compile, but every dry mood would carry the code in the two heaviest shaders.
- **Puddles as decals or meshes**: more materials, and the D3D12 sampler heap has little reserve (ADR 0052, 0053).
- **Real reflections (SSR, planar)**: rejected in TASK-317b and 317e; nothing changed.

## Consequences

- The first battle in the wet mood compiles the ground, building and road shaders once more (64 s, once per version of these shaders; the same five in a dry mood take 61 s at the very first ULTRA battle).
- HIGH and LOW: `scene_wet` is zero and unused. The ULTRA code of the far forest and the road is compiled out there (`SCENE_LOOK`): as a branch it cost HIGH 0.4 to 0.5 ms in `start` and `overview` without ever running. Frame cost and measurements: TASK-317g, Implementation notes.
