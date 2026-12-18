# TASK-275k: Terrain load time (3a/n) – open-land trees, young edge trees and forest ground cover placed on the GPU by area

- **Status**: ready
- **Layers**: presentation (`FoliageChunks`, `ScatterPlanner`, `TreeField`, `BurntGround`, GPU field next to `ForestFill` / `ShrubField`), shaders
- **Depends on**: TASK-275j (done) (soft: TASK-275b)
- **Sections**: docs/GPU_SCATTER_PATTERNS.md (§1-§9, read before building the layer); ARCHITECTURE "Chunked world", "Terrain rendering"; TASK-275j Implementation notes §2-§4
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The `scatter` + `trees` chunk plans stop dominating the loading screen: the open-land trees, the young edge trees and the forest ground cover are placed by a GPU field, so the CPU foliage plan keeps only hedge trees, riparian alders, rocks and OSM tree features. Split of TASK-275c (a: area kinds, this task; b: line kinds, TASK-275l).

## Context

TASK-275j (RX 580, i5-2500K, single runs ±2 s): switching off the `scatter` + `trees` layers saves -10.7 s at 47:45 (base "scene built" 58.8 s), ~-6 s in the town (36.2 s), -27.7 s at Vilnius (123 s). 72-80 % of the plan is the per-point filters `BuildingMask.blocks` and `FeatureRibbonPlanner.is_clear`; ~25 % of the filtered points are shrubs that `FoliageChunks._drop_shrubs` throws away; the second layer's job busy-sleeps (`OS.delay_usec(500)` in `FoliageChunks.source`) and holds a pool thread (23 % of the pool idle). The shader keep-outs exist already: `building_blocked` and the ribbon channel of the vegetation masks. No rule in `src/core` / `src/ai` reads the planned trees (grep), so no game-rule query needs them.

## Assumptions (no open questions left; change them in the task if the human disagrees)

- **[ASSUMPTION] One new field, not an extension.** Open-land and young edge trees get a new `AreaTreeField` (reference class + `area_tree_*.gdshaderinc` / compute pass, `CompactedScatterLayer`) that reuses the `ForestFill` hash helpers, stand mask and lattice reads; forest ground cover is a new habitat kind of `ShrubField`'s rules (same hash, same near / impostor hand-over). Why: `ForestFill` derives dense forest from the stand mask, open-land trees follow other rules (land cover, forest edge, height), mixing them would put a second rule set into its tested shader; `ShrubField` already is the ground-cover technique.
- **[ASSUMPTION] Meshes and LODs:** the trees use `TreeMeshes` / the `TreeImpostors` atlas like the forest trees; full model to the near range, impostor beyond, per-item band hand-over after GPU_SCATTER_PATTERNS §4 (one expression, range follows the view). Shadows as today (`shadow_casters` rule per layer, `ShadowCasterRules`).
- **[ASSUMPTION] Quality:** the field sits behind the existing foliage quality level (`GraphicsQuality`), no new level.
- **[ASSUMPTION] Look tolerance:** per-kind tree count within +-10 % of today's per hex type (averaged over the three reference hexes); positions may change.
- **[ASSUMPTION] Load split:** TASK-275k takes the bulk (>= 60 % of the bound), 275l the rest; together >= 70 % of the bound.
- Streaming: the field follows the camera (compute layer, no chunks), so the §5 ring trap does not apply; if a chunk layer is used instead its build ring is >= 1.5x its draw range.

## Acceptance criteria (testable)

- [ ] Upper bound first: before implementing, skip the `scatter` + `trees` layers with a throwaway switch (not committed), time the whole load with `tools/load_time.sh` on 47:45, town, Vilnius, record it in Implementation notes; stop and ask the human if a bound is < half of the 275j value (-10.7 / ~-6 / -27.7 s).
- [ ] GDScript reference of the placement hash (`AreaTreeField`) and the shader twin use the same constants and expressions (test compares the text / values of fixed cells, like `test_forest_fill`).
- [ ] Per-kind tree counts (open-land, young edge, ground cover) on the three reference hexes are within +-10 % of the values the CPU plan produced (numbers fixed in the test from the pre-change run).
- [ ] Species mix per land cover unchanged: each species' share per land cover within +-5 percentage points of the old plan.
- [ ] Keep-outs: over a 200 m x 200 m test map with a road, a building footprint and a river, the reference places 0 trees whose point lies on a road ribbon, a building footprint or water.
- [ ] No tree and no ground cover when `building_blocked` or the ribbon channel is set at its cell (reference and shader twin agree on 100 fixed cells).
- [ ] The hand-over uses one shared expression for the full model and the impostor (test: the two shader expressions are the same text); at the band centre exactly one of the two draws an item.
- [ ] `BurntGround` reads the damage field for the GPU-placed trees and ground cover: a tree inside a burn of radius r is scorched, one outside is not (reference test with the `MAX_BURNS` array).
- [ ] `FoliageChunks` no longer generates the dropped shrub kinds (bushes, edge shrubs, meadow scrub): a counting test shows 0 generated and 0 filtered shrub candidates per plan.
- [ ] `FoliageChunks.source` has no `OS.delay_usec` loop and no waiting thread: `scatter` and `trees` are one plan job per chunk (test: planning a chunk runs `_plan_source` once and calls no `delay_usec`; grep finds no `delay_usec` in `foliage_chunks.gd`).
- [ ] The remaining CPU plan holds only hedge trees, riparian alders, rocks (<= 20 at 47:45) and OSM tree features; no open-land, edge-tree or ground-cover point is generated or filtered by it.
- [ ] A no-GPU fallback exists (no RenderingDevice: tests run headless without the compute pass) and a unit test does not need a GPU.
- [ ] Load, median of 3 `tools/load_time.sh` runs on the RX 580 / i5-2500K: "scene built" at 47:45 <= 52.4 s, town <= 32.6 s, Vilnius <= 106.4 s (>= 60 % of the bound; base 58.8 / 36.2 / 123 s).
- [ ] In the `Load timeline:` line the `plan scatter` row is <= 1 s and the `plan trees` row is at most 40 % of its 275j value (47:45 26.1 s, Vilnius 66.5 s, town 15.7 s).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (views start, in_forest, village, crop_field, town; no new absolute budget), the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. `tools/screenshot.sh` / `tools/side_by_side.sh` before and after at the fixed cameras of `tools/perf_views.json`: start, in_forest, village, crop_field, shore, town. Expect the same density, species mix and character; positions differ.
2. Open 47:45, the town hex and Vilnius 64:17; read the `Load timeline:` line (plan scatter / plan trees rows) and the "scene built" time against the targets above.
3. Look for trees on roads, buildings and water, at the village and town edges and along a river: expect none.
4. Burn ground with a shell next to forest and open-land trees; expect the trees and ground cover in the circle to scorch.
5. Zoom from the in-forest view out to the far view and pan fast at the closest zoom; watch for popping, items "eaten" at the screen edge and a visible LOD wave.

## Player manual

None (load time only; the look stays in character).

## Out of scope

- Hedge trees and riparian alders (TASK-275l); rocks and OSM tree features stay on the CPU.
- Near-first / fade-in loading (TASK-275d), vegetation mask jobs (TASK-275g), road clearance index (change 4 of 275j).

## Implementation notes

_Filled in by the agent when done._
