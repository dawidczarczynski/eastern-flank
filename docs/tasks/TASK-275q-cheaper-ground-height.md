# TASK-275q: Terrain load time – a cheaper exact ground_height on real-water maps (2x, incl. RingSurface)

- **Status**: done
- **Layers**: core (`TerrainSurface.ground_height`, `WaterTerrain` `_shape` / `_dry` / `_shore_distances` / `_index_reaches` / `from_field`); presentation (`RingSurface.height_at` / `_blend` / `edge_ramp` / `_on_map` – the game's surface)
- **Depends on**: – (soft: TASK-275i, TASK-275f – their measurements are the base)
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; Implementation notes of TASK-275i and TASK-275f (2026-12-21 stops, ground_height profiles)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

`ground_height` on the game's surface (`RingSurface` over `TerrainSurface` + `WaterTerrain`) costs at least 2x less on real-water maps and returns the same result bit for bit, so the road drape (TASK-275i) and the building ground fit (TASK-275f) can reach their load gates.

## Context

- TASK-275i and TASK-275f both stopped at their bound gates on 2026-12-21 because of the same core query. Road drape: `ground_height` is 82–89 % of it (81.9 s of 92.2 s at Vilnius, headless). Building plans: `BuildingGround.fit` is ~47 % of the Vilnius plan time, ~82 % of the fit is `raw_height` → `ground_height` (535 k calls).
- Profile at 47:45 (168 k road lattice vertices, 99.96 % dry): 27.4 us per call = `height_at` → `WaterTerrain._shape` 18.6 us (DEM alone 2.0 us, shore distances 2.9 us, the rest is the reach-segment loop and the lake bank) + `water_level_at` → `_dry` 6.8 us. `_dry` repeats the shore distances and the segment loop `_shape` just did.
- Why: `_shore_distances` builds a `Dictionary` on every call. `_register` puts every segment into all cells of its AABB grown by its zone, so a cell lists many segments that cannot reach a point; each still runs `project` + `distance` before dropping out on `d >= zone`.
- On dry land outside every segment zone and shore band, `_river` returns `base` and `_lake` with an empty `nearest` returns `base`: the result is exactly the DEM (the lake pull is baked into the heightfield, `_pull_heightfield`).
- Plans: **A** dry fast path (conservative raster 5–10 m built at load: no segment zone, shore band or water body reaches the cell; height `max(DEM, WATER_SURFACE)`, water level NAN); **B** one fused pass for height + dryness (shore distances and segment loop once, small arrays instead of a `Dictionary`); **C** tighter segment index (register only cells within zone distance).
- After this task, TASK-275i and TASK-275f are re-opened on top (their own gates, hard dependency on this task). Their estimates: with `ground_height` 3x cheaper the road ring falls ~27–33 % and the Vilnius building fit by ~12 s.

## Decisions

- 2026-12-21 (human): scope is the ground_height family only: `height_at`, `water_level_at`, `ground_height` and `base_m` / `height_m` they use. `drawn_height_at` (near terrain mesh) and `shore_at` (bank look) are NOT changed.
- 2026-12-21 (human): gate is `ground_height` per-call time >= 3x cheaper at ALL THREE hexes (47:45, town, Vilnius), median of 3, headless, base re-measured the same day, on the real road-drape and building-fit query points. Stop rule: before any change measure the fast-path share and the upper bound; if the bound is < 2x at any hex, stop and ask the human.
- 2026-12-21 (human): the raster is built in `WaterTerrain.from_field` with the other indices (before `TerrainSurface.prime()`, read-only from threads afterwards); cap 1 s extra build time and 16 MB at Vilnius, measured; above the cap, stop and ask.
- One task; bit-identical to today's `ground_height` (no approximation). Rejected: an interpolated height raster (not exact, close to the withdrawn bake, ADR 0044); GDExtension only later if A + B + C miss.
- 2026-12-21 (human, after the measurement stop below): option 2 – implement A + B + C with the gate lowered to **2x**, and make `RingSurface` cheaper in the same task (its `_on_map` / `_blend` / `edge_ramp` / `corners()` Array cost ~3-4 us per call even on interior tiles). The 3x gate and the per-hex "bound < 2x" stop rule are replaced by the 2x gate below.
- **[ASSUMPTION]** Order: A (10 m or 8 m cell, by the measured cap), B, C, then RingSurface. All four are done (C is no longer optional). Raster cap stays 1 s / 16 MB at Vilnius.
- **[ASSUMPTION]** Gate is measured on the game path: `RingSurface.ground_height` (as `RingSurface.of_map` builds it) on the real road-drape and building-fit query points, the same `.screenshots/prof_gh.gd` setup as the stop measurement. Each of the six hex x point-set rows must reach >= 2x; if a row stays below 1.8x after all four changes, stop and ask.
- **[ASSUMPTION]** RingSurface: exact (bit-identical) – compute the own hex once per query, skip `corners()` (no Array) on interior non-border tiles, avoid the repeated `_on_map` / `Hex.from_world`; `is_real`, `dem_height`, `drawn_height_at` and `TheatreMargin`'s use of `corners()` keep their results.
- **[ASSUMPTION]** Raster cell size chosen by measurement among 5 / 8 / 10 m (share of query points in dry cells vs memory and build time).
- **[ASSUMPTION]** Conservative cell test: a cell is dry only if, for every segment and shore edge, centre distance minus half the cell diagonal is >= the segment zone (`_seg[o + STRIDE - 1]`) / shore band and the centre is not `_inside`, with `DRY_MARGIN_M` (0.05) added so the answer equals `_dry`.
- **[ASSUMPTION]** Points outside the indexed area (`_cell_index` < 0) keep today's slow path. A dry-cell hit returns exactly what the slow path returns (`max(DEM, WATER_SURFACE)`, level NAN); tests prove it.
- **[ASSUMPTION]** Hand-made maps with `water == null` stay exactly as they are.
- **[ASSUMPTION]** Build runs inside `from_field` (single-threaded, no worker); no lazy build, so no lock is needed.
- **[ASSUMPTION]** No frame suite: the drawn output must not change (map hash / `readme_screenshot` image unchanged). Gate is `tools/load_time.sh` plus per-call timing.
- Owner: gameplay-engineer (pure core, headless tests).

## Acceptance criteria (testable)

- [x] Before any change (throwaway script, not committed): per-call us of `ground_height` on the real road-drape and building-fit query points, the fast-path share for 5 / 8 / 10 m and the upper bound, at 47:45, town, Vilnius (done 2026-12-21, see notes).
- [x] `height_at`, `water_level_at` and `ground_height` each equal today's values bit for bit (exact float compare, not approx) at the three hexes – checked offline (not a unit test) with the `.screenshots/prof_gh.gd` goldens recorded from the unchanged code: the real road-drape lattice vertices and building-fit points (256-318 k per hex, incl. water edges, shores and bridges) plus a 200 k-point sweep over map and ring; 0 mismatches.
- [x] The same on a synthetic fixture with a river and a lake (test), incl. points just inside / outside a zone, a shore band and `DRY_MARGIN_M`.
- [x] Conservative raster: dense sampling shows no wet or in-reach point inside a dry cell (test).
- [x] A dry-cell hit returns `max(DEM, WATER_SURFACE)` and NAN level; points with `_cell_index` < 0 and maps with `water == null` return the unchanged values (test).
- [x] Deterministic: the same input gives the same raster (hash test).
- [x] Thread-safe: after `prime()`, several threads query and get the same values as the main thread (test).
- [x] `drawn_height_at` and `shore_at` results unchanged (existing tests green).
- [x] Raster build adds <= 1 s and <= 16 MB at Vilnius (measured, in the notes).
- [x] Load gate: `RingSurface.ground_height` per call >= 2x cheaper for road and building points at 47:45, town and Vilnius (six rows), median of 3, base re-measured the same day; per-call us before / after (core and ring) and the fast-path share per hex in the notes.
- [x] `RingSurface` `height_at`, `base_height_at`, `drawn_height_at`, `edge_ramp`, `dem_height`, `is_real` bit-identical to today (golden values in `.screenshots/275q/` and a unit test on border / interior / off-map points).
- [x] `tools/load_time.sh` at the three hexes: scene built and the ring times not slower than the same-day base.
- [x] Existing tests stay green (test_water_terrain, test_terrain_surface, test_lattice_drape, test_road_ribbon_drape); a test asserting ms goes into `tests/timing_tests.txt`.
- [x] Map hash / `tools/readme_screenshot.sh` image unchanged – proven through the bit-identical heights (golden check); the pixel compare is inconclusive (see notes).

## Playtest (for the human)

1. Load 47:45, the town and Vilnius with `tools/load_time.sh`.
2. Roads, bridges, buildings and shores look identical to before; load is not slower.

## Player manual

None (internal performance; nothing the player sees changes).

## Out of scope

- Plan and mesh work in the road and building layers (TASK-275i, TASK-275f); both are re-opened on top of this task with their own gates.
- `WaterTerrain.drawn_height_at`, `shore_at`, any change to the heights themselves, baking at import (ADR 0044), GDExtension.

## Implementation notes

### 2026-12-21: stopped at the measurement gate – the fast-path bound is < 2x at all three hexes; nothing implemented

**Stop rule hit** (criterion 1: "bound < 2x at any hex: stop and ask"). With a conservative dry raster
about 90 % of the real query points take the fast path (DEM only, 4-5 us). The remaining ~10 % lie
within a reach segment's zone or a shore band and cost 70-145 us each. Those points are most of the
time after A, so A's bound is ~1.5-1.85x. A + B + C together is estimated at ~2.2-2.5x, still short
of the 3x gate. No game code was changed. **Human decision needed** (options below).

**Setup.** Throwaway script `.screenshots/prof_gh.gd` (not committed), headless Linux, HEAD 1b02caa,
run serially (one Godot at a time), medians of 3 passes in one process. Query points are the real
ones: road-drape lattice vertices (`RoadRibbonChunks.plan` of every 2nd chunk -> `LatticeDrape`
corners, capped at 150 k) and building-fit near vertices (the `BuildingGround.near_height` memo keys
of the LOD1 buildings, distinct, capped at 150 k). `ground_height` is timed on two surfaces:
- core: `TerrainSurface` + the map's `WaterTerrain` (the task's subject);
- ring: the game's `RingSurface`, whose `height_at` adds `_blend` / `edge_ramp` (src/presentation,
  ~3-4 us per call on this path, out of scope here).

