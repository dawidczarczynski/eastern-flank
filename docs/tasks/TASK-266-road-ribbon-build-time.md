# TASK-266: Road ribbon build time on dense road nets (town battles load in ~200 s)

- **Status**: ready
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

- [ ] The time of `FeatureRibbons.add_to` is broken down per kind and per step: planning, drape and mesh building. The numbers for the town cut and the Suwalki battle are recorded in the notes.
- [ ] The town contact battle reaches "scene built" in <= 90 s, and `FeatureRibbons.add_to` takes <= 15 s there. The work moves to `WorkerThreadPool`, the hot spot gets cheaper, or the ribbons are built per chunk.
- [ ] The look is unchanged: before / after `at:` shots of a town street and a village road (`tools/side_by_side.sh`) show the same picture, and the existing ribbon tests pass.
- [ ] `suwalki_battle` load time does not get worse.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0. The run is recorded with `--record`.

## Player manual

None.

## Implementation notes

_Filled in by the agent when done._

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
