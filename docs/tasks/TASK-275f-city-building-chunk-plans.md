# TASK-275f: Terrain load time (6/n) – cheaper building chunk plans in cities

- **Status**: done
- **Layers**: presentation (`BuildingMeshes` plan_tile / plan_far / mesh_of / silhouette_of, `BuildingField` layers `buildings` / `buildings_far`, `BuildingMass`, `BuildingMask`, `BuildingFacadeLayout`, `BuildingExtras`)
- **Depends on**: TASK-275q (a cheaper exact `ground_height`; ~82 % of the ground fit is that query, see the 2026-12-21 notes), TASK-275a (done); soft: TASK-275n (done; its numbers are the base)
- **Sections**: ARCHITECTURE "Chunked world"; Implementation notes of TASK-195a, TASK-275a, TASK-275e (table with the `buildings` stage), TASK-275n (ring fill); ADR 0044 appendix (the LOD1 spike)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The LOD1 and far building tiles of a city cut (Vilnius) cost far less worker time to plan, so the building ring fills sooner after the first frame. The buildings stay bit-identical.

## Context

- This task was written before TASK-275n. Then the plan time sat inside `chunk_prebuild` before the first frame (history: Vilnius `plan buildings` 42.2 s + `plan buildings_far` 4.7 s summed worker time, 47:45 7.5 + 1.8 s, town 3.6 + 1.6 s, TASK-275a table).
- Since TASK-275n only the start view's buildings are built behind the loading screen; the rest is planned after the first frame (the ring fill). Moved worker plan time: buildings ~4 s (47:45) and ~27 s (Vilnius). Ring fill with a still camera (`Chunk rings:` line): 13.4 s (47:45), 8.4 s (town), 25.9 s (Vilnius). Now the plan time shows as ring fill and as frame-time pressure while the player pans, not as loading time.
- ADR 0044 spike: one LOD1 tile plan is ~270-330 ms for 278 buildings (9 804 vertices). A bake was rejected (ADR 0044 withdrawn), so the runtime plan has to get cheaper.
- Out of scope here: the main-thread `map_build/buildings` field setup (~3 s at Vilnius, 0.9-1.2 s elsewhere).
- Ideas to measure first (not promises): per-building work repeated per part (fit to the ground, facade layout, street lookup, style colours); temporary arrays / dictionaries per building; the mask and silhouette work done twice; part-count overhead; caches shared between `plan_tile`, `plan_far` and the mask. Shared roof / wall templates only if they yield identical vertices.

## Decisions (human, 2026-12-20)

- Metric: summed worker plan time of `plan buildings` + `plan buildings_far` at Vilnius 64:17 drops by >= 50 % against the base re-measured at task start (about 27 s -> <= 13.5 s; the exact limit is half of the re-measured base), median of 3 on RX 580 / i5-2500K. Ring fill after loading (still camera, `Chunk rings:` line) is a supporting number in the notes and must not get slower.
- Fidelity: bit-identical output: the same meshes / arrays per tile as today (hash test per tile and plan stage), deterministic with the pool at 1 and 4 threads and in any build order. No coarser far LOD, no approximate shared templates.
- Scope: the worker plan only. Not the main-thread field setup.
- Hexes: the gate is Vilnius only; Suwalki 47:45 and Suwalki town must not get slower (plan time and "scene built").
- **[ASSUMPTION]** Model opus (tricky algorithm, determinism).
- **[ASSUMPTION]** Measure first: a per-stage profile of one LOD1 tile plan (footprint, roof, walls, facade, mask, silhouette, colours, array assembly) and an upper bound with a throwaway switch (not committed) that skips the stage. A stage is changed only if its bound justifies it; the gate is >= 70 % of the summed bound.
- **[ASSUMPTION]** Planners stay free of node / scene tree / `RenderingServer` access (tested off the main thread); no shared cache without a lock.
- **[ASSUMPTION]** The start view is still complete on the first frame.
- **[ASSUMPTION]** Pure presentation layer; no data, GDD or manual change.

## Expected saving