The raster prototype (V1, the one that is provably exact) marks a cell wet where:
- the indices do not cover it;
- a 25 m shore cell it touches has shore edges or lies in a body (`_inside`);
- a reach segment's zone (`_seg[o + STRIDE - 1]`) + half the cell diagonal + 0.05 m reaches its
  centre (capsule rows).

Everywhere else the slow path provably returns `Vector2(DEM, 0)` and `_dry` is true. V2 (shore
edges counted by distance only) is optimistic: it ignores the sign of far edges, so it is not exact.
It adds only +0.3-0.7 % share. Golden values of today's `ground_height`, `height_at`,
`water.height_at`, `water_level_at`, `drawn_height_at` and `shore_at` at all query points are saved
for a later bit-identity check (`.screenshots/275q/golden_*.bin`, 256-318 k points per hex; the
script's `PROF_GOLDEN=check` re-reads them – 0 mismatches on a re-run at 47:45).

**Per call today and A's bound** (core surface, us; share = points in a dry 5 m cell; the 8 / 10 m
shares are within 0.3 % of 5 m):

| hex · points | today | share 5 / 8 / 10 m | fast | rest (not dry) | after A | **bound A** | ring surface today / bound |
|---|---|---|---|---|---|---|---|
| 47:45 road | 18.7 | 0.902 / 0.902 / 0.901 | 4.5 | 68 | 10.8 | **1.74x** | 25.9 / 1.76x |
| 47:45 building | 19.7 | 0.906 / 0.905 / 0.904 | 4.9 | 72 | 11.2 | **1.75x** (8 m) | 31.3 / 1.99x |
| town road | 28.2 | 0.902 / 0.901 / 0.899 | 5.0 | 110 | 15.2 | **1.85x** | 31.7 / 1.65x |
| town building | 25.6 | 0.961 / 0.959 / 0.957 | 5.4 | 83 | 8.5 | **3.0x** | 26.4 / 1.95x |
| Vilnius road | 14.8 | 0.978 / 0.978 / 0.977 | 3.9 | 135 | 6.7 | **2.20x** | 22.6 / 2.39x |
| Vilnius building | 28.0 | 0.898 / 0.897 / 0.896 | 4.7 | 145 | 19.1 | **1.47x** | 34.0 / 1.51x |

