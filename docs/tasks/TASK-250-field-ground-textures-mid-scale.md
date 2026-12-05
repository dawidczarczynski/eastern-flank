# TASK-250: Field and ground textures at the 5–50 m scale – parcels look like real fields from afar

- **Status**: idea
- **Layers**: presentation (terrain shader / `terrain_material.gdshaderinc`, `TerrainTextures`, crop row shading from TASK-217c, `TerrainMacro` bake), data (`CropCatalog` / `CropLook` colours and texture parameters), maybe new CC0 ground textures in `assets/third_party/textures/ground/`
- **Depends on**: TASK-200, TASK-217c (soft: TASK-249, TASK-235)
- **Sections**: ADR 0031 (satellite layer), TASK-200 / TASK-217c / TASK-235 notes; code (grep CODEMAP): `TerrainTextures`, `TerrainGround`, `SatelliteColour`, `ParcelMap`, `CropKind`, `CropLook`, `TerrainMacro`
- **Model**: opus
- **Tags**: battle-look

## Goal

The human compared the game with a reference shot of a modern RTS (2026-12-05): oblique camera a few hundred metres up over farmland.

- **Our textures look poor and repetitive.** From afar it is mostly texturing, not 3D vegetation, that makes fields look real.

Gap analysis from our renders (`SCREENSHOT_SCENARIO=suwalki_battle SCREENSHOT_SCALE_PRESET=true`, `SCREENSHOT_SHOTS=at:20;22;30;4,at:20;22;30;1,at:20;22;30;0.3,at:20;22;30;0.1`):

1. **Each parcel is one flat colour.** There is chocolate brown plough, lime green, flat yellow and pale beige, with almost no variation inside a parcel.
   - The reference fields vary inside: moisture / soil patches, wheel tracks, lodged crop, a lighter or darker headland strip, row texture catching the sun.
2. **Missing scale.** The ground layers repeat every 1.3–3 m (7 CC0 textures, one rotated anti-tiling sample) and the satellite layer has 10 m pixels.
   - Nothing carries structure at 5–50 m, the scale the game camera shows most.
   - At 300 m the near textures average out to a flat tone.
3. **Palette too saturated and too uniform.**
   - The plough is red-brown; real ploughed soil in NE Poland is grey-brown with light dry clods.
   - The green cereal is a lime green.
   - The reference has muted, natural tones with many shades of green, ochre and brown.
4. **Rows up close.** At 15–40 m a ploughed parcel is regular blurred stripes ("corduroy"). It has no furrow relief, clods, light / shade side or irregularity.
5. **Parcel edges.**
   - Edges are crisp but bare: no grass margin, no headland where the rows turn, no tractor entrance.
   - The colour is mostly crop palette plus 10 m satellite.

## Direction (to refine)

- **Per-crop field material** instead of a ground layer plus tint:
  - plough: furrows with clods and a light / shade side;
  - harrowed soil;
  - stubble with straw lines;
  - green cereal / ripe cereal: rows and sheen;
  - rapeseed;
  - maize: wide rows with soil between;
  - meadow / pasture: mown stripes, tussocks.
  - Normal map and roughness too, so the sun shapes the rows.
- **Per-parcel variation from the parcel id:** tone and saturation shift, growth stage, and 5–50 m noise patches (moisture, thinner crop, soil showing). Also wheel tracks / tramlines visible from afar, and a headland strip with turned rows.
- **Colour per parcel** from crop kind + the satellite *average over the parcel* (not the raw 10 m pixel), so edges stay sharp and neighbours differ.
- **Better and more source textures:** 2–3 variants per ground layer (CC0 photoscans), mixed by a large-scale noise.
- **Palette pass** of `CropCatalog` colours against real photos of the region (muted, measured).
- **Cost:** texture fetches only, no geometry. Budget ≤ 0.3 ms in the frame suite. The far `TerrainMacro` bake must carry the new detail so near and far agree.
- **Design:** a short look study first (`/design-ui` is for HUD; here a mockup sheet of 4–6 field materials rendered from the game camera heights, for the human to pick).

## Acceptance criteria (draft)

- [ ] Every crop kind has its own material parameters in data (`CropCatalog`), tested.
- [ ] Per-parcel variation is deterministic (hash of parcel id), GDScript reference + test.
- [ ] Inside-parcel luminance variance at the 5–50 m scale in a fixed `at:20;22;30;4` shot is above a measured threshold (now ~0).
- [ ] Frame suite: ≤ 0.3 ms, no new compiles in play.

## Playtest (for the human)

1. Camera 300–600 m over farmland: fields read as different fields, with patches and tracks, not flat colour plates. Compare with the reference shot.
2. Camera 15–50 m: plough has furrows and clods, stubble has straw lines, nothing looks like corduroy.
3. Pan: no visible repetition of the ground texture.