Vilnius: ~27 s -> <= 13.5 s summed worker plan time (-50 %), ring fill 25.9 s -> shorter by about the same share of the plan part. 47:45 and town: no slower.

## Acceptance criteria (testable)

- [ ] Before any change: base re-measured (3 runs, median) for `plan buildings` + `plan buildings_far` at all three hexes, a per-stage profile of one LOD1 tile plan, and a throwaway-switch upper bound at Vilnius. If the bound is < half of the 50 % target (< 25 % of the base), stop and ask the human.
- [ ] Every changed stage's output (arrays of `plan_tile`, `plan_far`, the mask, the silhouette) is hash-equal to before per tile on a fixture set and on real tiles of 47:45 and Vilnius (test).
- [ ] Deterministic: the same hashes with the pool at 1 and at 4 threads and in forward / reverse build order (test).
- [ ] No node, scene tree or `RenderingServer` access in any changed planner function (test calls them off the main thread).
- [ ] The existing building tests (tile ownership, parts, mask, LOD hand-over) stay green; no new tile, part or cache-size behaviour visible to `BuildingField` callers.
- [ ] The start view is still complete at 0 ms after the first frame at all three hexes; "scene built" at 47:45 and the town is not slower (median of 3).
- [ ] Load gate: summed `plan buildings` + `plan buildings_far` at Vilnius <= 50 % of the re-measured base (median of 3, RX 580 / i5-2500K) and >= 70 % of the measured bound is reached; 47:45 and town plan time not above their base; per-stage before / after and the ring fill (`Chunk rings:` line, Vilnius not slower) in the notes.
- [ ] Nothing drawn changes: `tools/readme_screenshot.sh` image unchanged (or a map hash equal to before).

## Playtest (for the human)

1. Run `tools/load_time.sh` at Vilnius 64:17; read the `Load timeline:` line and the plan times of `buildings` / `buildings_far`.
2. Expect about half the summed plan time of the base; the same for 47:45 and the town or less.
3. Look at the city: buildings, roofs, walls, windows and the vegetation gaps around them are identical to before.
4. Fly around while the ring fills: no holes, no longer fade-in of far buildings than before.

## Player manual

None (load time only).

## Frame suite

Not run: nothing the battle scene draws changes (the output is bit-identical), so the frame suite and `--record` are skipped. The hash tests and the unchanged readme image prove it.

## Out of scope

- The main-thread `map_build/buildings` field setup (maybe a later task).
- A coarser far LOD, approximate shared templates or any other look change.
- More worker threads, pool priority and ring order (TASK-275m / 275n).
- Road, terrain and vegetation plans (TASK-275i, 275g, 275o).

## Implementation notes

### 2026-12-22: re-opened after TASK-275q – three bit-identical savings, the load gate still missed (-18.6 % of -50 %); human decision needed

**Result.** Vilnius summed `plan buildings` + `plan buildings_far` **32 532 -> 26 482 ms (-18.6 %)**
against a gate of <= 16 266 ms (-50 %); 6.05 s of the bound's 18.94 s (**32 %**, gate: >= 70 %). Every
plan, mask tile and colour is bit-identical (hashes below); 47:45, the town and Vilnius are faster
in plan time, ring fill and "scene built". The gate is missed, so the status stays `in progress`.

**Why the gate is out of reach.** Bound A (every stage but the ground fit skipped, the switch of the
2026-12-21 notes, re-run today) leaves **13 593 ms**: the fit alone is ~12.3 s of the 16.3 s budget
(+ ~1.3 s of far lattice heights), so meeting the gate needs the other 18.9 s of LOD1 mass / arrays /
colours / mask / silhouette work cut by **~86 %** with the fit untouched. The fit itself has a hard
floor in this layer: 535 k `raw_height` calls at ~20 us (headless), 472 k of them distinct over the
whole cut, so even a perfect cut-wide cache and no memo overhead leave ~78 % of it (TASK-275q made
`raw_height` 33 -> 20 us; the fit is still 14.4 s headless at Vilnius). `BuildingMass.build` (LOD1,
7.6 s headless) is already hand-inlined geometry code; a bit-identical -86 % of it in GDScript is
not plausible. Options below.

