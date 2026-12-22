# TASK-278: Real-scale look: Terrain load time – a cheaper or batched exact raw_height for the building fit (core)

- **Status**: done
- **Layers**: core (`src/core/` WaterTerrain, terrain surface: batch query) + presentation (`src/presentation/ring_surface.gd`, `src/presentation/terrain_near.gd`, BuildingGround.fit); core stays pure (RefCounted / Resource, no nodes, deterministic)
- **Depends on**: TASK-275q (done), TASK-275f (done)
- **Sections**: ARCHITECTURE "Chunked world"; Implementation notes of TASK-275f (2026-12-21 and 2026-12-22) and TASK-275q (lines ~169-260)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

Cut the load time of city maps: the exact ground height query behind the building fit (`BuildingGround.fit` -> `TerrainNear.raw_height` -> `RingSurface.drawn_height_at` -> core) is the biggest single cost of the building plans. Output stays bit-identical.

## Context

- After 275q + 275f, Vilnius 64:17 summed worker time of `plan buildings` + `plan buildings_far` is 26.5 s (32.5 s before 275f). The fit is ~12 s of it: ~535 k `raw_height` calls at ~20 us (472 k distinct, 11.8 % repeats). With every other stage removed the plan would still take 13.6 s.
- After 275q `ground_height` is 8-13 us a call (ring path 9-13 us): dry raster (`WaterTerrain._dry_cells`, DEM_CELL / DRY_CELL), fused `height_and_dry`, tight segment index, RingSurface interior shortcut.
- Existing references: golden harness `.screenshots/prof_gh.gd` with `PROF_GOLDEN=check` (ground_height / height_at / drawn_height_at ... 0 mismatches at the 3 hexes) plus `golden_ring_<hex>.bin`; 275f md5 of every LOD1 / far plan tile in `.screenshots/275f/base_{47_45,64_17}.lod{1,2}` and mask md5 `mask_base_*.txt` (scripts `.screenshots/prof_buildings.gd`, `.screenshots/275f/mask_hash.gd`).
- 275f closed at -18.6 % (gate -50 % waived by the human); this task is the path to the remaining saving.

## Decisions

- 2026-12-22 (human) Bar: measured first. Gate = Vilnius 64:17 summed fit time (re-measure at task start) >= 40 % cheaper (<= ~7.2 s of ~12 s), median of 3 on the RX 580 / i5-2500K; 47:45 and town must not get slower.
- 2026-12-22 (human) Stop rule: if the measured upper bound of the allowed techniques is < 20 % of the fit, stop and report the table with options to the human; the target is not lowered by the agent.
- 2026-12-22 (human) Callers: `BuildingGround.fit` and its near-vertex heights only. The road drape is out of scope (already cut by TASK-275i / 275q; follow-up if re-measured to matter).
- 2026-12-22 (human) Allowed techniques, all output bit-identical: (a) cheaper single query in the ring + water path (`RingSurface` / `WaterTerrain.drawn_height_at`, common interior-tile case, exact by construction); (b) batched block query in core (heights for a footprint / vertex set in one call sharing hex / raster / segment lookups; result equals N single calls); (c) cut-wide shared vertex cache (thread-safe or per part, bounded memory, no growth across loads). Each is measured first with a throwaway upper-bound switch; only techniques whose bound justifies it are implemented.

## Acceptance criteria (testable)

- [x] Measure first: fit-stage time (and `raw_height` call count) recorded at 47:45, town and Vilnius; for each of (a), (b), (c) a throwaway upper-bound switch measured; table in Implementation notes; stop rule applied (bound < 20 % of the fit -> stop, report, no implementation).
- [x] Bit-identical: `PROF_GOLDEN=check` shows 0 mismatches at 47:45 / town / Vilnius (`golden_ring_<hex>.bin` unchanged) and the md5 of every LOD1 / far plan tile equals the 275f references.
- [x] Batch API (if built) equals N single calls on shore, bridge (river crossing / narrow channel; bridges do not shape the ground), open-water, off-map and border-tile fixtures (unit test, values compared exactly).
- [x] Batch API is independent of order and size: shuffled and split batches give the same values per point (unit test).
- [x] (n/a: not built, bound 0 %) Cache (if built): bounded size (test asserts the cap), same results with the worker pool at 1 and 4 threads and in forward / reverse order, no growth across repeated loads.
- [x] Pure core: new core code is RefCounted / Resource only, no nodes; unit tests written first (TDD), each < ~2 s; wall-clock asserts only in `tests/timing_tests.txt`.
- [x] Load gate: Vilnius summed fit time >= 40 % cheaper than the re-measured base (median of 3); 47:45 and town fit not slower; scene-built time not slower.
- [x] Ring fill (`Chunk rings:` line) not slower than before (the ring path is shared).
- [x] Readme image / map hash unchanged.
- No frame suite: nothing drawn changes (output bit-identical).

## Playtest (for the human)

1. Load Vilnius and 47:45; compare the `Load timeline:` and plan times with the 275f numbers (Vilnius `plan buildings` + `buildings_far` 26.5 s before this task).
2. Buildings and roads look unchanged (output is bit-identical).

