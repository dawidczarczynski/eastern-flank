# ADR 0052: Lakes of the ULTRA level

- **Status**: accepted (2026-12-26, decided during TASK-317e; the human delegated the choices)
- **Date**: 2026-12-26
- **Task**: TASK-317e. Extends ADR 0049, 0050 and 0051.

## Context

On ULTRA the lakes were one flat pale sheet under a dark storm sky, with a hard shore and tufts for reeds. The lake is the largest smooth thing in the picture, so it has to mirror what is around it, and it must stay stable while the camera moves: whatever is mirrored may not swim or vanish at the edge of the screen.

## Options for the mirror

Measured on the RX 580, 1920x1061, near layers on, three lake views of the model scene:

| Candidate | Cost over no mirror of the banks | Video memory | Picture |
|---|---|---|---|
| Sky from the mood's own sky function + a tree line from the forest's stand mask | about 0 ms | 0 MB | right sky and glow; the far bank is only a dark band, no island, no houses |
| Planar mirror, third of the screen, with the sun's shadow cascades | +7 to +8 ms | about 4 MB | true |
| Planar mirror, half the screen, sun left out, 1.5 km | +4.4 to +4.8 ms | about 8 MB | true |
| Planar mirror, a third of the screen, sun left out, 900 m | +3.1 to +3.5 ms | about 4 MB | true, no visible loss (ripples blur it anyway) |
| **Sky + a line of single crowns marched over the forest mask and the town's parks** | **no measurable cost** (the lake views are 0.1 to 0.4 ms over TASK-317d, reeds and jetties included) | **0 MB** | close to the planar one in the five lake views compared; no houses, bridges or jetties |

A screen space reflection was not built: it only knows what is on the screen, and at the game's camera angles the far bank's upper half and everything above the top edge would vanish, which the task rules out.

## The sampler heap

D3D12 gives a frame one heap of sampler descriptors, sized by `max_sampler_descriptors_per_frame` (default 1024; 2048 is the most the engine takes). When it runs over the log fills with errors and the device can be lost. Lowered step by step on the heaviest case (ULTRA, near layers, `contact_battle` at the lake with 150 units, 40 wrecks and 501 craters in a first fight, portraits, warm-up, moving camera, then a second battle in the same process):

| Setting | Planar mirror (trees, houses, bridges, jetties) | Planar mirror, trees and near houses only | No planar mirror |
|---|---|---|---|
| 1280, 1152 | ok (one battle) | not run | not run |
| 1024 | fails (19 errors) | one battle ok, fails in a second one with a far camera (16 errors) | ok |
| 960 | not run | fails (16) | not run |
| 896 | not run | not run | ok (one battle) |
| 768 | not run | not run | fails (50, then device lost) |
| 512, 256 | fails while loading, device lost | not run | not run |

With the planar mirror the reserve below 2048 is less than a factor of two; without it, it is more.

## Decision

1. **No planar mirror as shipped** (`SceneWater.mirror_scale` 0). Every lake mirrors the mood's sky (`mood_sky_colour`, one function for sky and water) and a line of trees: the lake shader marches the mirrored ray over the forest's stand mask and the parks of the town map, leaves out the water itself, and gives the crowns uneven heights. It is as stable as a planar picture, has no reach limit and needs no second 3D picture.
2. **`WaterMirror` stays as an option** (`mirror_scale` above 0, tuned at 0.33). It lays a planar picture over the analytic one for the nearest lake in view within 900 m, not for a lake that is only a line in the view (an unseen pond cost 4.9 ms). It may be switched on when the sampler heap has room: fewer samplers per material, or a larger engine limit.
3. **What the option mirrors is a list, not a remainder**: visual layer 13 (`WaterMirror.seen_layers()`), which only trees and near houses join. A new layer is not mirrored until it asks for it.
4. **The option draws without light** (`Viewport.DEBUG_DRAW_UNSHADED`) and the suns of the battle (not those of portraits) move to a visual layer the mirror camera lacks: no shadow cascades for it. Its camera is the mirrored camera turned upside down, the ground under the water is dropped and clipped (never in the shadow pass).
5. **Scatter culled on the GPU keeps what the lake shows**: with the option on, the tree planes are widened by the mirror's rise (`ScatterCull.with_mirror`). Without it up to a tenth of the mirrored picture's pixels were missing trees.
6. **Its own lake shader** (`water_lake_scene.gdshader`), not a variant: it shares almost nothing with HIGH's.
7. **The shore line is rounded and swung in the shader** (`scene_shore.gdshaderinc`) for ground and water alike: a corner of the map's polygon is softened by up to a few metres in the picture; outline, level and rules stay.
8. **Jetties and stones are a CPU plan** (`ShoreProps`, about 0.14 s on a worker, once per battle): each follows from the outline, the depth of the bed, the footprints and the roads. Reeds stay GPU placed.
9. **`max_sampler_descriptors_per_frame` is 2048** also without the planar mirror: at 1024 the reserve would be under a third.

## Consequences

- Houses, bridges and jetties are not mirrored, and a line of trees is no picture of single trees: close to a bank its edge can be jagged.
- With the option on, a few pipelines are compiled at first sight, one of them blocking in `mid` and one in `scene_estate_main`, although its viewport is made before any mesh. Giving it the main view's anti-aliasing, scaling and lighting as well left only non-blocking ones, but its look is not tuned for that. Without the option the suite compiles nothing at first sight.
- A new material with many textures eats into the sampler heap in every pass that draws it: look for "sampler" in the log of a heavy battle.
- HIGH and LOW create none of this; only the project setting reaches them.