**Measurement setup.** `SCREENSHOT_ROAD_RING=70000 tools/load_time.sh --runs=3` (all three hexes;
bound A: Vilnius only) on the Windows Godot (RX 580, i5-2500K), camera still, nothing else on the
CPU; the mirror copies of the changed files were `cmp`-checked against the working tree after each
batch (`MIRROR_OK`). Logs: `.screenshots/load_time/275f_{base2,bound_a2,after,after_4745b}` (+ `.txt`).

**Base re-measured (HEAD 16b96af, median of 3)** and **after (median of 3)**:

| hex | plan sum base (runs) | **base** | plan sum after (runs) | **after** | change | ring fill base -> after ms | scene built base -> after s |
|---|---|---|---|---|---|---|---|
| 47:45 | 7 882 / 7 905 / 7 795 | **7 882** | 6 829 / 6 826 / 6 861 (¹) | **6 829** | -13.4 % | 9 613 -> 9 012 | 23.65 -> 23.30 (¹) |
| town | 4 731 / 4 738 / 4 736 | **4 736** | 4 241 / 4 242 / 4 252 | **4 242** | -10.4 % | 7 509 -> 7 214 | 16.90 -> 16.84 |
| Vilnius 64:17 | 32 532 / 32 342 / 32 607 | **32 532** | 26 495 / 26 282 / 26 482 | **26 482** | **-18.6 %** | 20 552 -> 17 658 | 37.22 -> 36.16 |

LOD1 / far at Vilnius: 28 498 / 4 034 -> 22 496 / 3 963 ms. (¹) A second batch of 3 at 47:45; the
first one (6 875 / 7 267 / 6 927 ms, scene built 23.74 / 26.33 / 23.69 s, ring fill 9 302 ms) had one
disturbed run (26.3 s) and a median 0.09 s above the base, inside the run-to-run spread; the
repeat is 23.26-23.38 s, all below the base.