## Player manual

None (internal, no visible change).

## Out of scope

- Road ribbon drape (follow-up if re-measured to matter).
- GPU port of the ground fit.
- Any height, mesh or visual change.
- The mask raster and mass code of 275f.

## Implementation notes

### 2026-12-22: (a) + (b) implemented – gate met (Vilnius fit -43.0 %), bit-identical; (c) dropped by its bound

**Measurement setup.** `SCREENSHOT_ROAD_RING=70000 tools/load_time.sh --runs=3` on the Windows
Godot (RX 580, i5-2500K), camera still, nothing else on the CPU; the fit time is a throwaway
counter (not committed): the wall time of every `BuildingGround.fit` that computes (cache misses),
summed over the worker threads, and the `raw_height` calls it caused (memo misses), printed on the
`Chunk rings:` line. Each batch's mirror copies of the changed files were `cmp`-checked
(`MIRROR_OK=1`). Logs: `.screenshots/load_time/278_{base,bound_q,bound_a,bound_c,v1,v2,after,after2}`
(+ `.txt`); scripts `.screenshots/278/` (not committed).

**Base (HEAD d5af6f4, median of 3):**

| hex | fit ms (runs) | **fit** | raw_height calls / fits | plan buildings + far ms | ring fill ms | scene built s |
|---|---|---|---|---|---|---|
| 47:45 | 1 951 / 1 947 / 1 950 | **1 950** | 67 001 / 4 463 | 5 024 + 1 829 | 9 003 | 23.37 |
| town | 906 / 921 / 914 | **914** | 32 565 / 2 435 | 2 673 + 1 593 | 7 230 | 16.95 |
| Vilnius 64:17 | 10 634 / 10 676 / 11 637 (³) | **10 676** | 278 047 / 16 056 | 22 851 + 4 015 | 17 860 | 36.91 |

(³) a disturbed run (scene built 41.0 s). Gate: Vilnius fit <= 6 406 ms (-40 %). In the game one
`raw_height` costs ~31 us of fit time (headless ~20 us).

**Upper bounds at Vilnius (throwaway switches in `TerrainNear._memo_height`, the fit's only
`raw_height` path; restored afterwards, git clean):**

| switch | fit ms (runs) | **median** | saving | of the fit |
|---|---|---|---|---|
| Q: query free (`h = 0.0`): the floor of any technique, the bound of (b) batching | 2 029 (1 run) (⁴) | **2 029** | -8 647 | **81 %** |
| A: every query as cheap as the cheapest exact path (DEM cell: dry-raster test + heightfield read, no ring, no carve) | 5 349 / 4 599 / 4 706 | **4 706** | -5 970 | **56 %** |
| C: cut-wide shared vertex cache (Dictionary under a Mutex, in front of `raw_height`) | 10 669 / 10 725 / 10 674 | **10 674** | -2 | **0 %** |

(⁴) With all heights 0 the rest of the load degenerates (scene built 765 s), so Q was stopped after
one run; its fit number is valid and far from the stop line. Stop rule: the bounds of (a) and (b)
are far above 20 % of the fit; (c) gains nothing (the 12 % repeated vertices are eaten by the lock
and the shared Dictionary) and was not implemented.