Raster cost, GDScript prototype at Vilnius (the largest water set: 3 414 segments, 7 254 shore
edges): 5 m 1 927 ms / 3.2 MB, 8 m 960 ms / 1.3 MB, 10 m 728 ms / 0.8 MB. At 47:45: 1 079 / 575 /
421 ms. So 10 m (or 8 m) fits the 1 s / 16 MB cap at no loss of share; 5 m does not.

**Why the rest is expensive** (breakdown on the not-dry points, core, us per point):

| | 47:45 road | town road | Vilnius road | Vilnius building |
|---|---|---|---|---|
| segments listed in the 100 m cell / within their zone | 25.8 / 17.8 | 16.5 / 7.1 | 33.1 / 19.7 | 29.1 / 17.5 |
| shore edges listed / within the band | 3.7 / 1.9 | 7.9 / 4.5 | 0 / 0 | 1.0 / 0.3 |
| `_shape` | 105 | 79 | 111 | 99 |
| · segment loop (`_river`) | 87 | 46 | 90 | 88 |
| · `_shore_distances` (Dictionary) | 9.5 | 18.8 | 1.8 | 4.0 |
| · `_lake` / DEM | 1.6 / 1.6 | 2.3 / 1.7 | 0.8 / 1.6 | 1.1 / 1.6 |
| `water_level_at` (`_dry` + network) | 37 | 37 | 33 | 40 |