**Bound A at Vilnius (throwaway switch, `.screenshots/275f/bound_a_*.gd`, not committed; restored,
git clean):** 13 595 / 13 561 / 13 593 -> **13 593 ms** (saving 18.94 s, 58 % of the base: the stop
rule's 25 % line is not hit), ring fill 13 554 ms, scene built 34.95 s. Gate limit 16 266 ms: reachable
at the bound only with ~86 % of everything but the fit removed (see above).

**Per-stage profile today (headless Linux, serial, cold, `.screenshots/prof_buildings.gd`; Vilnius
138 LOD1 tiles / 27 615 buildings):**

| stage | base ms | after ms |
|---|---|---|
| fit (`BuildingGround.fit`) | 14 434 (TASK-275q: was 22 148) | part memo, see below |
| mass (`BuildingMass.build`, LOD1) | 7 564 | unchanged |
| add_surface / colours / vertex data / merge | 1 809 / 1 051 / 391 / 264 | colours shared with the silhouettes |
| LOD1 plan parts (all of the above) | 26 076 | 25 081 |
| mask FAR raster (`assemble` -> `ensure_buildings`, cold) | 13 261 (assemble) | 6 607 (assemble) |
| far plan parts (silhouettes) | 3 072 | 2 217 |
| **total** | **42 459** | **33 955 (-20 %)** |

Mask alone (`.screenshots/275f/mask_hash.gd`, every FAR tile any LOD1 building touches + NEAR tiles
of the first 12 LOD1 tiles): Vilnius FAR 1 215 tiles 12 961 -> 6 710 ms, NEAR 112 tiles 3 509 -> 1 468
ms; 47:45 FAR 777 tiles 4 957 -> 3 084 ms, NEAR 116 tiles 3 152 -> 2 351 ms. 47:45 plans: LOD1
9 001 + 2 898 ms, far 990 + 20 ms after.

**What changed (presentation only):**
- `BuildingMask._polygon_rows`: each edge is tested only on the rows its capsule can reach (its z
  span + reach + ROW_SLACK_M = 1 cm, a superset: the exact tests decide as before) instead of every
  edge on every row of the footprint; the crossings are gathered per row and sorted as before.
  `raster` merges each row's spans (grown by the dilation, clipped, sorted by one packed key) before
  painting, instead of painting every edge's span (x3 rows at FAR): the paint is an OR, so the union
  paints the same bits. Biggest share of the saving (the FAR mask is half of the old `assemble`).
- `BuildingMeshes`: the style colours of a building are resolved once (`_style_pair`, under a mutex)
  and shared by its LOD1, LOD0 and silhouette plans; the silhouette's flat colours are the same RGB
  with alpha 1, exactly what `BuildingStyle.vertex_colours(..., flat_only)` returned.
- `BuildingGround.fit(i, memo)` / `BuildingMeshes.mesh_of(..., memo)`: one near-vertex height memo
  for the buildings of a plan part (lock-free: the memo is the job's own; a vertex height does not
  depend on who asks). Its share is within run noise (headless LOD1 plan parts 26 076 -> 26 110 ms
  with the memo alone); kept because the game numbers above were measured with it. A cut-wide shared
  cache would save at most ~12 % of the `raw_height` calls (472 k of 535 k distinct) for a lock on
  every lookup and ~50 MB; not done.
- No change to tiles, parts, cache sizes, ring order or what is drawn.

**Bit-identity / determinism:**
- Per-tile md5 of every LOD1 / far plan (parts + assembled mesh arrays) equals the 2026-12-21
  reference `.screenshots/275f/base_{47_45,64_17}.lod{1,2}` at 47:45 and Vilnius (138 + 35 and
  111 + 34 tiles), before and after the change. How: `PROF_HEX=64:17 PROF_HASH_OUT=<f> godot
  --headless -s .screenshots/prof_buildings.gd`, then `cmp <f>.lod1 .screenshots/275f/base_64_17.lod1`.
- Per-tile md5 of every mask tile (FAR: all 1 215 / 777, NEAR: 112 / 116) equals the reference taken
  before the change, `.screenshots/275f/mask_base_{47_45,64_17}.txt` (`PROF_MASK_OUT=<f>
  godot --headless -s .screenshots/275f/mask_hash.gd`, then `cmp`).
- Tests: `test_building_mask.gd::test_the_raster_equals_the_every_edge_every_row_reference` (the old
  algorithm kept in the test as the reference; synthetic shapes incl. a courtyard, near-horizontal
  edges, a 40-gon, buildings across tile borders and points, plus two village tiles, both levels; a
  mutation of ROW_SLACK_M to -0.6 m fails it);
  `test_building_field.gd::test_plans_are_the_same_in_any_order_and_on_any_thread` (LOD1 parts + a
  far part, cold, in order on the main thread = reverse order on one worker thread = 4 worker
  threads); `test_building_field.gd::test_shared_fit_memos_and_style_colours_change_nothing`.
- Nothing drawn changes, so no frame suite and no README shot (the plan / mask hashes are equal).

**Options for the human** (the gate cannot be met in this task's layers):
1. Accept the -18.6 % (6 s less worker time at Vilnius, ring fill -2.9 s) and close the task with a
   relaxed gate.
2. Further cuts of the fit belong in core (`raw_height` -> `WaterTerrain.drawn_height_at`, still
   ~20 us a vertex after TASK-275q: ~10 s of the 26.5 s); a core task (gameplay-engineer) for a
   cheaper drawn height or a batched per-block query would be the only way to a -50 % here.
3. Keep the task open for a LOD1 mass rewrite (`BuildingMass.build`, 7.6 s headless): a large
   bit-identical refactor for at most ~-3 s in the game.

### 2026-12-21: stopped at the measurement gate – the load gate is out of reach even at the upper bound; nothing implemented

**Why stopped.** Half of the plan time is the ground fit (`BuildingGround.fit`), and ~82 % of the fit
is `TerrainNear.raw_height` → `RingSurface.drawn_height_at` → `WaterTerrain` (src/core), i.e. the same
exact `ground_height` cost that stopped TASK-275i. With **every other stage skipped** (throwaway
bound A: no mass, no arrays, no colours, no mask, no silhouettes – only the fit and the far tiles'
lattice heights left) Vilnius still sums **20.7 s**, above the gate's limit of **19.6 s** (50 % of
today's base 39.2 s). So the -50 % gate cannot be met in this task's layers, whatever is optimised;
an optimistic estimate of what is achievable bit-identically is ~-9.5 s (~24 %), also below the
25 % line of the stop rule. The literal stop rule ("bound < 25 % of the base") is not hit (bound A
is 47 %), but the gate is provably unreachable, so implementing could only end in a failed gate:
**human decision needed** (options below). No game code changed (only the measurement line below).

**Measurement setup.** `SCREENSHOT_ROAD_RING=70000 tools/load_time.sh --runs=3` (base; the bound runs
`40000`, Vilnius only) on the Windows Godot (RX 580, i5-2500K), HEAD cf18af5, camera still. New
measurement output (kept, uncommitted): the `Chunk rings:` line (`MapView._watch_rings`) now also
prints the summed worker plan time of `buildings` and `buildings_far` over the whole ring (start
view + ring fill, `ChunkManager.stats()` when the rings are complete) – the task's metric; before,
only the prebuild part was printed. Each bound run's mirror copy of the switched files was checked
with `cmp` against the working tree (`MIRROR_OK` in the `.txt` summaries); the files were restored
afterwards (git clean). Logs: `.screenshots/load_time/275f_{base,bound_a,bound_m,bound_f}` (+ `.txt`).

**Base (today, median of 3)** – `plan buildings` + `plan buildings_far` (ms), ring fill (`Chunk
rings:`), "scene built":

| hex | plan sum (runs) | **median** | of which LOD1 / far | ring fill ms | scene built s |
|---|---|---|---|---|---|
| 47:45 | 8 943 / 8 863 / 9 010 | **8 943** | 7 113 / 1 830 | 12 187 | 25.72 |
| town | 5 124 / 5 189 / 5 167 | **5 167** | 3 583 / 1 584 | 8 401 | 18.22 |
| Vilnius 64:17 | 39 159 / 39 417 / 38 884 | **39 159** | 35 114 / 4 045 | 25 993 | 46.32 |

Gate limit at Vilnius: <= 19 580 ms. (The 275n "~27 s" was the ring part only; the summed total
over the whole ring, start view included, is the measurable number.)

**Upper bounds at Vilnius (throwaway switches, not committed; median of 3):**

| switch | plan sum (runs) | **median** | saving | ring fill ms | scene built s |
|---|---|---|---|---|---|
| A: everything but the fit skipped (`mesh_of` returns empty arrays right after `ground.fit`, `silhouette_of` after its lattice heights, `assemble` skips `ensure_buildings`) | 20 714 / 20 463 / 21 010 | **20 714** | -18.4 s (47 %) | 19 235 | 44.19 |
| M: mask only skipped (`assemble` without `ensure_buildings`) | 31 110 / 31 767 / 31 662 | **31 662** | -7.5 s (19 %) | 22 569 | 45.23 |
| F: fit only skipped (constant fit in `mesh_of`) | 20 873 / 21 060 / 20 593 | **20 873** | -18.3 s (47 %) | 19 347 | 45.09 |

So in the game at Vilnius: fit ~18.3 s, FAR mask raster ~7.5 s, the rest of LOD1 (mass, arrays,
colours, merge, ArrayMesh) ~8.1 s, the far silhouettes ~2.8 s above their lattice-height floor
(~1.3 s). Bound A + F do not add up to more than the base because the fit is in both.

**Per-stage profile** (headless Linux, serial, every LOD1 tile of the cut planned cold as the layer
does: `plan_tile` parts + `assemble`; one-off script `.screenshots/prof_buildings.gd`, not
committed; the mesh_of stages replicated with timers, ms):

| stage | 47:45 (111 tiles, 12 358 buildings) | Vilnius (138 tiles, 27 615 buildings) |
|---|---|---|
| fit (`BuildingGround.fit`) | 6 694 | 22 148 |
| mass (`BuildingMass.build`, LOD1) | 2 922 | 7 679 |
| · rings decode / clean / min_rect / decompose | 111 / 179 / 305 / 247 | 258 / 479 / 755 / 955 |
| add_surface (walls, roof, details) | 749 | 1 826 |
| colours (`BuildingStyle.vertex_colours`) | 479 | 1 077 |
| vertex data (anchor lattice height) | 172 | 390 |
| merge + to_mesh_arrays | 116 | 263 |
| mask (`ensure_buildings`, FAR level, cold) | 4 953 | 12 977 |
| LOD1 total (plan parts + assemble) | 11 258 + 5 031 | 33 972 + 13 281 |
| far total (plan parts + assemble) | 1 379 + 20 | 3 089 + 50 |

(In the game the mask share is lower than cold-headless: the GPU window rasterises some FAR tiles
first on its own workers.) The ADR 0044 spike's ~1 ms per LOD1 building matches (Vilnius
1.7 ms with the cold mask).

**The fit in detail** (Vilnius, headless): 535 412 `raw_height` calls (near-terrain vertices, memo
per building), 472 148 distinct over the whole cut (a cut-wide shared cache would save 11.8 %);
one `raw_height` = 33 us (`RingSurface.drawn_height_at` → `WaterTerrain.drawn_height_at`, core) =
~82 % of the fit; `footprint_points` 0.6 s, lattice heights 1.2 s (224 k calls), memo / interpolation
~2 s. At 47:45: 16 us per `raw_height`, 235 858 calls, 207 615 distinct.

**Achievable estimate in this task's layers** (optimistic, bit-identical): fit -3 s (shared vertex
cache + less memo overhead), mask raster -3 s (~-40 %), LOD1 mass / arrays -2.7 s (~-30 %), far
-0.8 s = **~-9.5 s (~24 %)** → ~29.7 s against the 19.6 s limit. Even bound A (all of it free)
leaves 20.7 s.

