# Battle look targets per camera height (human references, 2026-12-05)

The human gave screenshots of modern military RTS games as the **target look** of the `true`-scale battle at every zoom. The screenshots themselves are not committed (third-party game images, not open-licence). This file describes what each one shows, as measurable targets. Tasks: TASK-249, TASK-250a / b / c, TASK-251, TASK-252, TASK-253. Assets: ADR 0039 (open assets first).

Common to every height:
- **Strong directional sun.** Warm light, crisp and long shadows of tanks, shrubs and trees, clear lit and shade sides, deep blue sky with soft clouds.
- **Ground is never a flat colour plate.**
  - At every distance it carries structure one scale finer than the camera can resolve: blades → tufts → patches → fields.
  - The grass texture continues smoothly beyond where 3D blades end; there is no visible ring.
- **Muted, natural palette.**
  - Meadows: olive and ochre with dry straw patches.
  - Green crops: grey-green, not lime.
  - Plough: grey- to red-brown with visible clods.
  - Stubble: pale straw.
- **Shrubs and trees are 3D volumes.** They have a sunlit top and a shadowed underside, cast ground shadows and have irregular outlines. No flat dark dots.

## 1. Ground level (camera 2–5 m): tank at a forest edge in a meadow

- Knee- to hip-high grass, mostly dry ochre with green underneath and the occasional bright green clump. It hides the tank's tracks.
- Backlit blades glow; the base is dark.
- Young shrubs and saplings stand in the meadow.
- Deciduous trees have individually readable leaf clusters with light passing through, mixed species and tones.
- → TASK-252 (meadow), tree / shrub look (TASK-253).

## 2. Close tactical (camera ~20–40 m, steep): tank in an unmown meadow

- **The meadow fills the whole frame with no visible end.** It is a fine texture of olive / ochre tufts with darker hollows. Small white and pink flower specks are visible from this height.
- Round shrub clumps, 1–3 m, dark green, each with a sharp ground shadow.
- The tank's long shadow falls on the grass.
- In the background a ploughed field shows red-brown soil with clod texture, and a village has red roofs.
- → TASK-249 (no ring edge), TASK-250c (meadow / plough material), TASK-252.

## 3. Low oblique (camera ~40–80 m): convoy on a country road

- Meadows on both sides: fine grass texture, slightly darker in stripes, with lighter dry patches along the verge.
- The verge is a strip of bare / dry ground between the asphalt and the grass.
- A shrub row follows the road and casts shadows onto the asphalt.
- The road has white edge and centre markings and a soft dirty edge (TASK-202).
- The forest behind is a wall of varied crowns, not a uniform dark mass. A rocky hill shows behind it.
- → TASK-250b / c, TASK-253, TASK-202.

## 4. Mid oblique (camera ~300–600 m): farmland with tree lines (also the first shot of 2026-12-05)

- Fields in many tones: greens, ochre, pale stubble, brown plough. Each has a mottled interior.
- Sharp parcel edges.
- Continuous tree lines and hedgerows along balks and roads frame the fields.
- Single trees cast shadows.
- Haze desaturates the distance smoothly into blue; hills sit on the horizon.
- → TASK-250a / b / c, TASK-253.

## 5. High oblique (camera ~800–1500 m): wide landscape

- Small fields form a fine patchwork.
- Tree lines read as dark lines with a lit side.
- Forest patches show individual crown texture, not a flat dark fill.
- Clearings and brush have scattered shrubs on light grass.
- Villages and industrial areas are readable blocks with roofs and parking lots.
- Aerial perspective: from ~1 km, contrast drops and the hue shifts to teal-blue; distant ridges are lighter.
- → TASK-253 (light, haze, tree lines, forest canopy texture).

## Cinematic references (human, 2026-12-25)

Four stills from military RTS games for a **cinematic** look (warm lights, cool shadows, mood per scenario). They revise the targets above where the two differ; until a variant is picked the game keeps the present look. They are third-party game images and are **not committed**; local copies are in `/home/dawid/eastern-flank-grafika/wzorce/`. Tasks: TASK-317a (light, colour, ground), TASK-317b (buildings, forest).

Common to the stills:
- **Ground is darker and less saturated than ours**; fields have no pure greens, yellows or oranges.
- **Buildings carry the light and the variety**: the brightest and most detailed things in the picture.
- **Vegetation is very dark in shade**, water is dark.
- **Strong tinted aerial perspective.**
- Fires, smoke columns and destroyed buildings are not targets.

### a. Clear day, high oblique, ~1–2 km (`a_miasto_z_gory.png`)

- Clear pale-blue sky; a large river, almost black; distance fades to blue-grey.
- Pale grey-beige slab blocks with a few brown ones, each with a readable window grid and a crisp shadow.
- Dark olive-brown forest whose single crowns read as fine texture.
- Fields muted olive, brown and dull orange-brown, soft uneven tone inside each parcel, no visible repeat.
- Roads and yards in grey asphalt. It is an editor view: ignore the coloured overlays.
- → TASK-317a (variant, ground), TASK-317b (buildings, forest).

### b. Storm sunset, low oblique, ~150 m (`b_burza_zachod.png`)

- Low warm sun under a heavy teal-grey storm sky with a bright gap at the horizon.
- Sunlit walls cream-orange, shaded walls steel blue; the strongest match to "warm lights, cool shadows".
- Ground and trees very dark; orange roofs.
- Wall panels, joints, balconies, windows and roof boxes are readable.
- → TASK-317a (variant), TASK-317b (buildings).

### c. Brown dusk, ~700 m (`c_brazowy_zmierzch.png`)

- Dusk under overcast, nearly monochrome brown-sepia, low saturation, distance in brown haze.
- Blocks catch the only light; bright HUD markers stay readable on the dark ground.
- → TASK-317a (scenario mood option).

### d. Soft hazy late day, ~150 m (`d_osiedle_lagodne.png`)

- Lilac-grey sky, muted greens, long soft shadows across roads.
- Orange-red brick and grey concrete blocks, worn sheet-metal roofs with vents and dishes.
- Mixed conifers and round broadleaf trees of different heights and tones.
- → TASK-317a (variant), TASK-317b (buildings, forest).