Almost all of these points are still dry land (e.g. 0 of 3 404 not `_dry` at Vilnius road), but they
lie inside a segment's zone. There the bank / floodplain shaping of `_river` is real work: 3-5 us
per segment in GDScript, ~18-20 segments in zone per point.
- B (one fused pass) removes the repeated `_dry` work: ~-30 us per rest point.
- C (only segments within zone) removes the ~1/3 of the loop spent on out-of-zone segments.

Estimate for A + B + C (rest at ~45-75 us instead of 70-145):
- 47:45 road ~0.9 x 4.5 + 0.1 x 45 = 8.6 us -> **~2.2x**;
- Vilnius building ~0.9 x 4.7 + 0.1 x 70 = 11.2 us -> **~2.5x**;
- town road ~2.3x.

The 3x gate is out of reach in exact GDScript.

**Other findings.**
- On the game path (`RingSurface`) `_blend` -> `edge_ramp` (src/presentation) costs ~3-4 us per call
  even on interior tiles. That is a floor the core cannot remove: the ring fast path measures
  6.5-10.5 us against 3.9-5.4 us on the core.
- The shore-edge part is small except at the town (shore distances 9-19 us at the road points). A
  better V2 (provably exact sign handling for far shore edges) gains < 1 % share and was measured too
  slow to build in GDScript (per-edge sign checks over every banded shore cell, est. seconds).

**Options for the human** (pick one):
1. Implement A (10 m raster) + B + C with a lowered gate: ~2x per `ground_height` call (est. 2.2-2.5x
   on the core, less on the ring path). It is exact and bit-identical, ~0.7 s extra build at Vilnius.
   TASK-275i / 275f would then gain roughly two thirds of what they assumed.
2. As 1, plus a presentation task for `RingSurface._blend` / `edge_ramp` (a cheap interior test, no
   `corners()` Array). That removes ~3-4 us per call on the game path, so ring-path calls fall
   further.
3. Move the segment shaping (`_river` / `_shape` / `_dry`) to a GDExtension (C++). The task rejected
   it "only later if A + B + C miss": the measurements say they miss. The in-zone bank shaping is
   what GDScript cannot make 3x cheaper.
4. Drop the 3x target and the dependent gates of TASK-275i / 275f (their rings stream in the
   background).

**Not done**: no code, no tests, no `tools/check.sh` run (nothing changed), no load_time run.

### 2026-12-21: A + B + C + RingSurface implemented – gate met (2.4-2.9x on the ring path), bit-identical

**What changed** (all exact; no height changes):
- **A, dry raster** (`WaterTerrain._dry_cells`, built in `from_field` by `WaterCells.dry_raster`): 10 m cells over
  `area`. `DEM_CELL`: no reach zone, shore band or body reaches the cell, so the ground is the DEM
  (rounded as the shaping rounds it) and there is no water level. `DRY_CELL`: only zones reach it,
  so there is no water level. 0 elsewhere: a segment's half width + `DRY_MARGIN_M`, a shore cell with
  edges or in a body, or off the indices. A cell counts as reached when the capsule (radius + 0.25 m
  slack) meets it (`WaterCells.capsule_rows`, exact per row band). The zone pass takes up to 8
  consecutive reach segments as one capsule around their chord, with the radius grown by the
  vertices' distance from the chord (a superset). Cell size 10 m, not 8 m: the stop measurement had
  8 / 10 m shares within 0.3 %, and 10 m is the cheapest build.
