# TASK-275d: Terrain load time (4/n) – every chunk layer (roads too) builds only the start view behind the loading screen, the rest fades in

- **Status**: idea
- **Layers**: presentation (`BattleController` loading, `ChunkManager`, `ChunkRings`, every chunk layer's `loading_filter` and fade, `RoadRibbonField`, `TerrainMacro`, `FarSunShadow`)
- **Depends on**: TASK-275j (done) (soft: TASK-275c, TASK-275b)
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; TASK-275j Implementation notes §1, §3, §4; TASK-275b (road `loading_filter`, fade)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The loading screen goes as soon as the start view is complete. Every chunk layer builds only "start frustum ∩ draw reach" behind it. The rest of the rings, the macro bakes and the far shadow build after the first frame and fade in. This brings "scene built" toward ≤ 30 s on all three reference hexes, Vilnius included.

## Context

TASK-275j measured this on Windows with the RX 580 and the 4-core i5-2500K (single runs, ±2 s):

- **The loading ring is 4040 m × 1.5.** Today every layer's prebuild covers practically the whole cut. The prebuild wall time is about (summed worker plan time) / 4.
- **Upper bound:** switching off every layer except terrain saves −18.4 s at 47:45, −10.1 s in the town and −61.0 s at Vilnius. Limiting the terrain layer too saves about 3 s more. Expected −14 / −8 / −50 s once the near part is still built. This overlaps TASK-275c on the foliage share.
- **Roads:** the road layer already filters (TASK-275b: start frustum within 1 km, fade-in, `road_ribbon_field.gd:94`). But the 1 km radius pulls in whole 16-unit (2.3 km) chunks. The Vilnius start chunk alone is 77 s of worker time (`road_ribbons` upper bound −18.1 s at Vilnius).
- **Terrain macro:** it hits its 240-frame cap in some runs, which adds +10–16 s. That wait must not block the loading screen.
- **Projection with 275c and change 3:** 47:45 ~19–25 s, town ~12–18 s, Vilnius ~20–30 s. Vilnius is borderline without the road part.

Siblings:
- TASK-275c (GPU foliage) comes before this task.
- TASK-275g is change 3 (vegetation masks).
- TASK-275i is the cheaper road plan / drape, an alternative route for the roads.
- TASK-275h is bridges per chunk.

## Decisions so far (2026-12-18)

- Generalise TASK-275d to **every chunk layer**: terrain, terrain_near, buildings, buildings_far, foliage, roads. Each builds only "start frustum ∩ draw reach", without the 1.5 factor. Everything else fades in after the first frame. The fade-in decision for TASK-275 is from 2026-12-17.
- **Roads are included.** Pick smaller road chunks or measure the start radius to the chunk's nearest part, so Vilnius does not build 2.3 km road chunks behind the loading screen.
- **Upper-bound check first:** before implementing, skip the far part and time the whole load with `tools/load_time.sh`.
- Order: after TASK-275c, so the bound is measured on the cheaper foliage plan.

## Open questions (for /refine-task)

1. Is "start view" the exact frustum of the start camera (13 units, ~1.9 km) intersected with each layer's draw reach? Or a radius plus a margin, so that a first pan does not show empty ground?
2. Is the terrain layer near-first too, or does all terrain stay behind the loading screen (+~3 s) so the ground is never missing? Is far ground shown as coarse terrain until the fine chunk fades in?
3. Roads: road chunks of 8 units, or the start radius measured to the chunk's nearest part, or a split of a road chunk's build into sub-parts? Is TASK-275i then still needed?
4. How fast must the rest stream in after the first frame? Proposed: the view ring within ≤ 10 s, as in 275b, while holding 60 FPS. Does it use the spared-cores batches as in play?
5. Fade for layers that do not fade yet (terrain, buildings): dither or alpha, ~0.6 s like 275b? Does it cost shader variants or pipeline compiles (frame-suite gate)?
6. Terrain macro bakes and the far shadow: do they move after "scene built"? How does the load timeline show the deferred stages?
7. What if the player pans or zooms before the background build finishes? Should the camera reach be prioritised, as the ChunkManager does in play?
8. Load target per hex for the acceptance criteria. Proposed: after 275c, 47:45 ≤ 35 s, town ≤ 22 s, Vilnius ≤ 45 s. The ≤ 30 s goal also needs change 3.
9. Does the menu battle backdrop or the screenshot / perf tooling rely on a full prebuild (e.g. `tools/readme_screenshot.sh`, the frame suite)? They may need a "wait for everything" switch.

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

None (load time only; far scenery fades in after the loading screen).

## Out of scope

- Making the plans themselves cheaper (TASK-275c, TASK-275e, TASK-275i).
- The vegetation mask jobs (TASK-275g).

## Implementation notes

_Idea only._
