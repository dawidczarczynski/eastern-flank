# TASK-266: Road ribbon build time on dense road nets (town battles load in ~200 s)

- **Status**: done
- **Layers**: presentation (`FeatureRibbons`, `RoadRibbons`, `WaterSurfaces`, `Bridges`, `MapView.build`)
- **Depends on**: –
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; Implementation notes of TASK-202 (real roads), TASK-195a ("Open": the load-time breakdown)
- **Model**: opus (finding the hot spot in a ~750-line mesh builder and moving it to worker threads or chunks without changing the look)
- **Tags**: battle-look, perf-scale

## Goal

A battle over a town loads about as fast as a village battle. Today the Suwałki town contact battle takes ~200 s to "scene built", and ~150 s of that is the one-shot road / river ribbon build on the main thread.

## Measurement (2026-12-12, during TASK-195a)

Measured by stage with temporary prints in `tools/screenshot.sh` (RX 580, Windows Godot). `SCREENSHOT_SCENARIO=contact_battle SCREENSHOT_SCALE_PRESET=true` is the theatre cut at Suwałki town, the `suwalki_town` frame-suite group.

| Stage | Time |
|---|---|
| Total to "scene built" | ~196 s (`suwalki_battle`: ~51 s) |
| `MapView.build` | 168 s |
| **`FeatureRibbons.add_to`** (road / rail / river ribbons, `WaterSurfaces.build`, `Bridges.build`, all on the main thread) | **148 s** |
| Coarse terrain | 6.1 s |
| Water shaping | 4.1 s |
| Forest | 2.4 s |
| Tree lines | 1.5 s |
| Buildings setup | 0.6 s |
| Unit portraits | 8.2 s |
| Chunk prebuild | 9.2 s |

Which of the parts inside `add_to` dominates (road ribbons, the drape callable per point, water surfaces or bridges) is not measured yet.

## Acceptance criteria (testable)

- [x] The time of `FeatureRibbons.add_to` is broken down per kind and per step: planning, drape and mesh building. The numbers for the town cut and the Suwalki battle are recorded in the notes.
- [x] The town contact battle reaches "scene built" in <= 90 s, and `FeatureRibbons.add_to` takes <= 15 s there. The work moves to `WorkerThreadPool`, the hot spot gets cheaper, or the ribbons are built per chunk.
- [x] The look is unchanged: before / after `at:` shots of a town street and a village road (`tools/side_by_side.sh`) show the same picture, and the existing ribbon tests pass.
- [x] `suwalki_battle` load time does not get worse.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0. The run is recorded with `--record`.

## Player manual

None.

## Implementation notes

### Result 2026-12-17: town contact battle 128 s -> 65 s to "scene built", `add_to` 51 s -> 13 s

**Breakdown before** (HEAD 53e09fe; Windows Godot, RX 580, `tools/screenshot.sh`, the new
`Map build: … ribbons {…}` line of `BattleController`, `FeatureRibbons.stats`):

| Step (ms) | town (`contact_battle`) | `suwalki_battle` |
|---|---|---|
| bridge sites (`WaterBridges.sites`) | 2 824 | 481 |
| road plan (`RoadRibbons.mesh`) | 18 747 | 1 183 |
| road drape (exact `ground_height` per point, 4 workers) | 28 234 | 2 089 |
| road mesh (ArrayMesh) | 1 121 | 117 |
| water surfaces | 309 | 303 |
| bridges | 29 | 8 |
| **`add_to`** | **~51 300** | **~4 200** |
| ribbon points | 2 992 786 | 182 172 |
| `MapView.build` | 82 997 | 20 435 |
| scene built | 128.1 s | 44.1 s |

Single-threaded inside the town plan (headless Linux, 4 cores): courses 0.2 s, junctions 2.7 s,
strips 5.1 s (1.05 M points), junction patches 6.2 s (1.95 M points: the fans had three own
vertices per triangle, 1.18 M, plus 0.77 M verge band vertices; 11 106 patches), bridge-site search
2.3 s (530 k indexed road segments, each a `WaterNetwork.segments_in` query). 819 km of roads in
6 717 runs. The drape was 24 us per exact query (height 9.8, water level 4.1, on-map test 1.8,
DEM 1.6, shore distances 2.1, rest call overhead). The town ribbon's 3 M points touch only 482 k
vertices of the 4.5 m near-mesh lattice.

**What changed** (the look is the same; the hex ribbons, rivers and bridges are untouched):

- `LatticeDrape` (new): the real-road ribbon is draped on the near mesh's triangles over the exact
  ground – `ground_height` once per near-mesh vertex under a road (cells -> unique vertices ->
  heights -> per-cell corners -> per point, each pass in blocks on the WorkerThreadPool), the
  triangles split as `TerrainChunks.grid_indices`. The ribbon now lies on the planes the near LOD
  draws (before: exact at its own vertices, i.e. off the drawn mesh by its interpolation error).
  `MapView._road_drape`; `FeatureRibbons.add_to` takes it as `road_drape`.
