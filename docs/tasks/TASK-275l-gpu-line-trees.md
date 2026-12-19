# TASK-275l: Terrain load time (3b/n) – hedge trees and riparian alders placed on the GPU as line placement

- **Status**: done (dropped: upper bound below the stop rule)
- **Layers**: presentation (`FoliageChunks`, `ScatterPlanner`, `TreeField`, `BurntGround`, `TreeLineField` style line field), shaders
- **Depends on**: TASK-275k
- **Sections**: docs/GPU_SCATTER_PATTERNS.md (§1-§9, line placement in §8); ARCHITECTURE "Chunked world", "Terrain rendering"; TASK-275j Implementation notes §2-§4; TASK-275k Implementation notes
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The last generated tree kinds leave the CPU plan: hedge trees and riparian alders are placed on the GPU along their lines. After this task only rocks (<= 20) and OSM tree features stay in a CPU plan, which is tiny or gone.

## Context

Second half of TASK-275c (a: TASK-275k, area kinds). Hedge trees and riparian alders cost 0.3 / 0.7 s (47:45), 0.2 / 1.6 s (Vilnius), 0.3 / 0.8 s (town) of worker time in the plan, plus their share of the building / ribbon filters. `TreeLineField` (TASK-253b) already draws tree lines and hedgerows on the GPU along polylines (`ScatterPolyline` / `scatter_polyline.gdshaderinc`: slot k of a line, jittered along it, offset to a side); the riparian alders follow the river and marsh banks. Keep-outs: `building_blocked` and the ribbon channel of the vegetation masks. No rule in `src/core` / `src/ai` reads the planned trees.

## Assumptions

- **[ASSUMPTION] Extend `TreeLineField`** (hedge trees as a new line kind of its rules; alders as a bank line kind taken from the river / marsh line data it already gets or the bank data `ShrubField` uses for riparian carr), not a new field: same polyline sampling, same impostor / full hand-over.
- **[ASSUMPTION] Quality, meshes, shadows, hand-over** as in TASK-275k (existing foliage quality level, `TreeMeshes` + `TreeImpostors`, one shared band expression, range follows the view).
- **[ASSUMPTION] Look tolerance:** per-kind count within +-10 % of the old plan per hex type; positions may change.
- **[ASSUMPTION] Load split:** 275k takes >= 60 % of the bound, this task the rest so that both together reach >= 70 %.

## Acceptance criteria (testable)

- [x] Upper bound first: before implementing, skip the remaining `trees` plan with a throwaway switch (not committed), time the whole load with `tools/load_time.sh` on 47:45, town, Vilnius from the state after 275k, record it in Implementation notes; stop and ask the human if a bound is < half of what 275k's notes leave (the share of the 275j bound not yet taken).
- [ ] GDScript reference of the line placement and the shader twin share constants and expressions (test compares fixed slots of a test polyline).
- [ ] Hedge-tree and alder counts on the three reference hexes (47:45, town, Vilnius 64:17) are within +-10 % of the old plan (numbers fixed in the test from the pre-change run); species mix unchanged within +-5 percentage points.
- [ ] Keep-outs: on a test map with a hedge crossing a road and a building and an alder line crossing a bridge, the reference places 0 trees on a road ribbon, a building footprint or water.
- [ ] Alders stand on the bank side only: every alder is within 12 m of the river edge and not inside the channel (reference test on a curved river).
- [ ] Hand-over: one shared expression for full model and impostor (test: same text); at the band centre exactly one of the two draws an item.
- [ ] `BurntGround` reads the damage field for these trees: a hedge tree inside a burn is scorched, one outside is not.
- [ ] After the task the CPU foliage plan contains only rocks (<= 20 at 47:45) and OSM tree features: a counting test shows 0 hedge and 0 alder candidates generated or filtered, and `BuildingMask.blocks` / `FeatureRibbonPlanner.is_clear` are called 0 times by the plan.
- [ ] The `trees` chunk layer's plan costs <= 20 ms per chunk (test on a 47:45 chunk) or the layer is removed (then `scatter` / `trees` rows are absent from the `Load timeline:` line).
- [ ] No-GPU fallback and a unit test that does not need a GPU.
- [ ] Load, median of 3 `tools/load_time.sh` runs on the RX 580 / i5-2500K: with both 275k and this task, "scene built" at 47:45 <= 51 s, town <= 32 s, Vilnius <= 104 s (>= 70 % of the 275j bound -10.7 / ~-6 / -27.7 s; base 58.8 / 36.2 / 123 s); `plan scatter` + `plan trees` rows together <= 15 % of their 275j values.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (views start, in_forest, village, crop_field, town; no new absolute budget), the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. `tools/side_by_side.sh` before and after at the fixed cameras of `tools/perf_views.json` (start, village, crop_field, shore, town) plus a riverbank with alders: same hedge and alder density and character.
2. Open 47:45, the town hex and Vilnius 64:17; read the `Load timeline:` line and the "scene built" time against the targets above.
3. Check no hedge tree or alder on roads, buildings, bridges or in the water.
4. Burn ground with a shell beside a hedge; expect the trees in the circle to scorch.
5. Zoom from a hedge close-up to the far view and pan fast; watch for LOD popping.