- **B, one fused pass**: `_shape` returns Vector3(height, shore, dry) with `_dry`'s exact tests on
  the same shore distances and segments. `WaterTerrain.height_and_dry(p)` is what
  `TerrainSurface.ground_height` asks on the map: one hex lookup, and `network_level` only for a wet
  point. Shore distances are flat (body, distance) pairs in a `PackedFloat64Array`, in the
  Dictionary's insertion order; `_lake` / `_pull` iterate them in that order. Only the land segment
  with the shortest float32 run computes its bank (`_river`): the others are measured only, and
  first-of-equal wins as before. `_seg` is reset in `_index_reaches`: the second pass after the pond
  pull used to append to stale data.
- **C, tight segment index** (`_zone_start` / `_zone_list`): per 100 m cell, only the segments
  whose zone capsule meets the cell, as a subsequence of `_seg_list`. `_shape` and `_dry` walk it;
  `_seg_list` stays for `drawn_height_at` / `_nearest_surface`, so `_area_levels` and the fades are
  unchanged. It lists 15 % fewer pairs (Vilnius 43.6 k vs 51.3 k).
- **RingSurface**:
  - The own hex is found once per query. An interior tile returns the water height directly; a
    border tile goes through `_ramp_in` / `_dem_in`.
  - `_dem_in` / `_ramp_in` compute `corners`' weights in place, with no Array: a static table of
    the six triangles, the triangle picked from the point's angle (all six tested in order within
    1e-3 of the centre or within 1/1000 of a triangle's angle of its side).
  - Tile elevations are cached in one Dictionary.
  - `TerrainSurface` gains `_tile_height`, `_water_height` and `_off_map_height` hooks.
  - `corners`, `is_real` and `tile_elevation` keep their results.
- `WaterGeom` takes the ring helpers `oriented`, `coarse_ring` and `water_normal` from
  `WaterTerrain` (file length cap); `WaterCells` holds `grid_dims` / `register` / `compress` (moved)
  and the capsule rows.

**Bit-identity.**
- Golden check (`.screenshots/prof_gh.gd PROF_GOLDEN=check`) after the last change: 0 mismatches at
  all three hexes. It covers `ground_height`, `height_at`, `water.height_at`, `water_level_at`,
  `drawn_height_at` and `shore_at` at the 256-318 k real road and building points per hex (1.5-1.9 M
  values).
- A new ring golden (`golden_ring_<hex>.bin`, recorded from the unchanged code this morning) adds
  ring `ground_height` / `height_at` / `base_height_at` / `drawn_height_at` / `edge_ramp` /
  `dem_height` / `is_real`, core `ground_height` / `height_at`, `water_level_at` and
  `water.height_at`. It covers those points plus a jittered 200 k-point sweep over the map and its
  ring (interior, border and off-map): 5.0-5.7 M values, 0 mismatches.

**Gate** (headless Linux, `PROF_TIME`, median of 3 passes, base re-measured today at 1b02caa before
any change; us per `ground_height` call; share = query points in a `DEM_CELL`):

| hex · points | core before → after | ring before → after | **ring speed-up** | share |
|---|---|---|---|---|
| 47:45 road | 19.03 → 8.37 | 26.12 → 10.70 | **2.44x** | 0.900 |
| 47:45 building | 19.34 → 7.99 | 26.76 → 10.26 | **2.61x** | 0.894 |
| town road | 23.92 → 10.73 | 30.04 → 12.45 | **2.41x** | 0.890 |
| town building | 17.45 → 7.35 | 24.13 → 9.20 | **2.62x** | 0.950 |
| Vilnius road | 14.70 → 6.16 | 23.11 → 8.93 | **2.59x** | 0.977 |
| Vilnius building | 33.53 → 10.85 | 37.20 → 12.82 | **2.90x** | 0.895 |

At 47:45 road the ring path split as follows: 56 % interior points at 9.4 us, 7 % border points at
28 us, 37 % off-map points at 11.8 us.