- `RoadRibbons.mesh(grid, sites, threads)`: strips and patches in blocks of 256 on the pool, joined
  in order (indices shifted per block on the pool): the same arrays as one pass. Junctions
  (`RoadJunctions.build(…, threads)`) in blocks of 512 nodes, the cuts / tangents / patches joined
  in node order. `WaterBridges.sites(grid, water, threads)`: the road tiles in blocks of 64.
  `WorkerBlocks.run` (new) is the shared "N pieces on the pool, results in order" helper.
- Junction fans share their vertices (centre once, each boundary point once, a second vertex only
  where `trim` flips the across value): 3.0 M -> 2.2 M ribbon vertices in the town (also 26 % fewer
  road vertices for the GPU).
- The strip / patch / band vertices append straight into the packed arrays (no temporary
  `PackedFloat32Array([…])` per vertex, no per-triangle index array): plan 9.6 s -> 7.1 s CPU.
- Tried and dropped: starting the whole ribbon job early on a worker so it overlaps the terrain /
  building / vegetation build. Headless the town's `MapView.build` stayed the same (the other stages
  already fill the cores) and on Windows `suwalki_battle` got ~2 s slower (the job holds one pool
  thread while it waits for its blocks), so the ribbons are built where they were, just faster.

**After** (same runs):

| Step (ms) | town | `suwalki_battle` |
|---|---|---|
| bridge sites | 930 | 186 |
| road plan | 4 500 | 635 |
| road drape (`LatticeDrape`) | 7 005 | 1 766 |
| road mesh | 504 | 97 |
| water surfaces | 246 | 308 |
| bridges | 22 | 8 |
| **`add_to`** | **~13 200** | **~3 000** |
| ribbon points | 2 230 455 | 167 658 |
| `MapView.build` | 31 446 | 19 118 |
| scene built | 65.6 s (64.8 / 65.1 / 67.9 in other runs) | 42.7 s (43.2) |

Look: `.screenshots/compare/TASK-266_town_street.png`, `TASK-266_town_overview.png`,
`TASK-266_village_road.png`, `TASK-266_village_mid.png` (frozen clouds and wind; `at:60.5;34.5;30;0.25`
/ `;1.2` on `contact_battle`, `at:41.5;3.0;30;0.25` / `;1.2` on `suwalki_battle`).
`tools/tile_compare.sh`: town 0.00 % / 0.03 % max tile difference, village 1.02 % / 0.20 % (crops
and grass sway), all `ok`.

Frame suite (RX 580, 1920x1061, HIGH/fsr2_quality, warm; recorded with `--record`, 53e09fe+dirty):

| group / view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles |
|---|---|---|---|---|---|---|---|---|---|
| suwalki / overview | 8.47 | 8.82 | 7.87 | 1.40 | 441 | 634 | 8.82 | 0 | 0 |
| suwalki / mid | 13.34 | 13.86 | 12.70 | 1.80 | 716 | 2498 | 58.38 | 3 | 45 |
| suwalki / shore | 12.34 | 12.64 | 11.74 | 1.78 | 705 | 2543 | 24.19 | 0 | 0 |
| suwalki / in_forest | 14.22 | 14.64 | 13.49 | 1.73 | 660 | 4469 | 39.92 | 2 | 0 |
| suwalki / crop_field | 12.91 | 13.38 | 12.30 | 1.65 | 542 | 1986 | 39.24 | 2 | 0 |
| suwalki / village | 11.98 | 12.89 | 11.15 | 1.53 | 511 | 1863 | 54.36 | 2 | 0 |
| suwalki / first_fight | 13.80 | 16.07 | 13.00 | 1.89 | 684 | 2583 | 27.62 | 1 | 8 |
| suwalki / stress | 16.10 | 16.68 | 15.38 | 2.14 | 889 | 3880 | 86.38 | 2 | 2 |
| suwalki_town / town | 10.69 | 11.32 | 10.04 | 1.73 | 602 | 3796 | 52.54 | 3 | 46 |

Averages and draws are unchanged (town -0.1 ms with 26 % fewer road vertices). The gate's only
complaints are the worst-frame hitch metrics, which jump between runs: of four `--compare` runs
with this change one exited 0, the others flagged first_fight (17.9-30.0 ms against 18.2 recorded),
town (50.4-63.5 against 48.8), village (51.7-65.0 against 53.4) or overview (8.8-11.7 against 8.9)
at random; the same suite on the unchanged HEAD (53e09fe, a worktree) also exited 3 (overview
13.5, first_fight 26.9, town 65.0 ms). Nothing in this change runs per frame. **Gate criterion left open**: the hitch metrics are noise
on this machine (HEAD fails them too); averages / draws pass – the human decides.