**Options for the human** (not done; pick one):
1. The core task proposed in TASK-275i (gameplay-engineer, `src/core/water_terrain.gd` /
   `terrain_surface.gd`): one exact ground-height pass (shore distances and reach segments once
   for `_shape` and `_dry`) and a dry fast path. It cuts this task's fit (~47 % of the base) and the
   road drape at once; with `raw_height` ~3x cheaper the fit falls by ~12 s, and together with the
   estimate above the -50 % is reachable. Then re-open this task on top of it.
2. Accept a smaller gate for this task (e.g. -20 %: mask raster, fit sharing, mass / arrays) and
   implement it.
3. Drop the target: the building ring streams after the first frame (start view complete at 0 ms),
   Vilnius ring fill 26 s with a still camera.

**Prepared for a later implementation**: per-tile md5 of today's plans (parts + assembled mesh
arrays) of every LOD1 / far tile, `.screenshots/275f/base_{47_45,64_17}.lod{1,2}` (made by
`PROF_HASH_OUT` of the profile script) – the bit-identity reference of the real tiles.

**Not done**: no planner change, no test, no frame suite (nothing drawn changes), no README shot.

### Closed 2026-12-22: the human's decision – -18.6 % accepted, the rest goes to core (TASK-278)

- **Decision (human, 2026-12-22):** the -50 % gate (and the >= 70 %-of-bound clause) is waived;
  TASK-275f closes at Vilnius 32 532 -> 26 482 ms (-18.6 %), 47:45 -13 %, town -10 %, ring fill
  Vilnius 20.6 -> 17.7 s, bit-identical. The remaining limit is the exact ground fit (~12 s, core
  `raw_height` ~20 us a vertex) – that work is TASK-278 (core, a cheaper or batched exact
  `raw_height`, also for the road drape).
- Review (reviewer agent): no bit-identity, thread-safety or convention problem. Fixed after it: the
  doc comment of `test_buildings_neither_float_nor_sink` moved back onto it; a guard test that every
  `BuildingMask.TILE_CELLS` entry fits the span merge key (`MERGE_SHIFT` bits).
