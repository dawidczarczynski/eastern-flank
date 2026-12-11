# ADR 0042: Road furniture is stretches on the CPU and items on the GPU

- **Status**: accepted
- **Date**: 2026-12-11
- **Task**: TASK-218a (guardrails, noise screens, signs, lights, crossings; `true` preset only)

## Context

Roads of the `true` preset carry the furniture their class implies (TASK-218a): guardrails and noise screens on expressways, signs, delineators, street lights, give-way signs and zebra crossings. The rules come from the road class (TASK-202), the settlement cover, bridge sites and terrain, never from OSM nodes. Furniture scales with road length (a few thousand items per chunk of road), and CLAUDE.md demands that repeated visuals are placed on the GPU. TASK-253b / ADR 0041 set the pattern for items along lines.

## Decision

- **Rules are data.** `RoadFurnitureRules` (`data/visuals/road_furniture_rules.tres`, rows `RoadFurnitureRule`: kind, class, mode, context, spacing, offset from the carriageway edge, side, jitter, sign ids) plus the shared distances (junction and bridge gaps, noise-screen reach, slope limit, ...). The planner has no numbers of its own. TASK-218b adds its rows to the same table.
- **The CPU plans stretches, not items.** `RoadFurniturePlanner.plan_rect(rect)` (pure, thread-safe, per chunk on the worker threads) applies the rows to the roads in a rectangle and returns "slices": road id, cell of the first item, distance of the first item, step, count, side, offset. A slice is a run of consecutive slots that may hold an item; the only per-slot work is the test where the item would stand (rule, ground, clearance), done at the exact point `RoadFurnitureItems` (the GDScript reference) gives. Junctions (shared vertices of the courses), minor arms, bridge decks, settlement transitions and bends are map data read in the same plan. Items belong to the chunk whose rectangle holds their position, so chunks plan alone and give the same stretches in any order.
- **The GPU derives the items.** Per chunk and kind one `MultiMeshInstance3D` of identity instances without data; `road_furniture.gdshader` finds its slice by binary search in a float texture (`RoadFurnitureTexture`: headers, then the road vertices cut every 8 m with the ground height), derives the distance from the index (`first + k * step` plus a hashed jitter, `forest_tile_seed` of (road, cell)), the point and direction of the road there, and places a small mesh (`RoadFurnitureMeshes`, boxes, < 300 triangles) in a right-handed local frame (+X along the road, +Z away from it). A sign's picture comes from `RoadSignAtlas` (drawn in code, numbers only). No shadows, no per-instance lights, a visibility range per kind (rules).
- **Why not a compute layer.** Item counts are small (hundreds per chunk and kind), every mesh is a handful of boxes and one mesh per kind, so GPU_SCATTER_PATTERNS section 2's trap (cells x vertices) does not apply: vertices x items per chunk stays in the low hundred thousands and chunks outside the visibility range are culled whole. The per-slot ground test, which needs the terrain, the cover and the other roads, stays on the CPU; its cost is measured per chunk (`ChunkManager.stats()["furniture"]["plan_ms"]`).
- **Edge lines** are a bit of the ribbon's style code (`RoadRibbons.EDGE_LINES_BIT`) read by `road.gdshader` for the classes the rules list.
- **Buildings**: no building data exists yet (TASK-193): a noise screen reacts to built-up land cover (a `building` callable replaces it when the data arrives).
- **`balanced` and default are untouched**: the layer is only created when `RoadRibbons.active(grid)`.

## Consequences

- `ChunkManager.stats()` has the layer `furniture` with its item counts per kind and its draw count (`ChunkLayer.extra_stats`).
- The sign picture, mesh shapes and rows can be tuned without touching the planner; a new kind is a row, a mesh and a shader parameter.
- The slice plan is repeated for the roads that cross chunk borders (each chunk plans the roads within its neighbourhood); at ~4 world units a chunk this is a small share.