## Player manual

None (load time only; the look stays in character).

## Out of scope

- Area kinds (TASK-275k); rocks and OSM tree features stay on the CPU.
- Near-first loading (TASK-275d), vegetation mask jobs (TASK-275g).

## Implementation notes

**1. Upper bound** (2026-12-18; throwaway switch in `FoliageChunks._plan_source` that skipped `HedgePlanner` / `RiparianPlanner`, so the `trees` plan kept only rocks and the OSM / rule trees; removed again, never committed; RX 580 / i5-2500K, `tools/load_time.sh`, LOAD_FULL=0, "scene built", 3 runs each):

| hex | base (same day) | median | skip switch | median | Δ wall |
|---|---|---|---|---|---|
| 47:45 | 49.97 / 44.80 / 44.91 | **44.91 s** | 49.62 / 53.21 / 50.51 | 50.51 s | +5.6 (noise) |
| town | 30.74 / 28.08 / 28.36 | **28.36 s** | 30.72 / 30.49 / 34.77 | 30.72 s | +2.4 (noise) |
| 64:17 | 86.74 / 85.56 / 85.58 | **85.58 s** | 93.15 / 99.76 / 88.40 | 93.15 s | +7.6 (noise) |

The skip runs were slower in stages the switch does not touch (`map_build` +2-5 s, `tree_lines` +0.3-3 s, `chunk_prebuild` +1-3 s: outside load on the machine during that series), so the wall-clock bound is below the noise. The stage the switch does touch, `plan trees` (summed worker ms): 47:45 1110-1286 → 893-1011 (**about -0.2 s of worker time**), town 865-873 → 576-643 (**-0.25 s**), Vilnius 1946-2012 → 1507-1642 (**-0.4 s**). Spread over the prebuild's worker threads that is ~0.05-0.1 s of wall time per hex.

**Stop rule:** the 275j bound for `scatter` + `trees` was -10.7 / ~-6 / -27.7 s; TASK-275k took -9.6 / -5.6 / -28.6 s (58.7 → 49.1, 36.0 → 30.4, 124.4 → 95.8), which leaves ~1.1 / ~0.4 / 0 s; half of that is 0.55 / 0.2 / 0 s. The measured bound (≤ 0.1 s wall, ≤ 0.4 s worker) is below half at 47:45 and town: **stopped before implementing, as the criterion says.** The load targets (≤ 51 / 32 / 104 s) are already met. Note also that moving the lines to `TreeLines.build` would put map-wide line cutting into the `tree_lines` stage, which the main thread already waits 4.2 / 1.4 / 5.6 s for, so the change could well make the load slower, not faster.

**Decision (human, 2026-12-19): dropped.** The bound is below the stop rule at 47:45 and town, the load targets are already met, and GPU line placement would move map-wide hedge / bank cutting into the `tree_lines` stage the main thread waits on. Hedge trees and riparian alders stay a small CPU plan in `FoliageChunks` (~0.2–0.4 s of worker time). No code changed.