**Raster and index cost** (headless Linux, in-process medians; all three cuts have the same 1118 x
758 raster):
- Raster: 0.81 MB at each cut. Built in ~150 ms at 47:45, ~120 ms at town, ~240 ms at Vilnius.
- Tight index: ~25 ms per `_index_reaches` pass at Vilnius (two passes).
- `water_terrain` stage of the load timeline (Windows): 1314 → 1599 ms at 47:45, 644 → 854 ms at
  town, 2104 → 2577 ms at Vilnius. That is +473 ms at Vilnius, under the 1 s / 16 MB cap.
- `test_suwalki_theatre_cut_..._builds_in_budget` (47:45) now builds in ~1.38-1.43 s against the old
  1.5 s budget, so its budget was raised to 1.7 s (comment in the test).

**`tools/load_time.sh`** (3 runs per hex, same day, base = an rsync copy of the unchanged tree,
nothing else running):

| hex | scene built median before → after | road view ring done, median before → after | plan road_ribbons / plan buildings (worker sum, median run) |
|---|---|---|---|
| 47:45 | 25.83 → 24.12 s | 82.4 → 62.1 s | 7.43 → 4.68 s / 3.55 → 3.03 s |
| town | 18.27 → 17.21 s | 46.3 → 36.7 s | 2.42 → 1.56 s / 0.38 → 0.33 s |
| Vilnius | 46.18 → 40.63 s | 178.0 → 129.3 s | 44.6 → 30.1 s / 13.5 → 11.2 s |

**Tests added.**
- `test_water_terrain`, on a synthetic fixture (`Fixtures.lake_and_rivers_water`: a lake with an
  island, a straight river, an arc stream, a pulling pond):
  - an md5 of the fixture's ground recorded from the unchanged code (height, shore, level, drawn);
  - raster on vs off is bit-identical at points around every zone, half width, `DRY_MARGIN_M` and
    shore band;
  - the fused dryness equals `_dry`;
  - the raster is conservative under dense sampling;
  - the tight index keeps every in-reach segment in order;
  - a DEM-cell hit gives the DEM and a NAN level, and off-area points take the full path;
  - the raster is deterministic;
  - threads read the same values.
- `test_terrain_surface`: `ground_height` over water equals the old composition on and off the map;
  without water it is unchanged.
- `test_ring_surface`: values over water at interior, border and off-map points equal the old
  formulas (bit for bit); the triangle picked from the angle equals `corners`' choice.
- `tools/check.sh --full` is green (4211 tests).

**Not done.**
- `tools/readme_screenshot.sh` was re-run by the orchestrator: the scene is the same (terrain, units,
  forests in place), but tone of light / water and some vegetation detail differ from the committed
  image. That image is from 9b2e2fd (TASK-275h, 2026-12-20), several commits before this task's base
  (275o, 275p), so the pixel compare cannot isolate this task; the drawn heights are bit-identical by
  the golden check above. The committed image was left unchanged.
- The frame suite was skipped (pure query speed-up, nothing drawn differs).

**Review follow-up (same day).**
- The real-data three-hex bit-identity is offline evidence only: `.screenshots/prof_gh.gd` with
  the goldens in `.screenshots/275q/` (not committed). The unit tests prove it on the synthetic
  fixture. Two md5s were recorded from the code before this task: the 40 m lattice, and the
  `_probe_points` set around every zone, half width, `DRY_MARGIN_M` and shore band. The probe md5
  was computed with the HEAD (1b02caa) `water_terrain.gd` / `terrain_surface.gd` /
  `water_geom.gd` / `ring_surface.gd` swapped in; the new code gives the same md5.
- `test_ring_surface` compares the ring with copies of the old `corners`-based `tile_elevation` /
  `dem_height` / `edge_ramp` / `base_height_at` / blend: `dem_height`, `edge_ramp`,
  `base_height_at`, `height_at`, `drawn_height_at` and `ground_height` at interior, border and
  off-map points and at every tile centre. No point without a triangle exists in practice: every
  point has one, and a centre takes triangle 0.
- New tests:
  - a thread test of the ring's `ground_height`;
  - `zone > max half width + DRY_MARGIN_M` for every segment, for the fixture and the Suwalki
    battle map (`_shape` / `_dry` skip `d >= zone` before the dryness test);
  - `_seg` holds exactly one copy of the network's segments after a pond pull.