**Where a query went (headless Vilnius, the 516 k distinct fit vertices, us per call):**
`raw_height` 20.1 = TerrainNear 2.0 + RingSurface 4.4 + WaterTerrain 13.8. By dry-raster class:
DEM cells (88.6 % of the points) 8.0 us through the ring (3.7 in the water); DRY cells (7.6 %)
66 us; other cells (3.8 %) 91 us. In DRY / other cells the carve loop of `drawn_height_at`
projected ~27 segments per point (its 100 m cell's `_seg_list`) of which **none** carve a building
vertex (0.0 per point), ~28 us of the 66 / 91.

**What changed (all exact; no height changes):**
- **(a) `WaterTerrain.drawn_height_at`, cheaper single query:**
  - DEM cell: the DEM is the drawn height when the carve fade (`carve_fade_steps` x step) is within
    `_carve_margin` – the smallest `zone - widest half width` of any segment, computed in
    `_index_reaches` (>= 41 m with the shipped numbers: `fade_m` + 1 m). No zone reaches a DEM
    cell (raster slack 0.25 m), so every segment's run is >= the fade and the carve loop skips them
    all.
  - Carve raster (`WaterCells.carve_raster`, `WaterTerrain._carve_cells`, on the dry raster's
    10 m cells): 1 where no segment's widest half width + `CARVE_FREE_M` (10 m; the near mesh's
    fade is 9 m) + 0.25 m meets the cell; up to 8 consecutive segments count as one capsule around
    their chord, grown by the vertices' distance from it (a superset, as the zone pass of the dry
    raster). A fade up to `CARVE_FREE_M` in such a cell returns the shaped height without the loop
    (all of DRY / other cells' building vertices). Built in ~24 ms at Vilnius (86 ms with one
    capsule per segment, which made the 47:45 `water_terrain` stage ~100 ms slower); 0.8 MB.
  - The dry cell is looked up once (it was twice: `height_m` and the carve); the carve loop moved
    unchanged to `WaterDrawn.carved` (water_terrain.gd's 1 000-line cap).
  - `_shape`'s zone loop has `WaterGeom.project` inline (same operations and order; ~3 % of the fit;
    also the road drape's `ground_height`).
- **(b) batched block query:** `BuildingGround.fit` reads the near surface at all its footprint and
  plate points through `TerrainNear.surface_heights_memo(points, scale, memo)`: the vertices not
  in the part's memo yet go as one `TerrainNear.raw_heights` batch -> `TerrainSurface.drawn_heights_at`
  (one hex lookup per point, off-map points to the ring's DEM field directly, the rest one
  `WaterTerrain.drawn_heights` batch, border tiles blended as before) -> `WaterDrawn.heights`
  (dry-raster test inline, DEM cells' heights as one `RenderHeightfield.heights_m` batch that
  reuses its chunk lookup) – then interpolated as `surface_height_memo` does, without its
  per-point call chain. The order and the batch size never change a value (each point is computed
  alone; only lookups are shared).
- Not done: (c) (bound 0 %). Nothing drawn changes.
- `tools/check.sh --full`: 4 213 tests, 0 failed, lint clean. In that run the timing process
  crashed (engine signal 11) after its first test; all 27 timing tests then passed on their own
  (`TEST_TIMING=only`). `tests/shard_weights.json` / `tests/slow_tests.txt` did not change.

**Bit-identity:**
- `PROF_GOLDEN=check` (`.screenshots/prof_gh.gd`, the final code): 0 mismatches at 47:45 (1.91 M
  + ring 5.70 M values), town (1.54 M + 5.02 M) and Vilnius (1.83 M + 5.56 M); the
  `golden_*.bin` / `golden_ring_*.bin` files are unchanged (md5 before = after).
- Per-tile md5 of every LOD1 / far plan tile equals the 275f references
  `.screenshots/275f/base_{47_45,64_17}.lod{1,2}` (`cmp`); mask tiles equal
  `mask_base_{47_45,64_17}.txt`.
- Every fit of every LOD1 building of the cut (one memo per plan part, as the layer does) and the
  near vertex heights have the same md5 before and after at all three hexes
  (`.screenshots/278/prof_fit.gd`).
- Readme image / map hash: proven unchanged through the bit-identical heights and plan / mask
  hashes (as TASK-275q); no frame suite (nothing drawn changes).

**After (final code, median of 3; base from the table above):**

| hex | fit ms (runs) | **fit** | change | plan buildings + far ms | ring fill ms | scene built s | `water_terrain` stage ms |
|---|---|---|---|---|---|---|---|
| 47:45 | 1 162 / 1 161 / 1 170 | **1 162** | **-40.4 %** | 5 024 + 1 829 -> 4 221 + 1 828 | 9 003 -> 8 799 | 23.37 -> 23.18 | 1 588 -> 1 615 |
| town | 574 / 573 / 577 | **574** | **-37.2 %** | 2 673 + 1 593 -> 2 306 + 1 582 | 7 230 -> 6 976 | 16.95 -> 16.89 | 842 -> 862 |
| Vilnius 64:17 | 6 088 / 6 103 / 6 064 | **6 088** | **-43.0 %** | 22 851 + 4 015 -> 18 053 + 3 952 | 17 860 -> 15 899 | 36.91 -> 36.08 | 2 569 -> 2 591 |

Gate met: Vilnius 10 676 -> 6 088 ms (<= 6 406); 47:45 and town fits faster; ring fill and scene
built faster at all three hexes. Headless (`prof_fit.gd`, every LOD1 fit of the cut, serial):
Vilnius 13 185 -> 8 327 ms (-37 %), 47:45 4 187 -> 2 740 ms, town 3 369 -> 2 237 ms.

**Tests added** (unit, each file under its existing budget):
- `test_water_terrain`: the drawn height is the same with and without the rasters at the probe
  points for three mesh steps; a carve wider than the zones' margin and a fade beyond
  `CARVE_FREE_M` take the full path (both guards mutation-checked: removing either fails);
  `drawn_heights` equals single calls (and the no-raster path) at shore, river, lake, island, dry
  and off-area points; shuffled and split batches (sizes 1, 7, 333, all) and an empty batch; the
  carve raster is conservative (points across every segment's half width + reach; a 3 m smaller
  reach fails it) and deterministic.
- `test_ring_surface`: `drawn_heights_at` equals `drawn_height_at` at interior, border and off-map
  points, with and without water, for a near step and a coarse one, shuffled and split.
- `test_terrain_near`: `raw_heights` equals `raw_height` inside, on the lattice border and corners
  and clamped beyond it, reversed and split; `surface_heights_memo` equals `surface_height_memo`
  per point, keeps exactly its vertices, keeps known memo entries, and is the same split over two
  calls.
- `test_building_field`: the batched fit equals the fit read one vertex at a time without a memo
  (plates included). The existing order / thread test (`test_plans_are_the_same_in_any_order_and_on_any_thread`,
  1 vs 4 threads, forward / reverse) still passes.

