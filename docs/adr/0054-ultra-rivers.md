# ADR 0054: Rivers of the ULTRA level are the lakes' water

- **Status**: accepted (2026-12-27, decided during TASK-331; the human delegated the choices)
- **Date**: 2026-12-27
- **Task**: TASK-331. Extends ADR 0052.

## Context

TASK-317e gave the lakes of ULTRA dark water that mirrors the sky and the trees; rivers kept the shipped shader and looked like another liquid. The two meet at the mouths, where a river's strip runs into the lake's polygon, so "similar" is not enough: where one mesh ends and the other begins they have to come out alike.

## Decision

1. **One shader body, two thin shaders.** `scene_water.gdshaderinc` is the whole water of ULTRA. `water_lake_scene.gdshader` includes it, `water_river_scene.gdshader` includes it with `SCENE_RIVER`, which only adds what a strip needs (its own edge, a check against the ground, ripples along the reach). Colours, mirror and Fresnel come once from `SceneWater`.
2. **From the tip of a lake's bay on the river computes what the lake computes.** Both read the same two planes of the water field (distance to the lake's shore, distance to the river's edge) and take the deeper of the two. Elsewhere a river knows its edge better than the field, whose texels are 2 m wide, and uses that. Over the 30 m before the tip (`UV2.y`) its ripples, tree line and distances turn into the lake's. Measured in the same pixels of the overlap, drawn by one shader and then by the other, the two differ by at most 3 % in brightness at two of the three mouths looked at and by 7 to 12 % at the third (mirror strength: at most 3 % everywhere), probably because the strip and the lake do not lie at the same level there. They are not identical.
3. **The river gives way to the lake, not the other way round.** The strip runs on 10 m under the lake and fades out 1 to 4 m inside it: a river's level may still be some decimetres above the lake's, and with both cut at one line a low camera saw the bed between them. Lakes are drawn first (render priority), so the order does not depend on the camera.
4. **A narrow river mirrors a thinner tree line** (`river_tree_share` 0.6, whole from 25 m of width). With the lakes' full tree line, water a few metres wide between trees was simply black. The lake takes the thinner line over within 4 m of a river.
5. **The strip covers the whole river.** Every reach has a surface on ULTRA, streams of 2 m too, with a least width of 1.5 pixels (HIGH still paints those on the ground). Where the data has a river polygon wider than the reach (two places on the contact map, up to 6.5 m past the strip), the strip is widened to its bank and takes the shore from the field there; reeds and stones use the same bank. Sources and dead ends run out to a point instead of fading over 12 m, which left bare bed.
6. **Shores from the lakes' field.** `ShoreField.add_rivers` writes the signed distance to the edge and the half width into the free channels B and A (RGBA8, only on ULTRA); one texture serves plants and water. Texels near ways, bridges, fords and built-up banks hold no data (`ShoreKeepOff`), so nothing can grow there. The water itself takes its reed floor from the strip's exact edge: a texel of 2 m is as wide as a brook.

## Rejected

- **One mesh for lakes and rivers** (union of polygons): no hand-over at all, but it changes outline, level and the ground cut, which are shared with HIGH and the rules.
- **The lakes' shader as it is on the strips**: wind patches on a river of 5 m look like a pond, and nothing shows the direction of the flow.

- **Painting the river areas beside the strip on the ground**, as HIGH does: the paint has no clouds and no tree line, so it would show as a patch beside the mirror.

## Consequences

- The current in the data is 0.05 m/s nearly everywhere, drawn as 0.12 m/s (`WaterLookSettings.flow_min`, as on HIGH). The ripples run downstream slowly.
- A change to the lakes' look changes the rivers with it. Frame cost and measurements: TASK-331, Implementation notes.