Review notes: the lattice drape samples `TerrainSurface.ground_height` (never river-carved), as
the old per-point drape did – near carved shores the ribbon sits on the exact ground, not the
drawn near mesh. A road run ending at a bridge meets a deck draped per point: the ends can differ
by a lattice-triangle error (check the `shore` view). Also fixed: `tests/run_tests.gd` resets
`BuildingMask.active` per file (a MapView build left it set; with the new shard order it emptied
`test_forest_fill`'s cells).

Tests: `test_lattice_drape.gd` (triangle heights, exact planes and vertices, the near mesh's split,
threads = one pass, each vertex sampled once), `test_road_ribbons_threads.gd` (a 24 x 24 street
grid: threaded mesh and junctions equal the one-pass ones), `test_road_ribbon_drape.gd` (a MapView's
road vertices are the lattice drape of the exact ground + class lift; the stats are recorded).

### Measurement 2026-12-15: the terrain viewer at Vilnius (theatre hex 64:17) never finished loading

The human clicked Vilnius in the terrain viewer and the game sat on the loading screen for > 50 min
(one core busy, "not responding"). Reproduced headless (MapView.build of the same cut, stage prints
in a scratch copy). The cut has **35 640 road runs / 139 249 vertices** (Suwalki battle area 47:45:
13 551 / 56 940).

Fixed already (quadratic, not the ribbon build itself):

- `RoadGeometry.run_polyline(i)` summed `run_sizes[0..i]` on every call, so every "for each run"
  loop was O(runs²): one pass over the Vilnius runs took **30 s** (47:45: 4 s), and loading makes
  several (RoadCurves.smooth_runs 35 s, RoadRibbons._nodes 37 s, ...). Now the first-vertex offsets
  are kept (rebuilt when the counts change or `run_sizes` is set; mutex, runs are read on workers).
  Test `test_reading_every_run_of_a_city_is_fast` (40 000 runs: 35.7 s before, < 0.5 s budget).
- `WaterBridges._road_sites` walked every point of each reach near a road segment (the Neris has
  thousands): 51 s. Now it takes only the indexed segments (`WaterNetwork.segments_in`): 12 s.

Still open – the real work of this task. With the fixes, at Vilnius:

| Stage | Time |
|---|---|
| `WaterTerrain.for_grid` | 2.1 s |
| `FeatureRibbonPlanner.is_clear` (clearance index) | 8.6 s |
| `TerrainChunks.new` | 12.7 s |
| `_build_buildings` | 3.9 s |
| `WaterBridges.sites` | 11.8 s |
| `RoadRibbons.mesh` | **72–86 s**: runs 36 s, junction patches 31 s, `RoadJunctions.build` arms 11 s |
| road drape (`MapView._ribbon_drape` over the mesh points) | **> 8 min, not finished** |

The ribbon mesh of the cut has **12.1 M points** (a cross section every `MAX_STEP_M` = 4 m on
every run, footways included), and the drape is a GDScript height query per point. Building and
draping the whole cut up front cannot scale to a city. Directions: build the ribbons per chunk
around the camera (ChunkManager layer) with a coarser step far away, and/or drape in the vertex
shader from the terrain height texture – the flat 2D ribbon mesh then no longer depends on the
terrain and could be baked once per layer chunk at import.

### Fix 2026-12-16: the terrain viewer hung on every hex, not only in cities

Since TASK-268 the real road ribbons are always built (before: only on the `true` preset), so every
cut paid for them. At Suwalki 47:45 `MapView.build` took **600 s**: road mesh 29 s (5.4 M points),
**road drape 533 s** (`TerrainSurface.ground_height` ~108 us per point, 75 us of it in
`WaterTerrain.water_level_at` -> `WaterNetwork.body_at`, a point-in-polygon over a whole lake shore).

- `WaterTerrain.water_level_at` answers dry points from its own shore and reach indices (`_dry`):
  exactly the network's surface (400 000 random points of the 47:45 cut, 0 mismatches), 67 -> 17 us
  on average. Tests `test_the_water_level_is_the_networks_surface_everywhere`,
  `test_the_water_level_on_dry_land_beside_a_big_lake_is_cheap` (timing).
- The ribbon drape runs on worker threads (`OverlayGeometry.drape_threaded`, same result).

After: `MapView.build` at 47:45 113 s headless (4 cores); the terrain viewer reaches "scene built"
in 197 s (Windows, RX 580; was > 400 s, timed out). Still too slow – the structural work of this
task (per-chunk ribbons, shader drape) and TASK-270 (fewer town ribbons) remain.
