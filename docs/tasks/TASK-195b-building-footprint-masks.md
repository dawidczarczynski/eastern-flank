# TASK-195b: Buildings in the world – footprint masks for vegetation, roads / overlays on the flattened ground, footprint query

- **Status**: blocked
- **Layers**: core (new pure footprint query), presentation (a footprint mask with a shader twin read by every placing layer of the `true` preset, `RoadRibbons`, `GroundOverlay`, grid lines)
- **Depends on**: TASK-195a (the mask, the flattening the roads follow and the playtest need the drawn buildings and its tile grid; the core query alone needs only TASK-193)
- **Sections**: ARCHITECTURE "Chunked world", "Grass and wind", "Trees", "Terrain rendering"; ADR 0043 (decisions 4, 7); ADR 0033; docs/GPU_SCATTER_PATTERNS.md sections 3, 6, 9; Implementation notes of TASK-195a
- **Model**: opus (one mask expression twinned into the compute passes and vertex shaders of several GPU layers, plus the CPU planners)
- **Tags**: battle-look, perf-scale

## Goal

No tree, shrub, grass tuft or crop grows through a house, roads and map overlays lie cleanly on the ground around buildings, and the game knows where every footprint is so later unit placement and navigation can keep units out of buildings.

## Decisions (human, 2026-12-11)

- Mask = per-tile rasterised footprints + ~1 m margin, GDScript reference + shader twin for the GPU layers; CPU planners read the reference.
- A pure-core footprint query (point-in-footprint, rect overlap, both with a margin) for TASK-254 / TASK-263 / TASK-206; wiring it into placement / navigation is theirs.
- Own small budget: mask sampling <= 0.1 ms; the frame suite gate applies (it changes what vegetation draws).

## Assumptions

- **[ASSUMPTION]** Mask texel 0.5 m within the near window (>= 300 m around the camera: grass, shrubs, full trees, crops) and 2 m beyond to the forest impostor reach, the far level dilated by one texel so it never lets an item into a footprint; both as window textures that follow the camera like `NearHeightCache`, filled per 195a tile on worker threads.
- **[ASSUMPTION]** Margin 1.0 m around the outer ring (covers the 0.4 m eaves); courtyards (holes) are free again 1.0 m inside the hole's ring; a `man_made` point is a disc of its type's default radius (4 m for a silo when untyped).
- **[ASSUMPTION]** Buildings occlude roads and overlays like terrain does (no x-ray); "draw correctly" means ribbons and overlays lie on the flattened ground and never sink into it or z-fight with a ground plate.
- The land-cover keep-off of `VegetationMasks` (built-up land, 4 m) stays as it is; the footprint mask only removes more.

## Acceptance criteria (testable)

- [ ] `BuildingFootprints` (`src/core/`, `RefCounted`, no Node) built from a `BuildingGeometry` (`HexGrid.buildings()` or `TacticalLayer.buildings_in`) with a uniform cell index ([ASSUMPTION] 64 m cells).
- [ ] `contains(point, margin_m)`: true inside an outer ring or within `margin_m` of it, false inside a hole farther than `margin_m` from its ring; a 10 x 8 m box: centre true, 0.9 m outside true at margin 1.0, 1.1 m outside false; courtyard 40 x 40 with a 20 x 20 hole: hole centre false.
- [ ] `overlaps_rect(rect, margin_m)` and `in_rect(rect, margin_m) -> PackedInt32Array` (building indices): a rect touching a wall within the margin overlaps, one 0.1 m beyond does not.
- [ ] Suwałki village test (cut fixture): every building of the village is found by `in_rect` over the village area (count = buildings in the geometry there) and `contains(an interior point, 0)` is true for each; the tile centres of the village that lie inside a footprint + 1 m are listed in the notes (input for TASK-254 / TASK-263).
- [ ] Thread-safe and deterministic: 10 000 queries from 4 threads equal the sequential answers; index build for the Suwałki battle cut <= 200 ms, a query <= 0.02 ms on average (timing test in `tests/timing_tests.txt`).
- [ ] `BuildingMask` reference: `blocked(x, z)` true for every point of a footprint + 1.0 m (sampled on a 0.25 m grid over 50 Suwałki buildings), false beyond footprint + 2.0 m; shader twin `building_mask.gdshaderinc` with the same constants and expression (shared-text test).
- [ ] Every placing layer of the `true` preset skips an item whose position is blocked, before any heavy work (cheap tests first): full forest trees and impostors, `ShrubField`, `GpuGrassField` (near and far band), crops, tree lines, road furniture and the CPU `ScatterPlanner` / `ForestFill` / `GrassPlanner` plans.
- [ ] Per layer, over a Suwałki village tile, its reference places zero items inside footprint + 1.0 m, and the items farther than footprint + 2.0 m are identical with and without the mask (the mask only removes).
- [ ] No GPU (headless / Compatibility): the mask window is not built, the CPU planners still honour the reference; a test needs no GPU.
- [ ] Mask window updates as the camera moves: a new 195a tile's mask is uploaded within the frame budget (<= 1 ms main thread per frame, measured headless); a building appears in the mask before its LOD1 tile is drawn (test on the order).
- [ ] Roads: `RoadRibbons` and the hex grid lines / `GroundOverlay` meshes in the near ring follow the flattened ground of TASK-195a (same reference; within 0.05 m of `TerrainNear.drawn_height_at` at 100 sample points inside flatten blend zones) and keep their usual lift above a ground plate (no z-fight).
- [ ] Mask cost: <= 0.1 ms over all vegetation layers at the `village` and `town` views (before / after rows of `tools/perf.sh` per layer in the notes).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. `tools/run_windows.sh --scenario=suwalki_battle` (`true`, HIGH). Zoom to the closest level in a village and in a forest-edge hamlet: no tree, bush, grass tuft or crop grows through a wall or roof; vegetation starts about a metre from the walls; courtyards of town blocks may have grass.
2. Pan fast at the closest zoom along a village street: no vegetation pops into or out of houses at the screen edges.
3. Roads beside houses and the hex grid / a selected unit's range overlay lie on the ground next to walls – no strip buried or floating, no flicker on a hall's ground plate.

## Player manual

None (look only; the footprint query is not used by any rule yet).

## Out of scope

- Using the query for unit placement, deployment slots or paths (TASK-254 / TASK-263 / TASK-206); buildings as cover or obstacles; hit / selection on buildings.
- Facades (TASK-196), landmarks (TASK-197), yards and plots around houses (TASK-198), destruction.

## Implementation notes

_Filled in by the agent when done._
