# TASK-275c: Terrain load time (3/n) – the generated trees and ground cover placed on the GPU by area, the foliage chunk plan shrinks to rocks and OSM trees

- **Status**: idea
- **Layers**: presentation (`FoliageChunks` scatter / tree layers, `ScatterPlanner`, `TreeField`, `BurntGround`, new or extended GPU fields next to `ForestFill` / `ShrubField` / `TreeLineField`), shaders
- **Depends on**: TASK-275j (done) (soft: TASK-275b)
- **Sections**: docs/GPU_SCATTER_PATTERNS.md (read before building the layer); ARCHITECTURE "Chunked world", "Terrain rendering"; TASK-275j Implementation notes §2–§4
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The `scatter` + `trees` chunk plans stop dominating the loading screen: the generated trees and ground cover are placed on the GPU by area, so the CPU foliage plan only handles what must come from data. Load time drops on every reference hex. Target: "scene built" ≤ 30 s on the i5-2500K + RX 580.

## Context

TASK-275j measured the foliage plans (Windows, RX 580, i5-2500K with 4 cores, single runs, ±2 s):

- **Upper bound:** switching off the `scatter` + `trees` layers saves −10.7 s at 47:45, ~−6 s in the town and −27.7 s at Vilnius. Base "scene built" is 58.8 / 36.2 / 123.0 s.
- **One plan, two layers:** `FoliageChunks.source()` (`foliage_chunks.gd:114-153`) makes one ScatterPlanner plan per chunk. The second layer busy-sleeps on `OS.delay_usec(500)` and holds a pool thread, so 23 % of the 4-core pool is idle. The `scatter` layer's own output is only rocks: 20 / 15 / 0.
- **72–80 % of the plan is two per-point filters:**
  - `BuildingMask.blocks` costs 0.6–1.2 ms per point. It rasterises 512×512 tiles at 0.5 m in GDScript (`building_mask.gd:262/:310`).
  - `FeatureRibbonPlanner.is_clear` scans every segment in a ~146 m bucket (`feature_ribbon_planner.gd:367/:435`).
  - ~25 % of the filtered points are shrubs that `_drop_shrubs` throws away.
- **Kinds that can be placed by area:**
  - Open-land trees, young edge trees and forest ground cover are hash draws per hex, kept by land cover, forest edge and height, like ForestFill / ShrubField.
  - Hedge trees and riparian alders are line placement, like TreeLineField.
  - The keep-outs already exist on the GPU: `building_blocked` and the ribbon channel of the vegetation masks.
- **CPU alternative (not chosen):** merge the layers, skip the dropped shrubs, a footprint lookup and a 16 m segment grid. Expected −8 / −4 / −22 s.

Sibling: TASK-275d (near-first for every chunk layer) comes after this task. Change 3 (vegetation masks) stays TASK-275g, and the road clearance index is change 4 of 275j.

## Decisions so far (2026-12-18)

- **GPU area placement**, not the CPU fix of the existing plan. The human picked it over the smaller CPU fix.
- Tree positions may change. The look must stay in character. This was explained to the human in the 275j handoff.
- **Must keep:**
  - OSM trees stay from map data.
  - Rocks stay on the CPU.
  - Masks keep trees off roads, buildings and water.
  - `BurntGround` must still read the damage field.
  - Before/after shots at fixed cameras (`tools/side_by_side.sh`).
- **Upper-bound check first:** before implementing, skip the stage and time the whole load with `tools/load_time.sh` (process lesson from 275a/b).
- Order: this task first, then TASK-275d.

## Open questions (for /refine-task)

1. One new GPU field, or should the kinds extend the existing ones? Options: open-land and edge trees into ForestFill, ground cover into ShrubField, hedge and riparian trees into TreeLineField.
2. What stays in the CPU chunk plan (rocks, OSM tree features, anything else)? Is that one layer, so the sleeping second job disappears? Or is the remaining plan cheap enough to drop the chunk layer entirely?
3. Do the remaining CPU kinds still need `BuildingMask.blocks` / `is_clear`? If so, do they also need the cheap footprint lookup and the 16 m segment grid?
4. Which tree meshes and LODs do the GPU-placed trees use? Can they share the ForestFill impostors, and what about the hand-over to `TreeField` at near range?
5. How does `BurntGround` scorch the GPU-placed trees? Through the damage field in the shader, like the other GPU layers?
6. Do game-rule queries read the planned trees today (line of sight, cover, collision)? If so, they need a GDScript twin of the shader hash, as required by CLAUDE.md.
7. Load target per hex for the acceptance criteria. Proposed: 47:45 ≤ 50 s, town ≤ 32 s, Vilnius ≤ 100 s, or a ratio against the measured bound.
8. Frame budget of the new GPU layer(s) in ms on the RX 580. Which quality level do they sit behind?
9. Which fixed cameras are used for the before/after comparison: the three reference hexes, a town edge, a riverbank?
10. Do the 275j filter costs (`BuildingMask` tile raster, `is_clear` buckets) also slow other users enough to fix them here, or are they left to change 4 / TASK-275i?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

None (load time only; the look stays in character).

## Out of scope

- Near-first / fade-in loading of the chunk layers (TASK-275d).
- The vegetation mask jobs, forest shell and tree lines (TASK-275g / change 3 of 275j).
- The road clearance index for Vilnius (change 4 of 275j).

## Implementation notes

_Idea only._
