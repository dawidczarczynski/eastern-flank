# TASK-249: Near vegetation ring edge – no blotchy cut-off, no tone step (grass and crop plants)

- **Status**: idea
- **Layers**: presentation (`crop_plants.gdshader`, `crop_plant_rules.gdshaderinc`, `grass_gpu.gdshader`, `grass_rules.gdshaderinc`, terrain shader crop / grass tone)
- **Depends on**: TASK-217d (soft: TASK-244)
- **Sections**: look targets per camera height docs/design/look_references.md (human references 2026-12-05); code (grep CODEMAP): `CropPlantField`, `CropPlantRules`, `GpuGrassField`, `GrassRules`, `GrassFar`, `TerrainGround`; ADR 0033
- **Model**: opus
- **Tags**: battle-look, playtest-fix

## Goal

Human playtest on 2026-12-05, Suwałki `true`, camera ~10 m over crop parcels:

- **Too short:** standing crops (green cereal, wheat) end ~40 m from the camera, which looks odd.
- **Blotchy edge:** the end is a ragged line of blotches. Thinning drops whole 1.5 m row segments by hash between 25 and 40 m.
- **Tone step:** the plants are clearly darker and more saturated than the terrain behind the ring, so the ring is a hard dark-to-light line.

Near grass (TASK-217b, same 40 m ring) has the same problem in a milder form.

The end of the ring must not be visible from any camera height.

## Direction (to refine)

1. **Sink, don't drop.** With distance, plants shrink in height towards the ground (and/or fade per pixel with a dithered alpha) over a wide band. Whole segments are not dropped by hash. A low-frequency world-space noise moves the band so it is not a circle.
2. **Colour hand-over.** Over the outer band a plant's albedo blends into the terrain colour under it: satellite tint, crop colour and row shading, read the same way the terrain shader reads them. At the ring edge the plant is the ground colour.
3. **Ground meets canopy.** Under crop parcels inside and just outside the ring, the terrain tone matches the average canopy tone seen at that angle, including self-shadowing between stalks. A measured target, not eyeballed: mean luminance and hue of a plant patch vs. the terrain right behind the ring.
4. Apply the same to the near grass and its hand-over to `GrassFar`.

## Acceptance criteria (draft)

- [ ] `tools/tile_compare.sh`-style check: across the ring edge (25-60 m), adjacent 64 px tiles of a crop parcel differ by < 3 % luminance in a fixed `at:` shot (crops and grass).
- [ ] Reference / shader twin updated (height factor and fade by distance), fixed-value test.
- [ ] No cost increase above 0.1 ms in the frame suite.
- [ ] **Carried over from TASK-217d** (closed 2026-12-05 without its gate): the `default_battle overview` hitch of 18.8–19.5 ms (6.8 with `gpu_crops` off) caused by the crop pipeline warm-up node compiling in a settle frame – compile the crop pipeline behind the loading screen (preferred), or drop the warm-up if the +12 compiles in `mid` are gone otherwise. Then `tools/perf.sh --suite --compare` exits 0 (the `first_fight` hitch drift 25.6 → 32 ms is older and not the crops', measure the parent commit if it still fails), `--record`, commit `docs/perf/history.csv`, rows in Implementation notes, refresh the README screenshot.

## Playtest (for the human)

1. Camera 5-15 m over a wheat / green cereal parcel and over a meadow: no visible end of the plants, no darker blotches.
2. Pan and zoom: the band does not form a circle around the camera.
