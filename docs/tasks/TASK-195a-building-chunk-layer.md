# TASK-195a: Buildings in the world – chunk layer, three LODs, ground fit

- **Status**: to playtest
- **Layers**: presentation (new `BuildingField` chunk layers, `MapView`, `ChunkRings`, `TerrainNear` / terrain shader, `NearHeightCache`, `FarSunShadow`), core (a lazy buildings source on `HexGrid`, like roads / water)
- **Depends on**: TASK-193, TASK-194a, TASK-194b (all done) (soft: TASK-196 facades reuse the surfaces; TASK-195b masks build on this layer)
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering", "Graphics quality"; ADR 0043 (decisions 3, 7); ADR 0024, ADR 0025, ADR 0036; docs/GPU_SCATTER_PATTERNS.md sections 4, 5, 7, 8, 9; Implementation notes of TASK-194a, TASK-194b, TASK-134, TASK-234
- **Model**: opus (three-LOD hand-over across chunk layers, sliced worker plans, terrain-shader flattening with a GDScript twin, far shadow bake)
- **Tags**: battle-look, perf-scale

## Goal

The real buildings of the map stand where they really are, on the drawn ground, in the `true` scale preset: full masses near the camera, cheap boxes to ~2 km, merged silhouettes to ~5 km, at 60 FPS on the target GPU.

## Decisions (human, 2026-12-11)

- Split: 195a = the layer, LODs, ground fit and frame gate; 195b = vegetation masks, roads / overlays and the footprint query for units.
- LOD0 = full `BuildingMass` (walls, roof, details) to ~400 m, not on LOW; LOD1 = box + roof (`lod = 1`) to ~2 km; a merged per-tile silhouette to ~5 km.
- Build order: LOD1 (and silhouettes) for the whole ring first, LOD0 only within ~400 m; plans on worker threads, <= 50 ms per job, meshes rebased to the tile origin, cached per building id.
- Ground fit = foundation skirt + visual terrain flattening in the near ring (< 433 m); beyond it the skirt alone. Simulation heights unchanged.
- All quality levels draw buildings; LOW = LOD1 (+ silhouette) only, rings x 0.66.
- The layer is active in the `true` scale preset only.
- Budget: layer <= 1.0 ms at a village view, <= 2.0 ms at the Suwałki town-centre view, <= 150 draws there; frame <= 16.7 ms.

## Assumptions

- **[ASSUMPTION]** Tiles are 3 x 3 world units (433 m on Suwałki), aligned with the `terrain_near` chunk grid (one tile = 3 x 3 near chunks); silhouette tiles are 12 x 12 units (1.73 km) so the far ring stays within the draw budget.
- **[ASSUMPTION]** Three `ChunkRings` entries: `buildings_near` 400 m (LOD0), `buildings` 2000 m (LOD1), `buildings_far` 5000 m (silhouette); build / free factors and the LOW factor as for every layer.
- **[ASSUMPTION]** TASK-108d farmsteads were never implemented (merged into 193-198 before work started), so `balanced` / `current` keep drawing no buildings; nothing is removed there.
- **[ASSUMPTION]** Buildings are drawn within the battle cut plus `Scenario.WATER_MARGIN_M` (500 m), from `RegionBuildings.cut` read off the main thread behind the loading screen.
- **[ASSUMPTION]** Shadows: LOD0 / LOD1 cast into the near cascades (through `shadow_caster.gdshaderinc`, TASK-241 rules); silhouettes cast none; beyond the band the baked far shadow of TASK-234 carries buildings, which this task adds to its casters (TASK-234 notes: "no towns yet – TASK-195 can add building heights").
- **[ASSUMPTION]** Until TASK-196 the look is flat colour: walls from a hashed plaster palette, roofs from `roof_colour` when tagged, else a hashed tile / sheet palette (the TASK-108d colours), palette in a `.tres` under `data/visuals/`.
- CPU plan justification (CLAUDE.md, GPU_SCATTER_PATTERNS section 8): buildings are few unique meshes built from map footprints – not scatter, so a worker-thread plan per tile is the right technique.

## Acceptance criteria (testable)

- [ ] `HexGrid` gets a lazy buildings source (`set_buildings_source` / `buildings()`, like roads and water); a theatre cut sets it to `RegionBuildings.cut(layer, region, 500)`; the generated map returns null and draws no building.
- [ ] `BuildingField` registers `buildings_near`, `buildings` and `buildings_far` with `ChunkManager`, reaches in `data/visuals/chunk_rings.tres`; only under the `true` preset (the other presets register none: test).
- [ ] A tile's plan selects its buildings by centroid from a grid index built once per battle (each building in exactly one tile: test over a Suwałki cut, sum of tile counts = building count).
- [ ] Every tile mesh is rebased to the tile origin: no vertex coordinate > 1.5 x tile size from its node origin (test), node transform carries the offset.
- [ ] Draws per tile and LOD <= 2 surfaces (walls + roof / details by vertex attribute); one `MeshInstance3D` per tile and LOD.
- [ ] LOD0 / LOD1 / silhouette hand over **per building** in the vertex shader by one expression in a shared `.gdshaderinc` (band phase from the building id hash, `band_share` like the trees); GDScript reference `BuildingLod.level_at(distance, id)`; a test checks the three shaders include the same expression text and that for 1000 ids x 50 distances exactly one LOD draws each building.
- [ ] A finer LOD draws a building only where its tile is built; otherwise the coarser LOD keeps it (test: free a LOD0 tile -> its buildings are drawn by LOD1; free a LOD1 tile -> by the silhouette; never zero, never two).
- [ ] Silhouette: <= 10 tris per building (min-area box + flat or gabled top), buildings under 40 m² dropped beyond 2 km; it fades out by per-building dither between 4.5 and 5 km (no hard edge).
- [ ] Plan jobs on `WorkerThreadPool`: <= 50 ms per job measured on the densest Suwałki town tile (a tile over budget is sliced into several jobs, e.g. by building index ranges); main-thread build within `ChunkManager.budget_usec`.
- [ ] LOD0 meshes are cached per building id (bounded, [ASSUMPTION] 20 000 entries, least recently used dropped); rebuilding a tile after free / refill reuses the cache (test: zero `BuildingMass.build` calls on the second build).
- [ ] Order: after a scan, every LOD1 and silhouette job in range is planned before any LOD0 job (`priority`; test on the job queue).
- [ ] Camera jump of 2 km on Suwałki: after one `process()` every building within 1 km of the new target is in a built LOD1 tile (headless test, like TASK-189); after a 10 km jump LOD1 within 1 km completes within 2 s on 4 cores.
- [ ] Ground: base y = highest drawn ground under the footprint's outer vertices; walls skirt down to the lowest point - 0.3 m; footprints >= 1000 m² ([ASSUMPTION]) sit on a flat ground plate 1.5 m wider than the footprint, skirted to the ground.
- [ ] No building floats or sinks more than 0.2 m on slopes: over every building of a Suwałki village and Suwałki town (cut fixture), |base - highest drawn ground at its vertices| <= 0.2 m and skirt bottom <= lowest drawn ground.
- [ ] Flattening: a per-tile footprint height map ([ASSUMPTION] 1 m texel, floor height + weight, weight 1 inside the footprint, linear to 0 over 1.5 m outside) is read by the near terrain shader; GDScript reference `BuildingGround.flatten(height, x, z)` matches the shader expression (shared-text test) and gives the floor height inside, the raw height 1.5 m outside (+- 0.01 m).
- [ ] `TerrainNear.drawn_height_at` and `NearHeightCache` include the flattening (equal to the reference +- 0.05 m at 100 sample points around Suwałki buildings), so grass / shrubs / units stand on the flattened ground.
- [ ] Simulation heights unchanged: `TerrainSurface` heights at every tile centre of the Suwałki cut equal before and after (test); flattening and plates are off where `terrain_near` is off (LOW, far camera).
- [ ] LOW: no LOD0 node is ever built, LOD1 and silhouette rings x 0.66 (test via `GraphicsQuality`).
- [ ] Far shadow: building heights (max roof height per 4 m texel) are casters in the `FarSunShadow` bake and in its reference `FarShadowMap` (fixture with one 10 m building: its shadow length = 10 / tan(sun elevation) +- 1 texel); bake still <= 1 s on Suwałki; building shaders receive the far shadow beyond the band (`far_shadow.gdshaderinc`).
- [ ] `tools/perf_views.json` gets two `suwalki` views at camera distance 1.2: `village` (densest village of the cut) and `town` (Suwałki town centre); the implementer picks the coordinates and records them in the notes; `tools/perf.sh` gets a `buildings` breakdown row (layer off vs on).
- [ ] Layer cost (`buildings` row): <= 1.0 ms at `village`, <= 2.0 ms at `town`; layer draws (all passes) <= 150 at both; frame <= 16.7 ms on the RX 580 (`true`, HIGH, 720p) over the town at camera distances 1.2, 5 and 24 (5 and 24 measured once with `SCREENSHOT_FOCUS`, numbers in the notes).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. `tools/run_windows.sh --scenario=suwalki_battle` (`true`, HIGH). Fly over a village and over Suwałki town: houses stand where they really are, none floats or is buried, no gap under walls on slopes, halls stand on a level plate.
2. Zoom slowly from the widest to the closest level over the town: no building pops, doubles or flickers at ~400 m and ~2 km; far silhouettes fade out without a line at ~5 km.
3. Pan fast at the closest zoom: buildings at the screen edges never vanish, the frame rate holds.
4. Jump the camera across the map (minimap): buildings near the new view appear at once as boxes and fill in.
5. Near the houses the ground is level around the walls (no slope running into a wall); `--quality=low`: boxes only, no flattening, still on the ground.

## Player manual

None (look only; buildings are not cover or obstacles yet).

## Out of scope

- Vegetation / scatter masks, roads and overlays over the flattened ground, the footprint query for units (TASK-195b).
- Facades and textures (TASK-196), landmarks (TASK-197), settlement surroundings (TASK-198), destruction, cover mechanics, hit / selection on buildings; units still stand on tile centres.

## Session handoff (2026-12-11, session ended mid-implementation)

Resume with `/implement-task TASK-195a` (Model opus → delegate to `presentation-engineer` with `model: opus`; it owns the small core part too).

- Refinement done 2026-12-11: TASK-195 split into 195a (this) / 195b (blocked on 195a); old task file removed (`git rm`), BACKLOG / TASK-198 / TASK-199b deps updated. Status here: in progress. Nothing committed yet (spec files + BACKLOG + WIP code all uncommitted).
- An Opus `presentation-engineer` was implementing when the session ended; its state is **unverified** (no test / check / perf run confirmed). WIP in the tree:
  - core: `src/core/hex_grid.gd` (buildings source), `scenario.gd`, `data/imported_map.gd`, `data/region_buildings.gd`; test `tests/unit/test_building_source.gd`.
  - presentation: new `src/presentation/buildings/` `building_field.gd`, `building_lod.gd`, `building_ground.gd`, `building_meshes.gd`, `building_palette.gd`, `building_set.gd`; edited `map_view.gd`, `chunk_layer.gd`, `chunk_manager.gd`, `graphics_quality.gd`, `near_height_cache.gd`, `terrain_near.gd`, `shadow_caster_rules.gd`; tests `test_chunk_manager.gd`, `test_shadow_caster_rules.gd`.
  - shaders/data: new `building_lod.gdshaderinc`, `building_body.gdshaderinc`, `building_flatten.gdshaderinc`, `building_lod0/lod1/far.gdshader`; edited `terrain.gdshader`; `data/visuals/chunk_rings.tres`, new `data/visuals/building_palette.tres`.
- Next session: `git status` + `git diff` to see how far it got, run `tools/test.sh building` and `tools/test.sh chunk_manager`, then give the agent the remaining work from the agent's work order: (1) core source, (2) LOD reference + tiles + cache + LOD1 / silhouette + `true`-only + LOW, (3) ground fit + flattening twin + drawn_height_at, (4) far-shadow casters, (5) perf views `village` / `town` + `buildings` breakdown row, (6) screenshots + side-by-side, (7) `tools/perf.sh --suite --compare` (orchestrator runs `--record` after review), (8) `tools/check.sh --full`, (9) readme screenshot. Then reviewer, wrap-up, status `to playtest`, commit only this task's files on master.
- Open questions for the human from refinement (unanswered): "far bake" read as the TASK-234 far shadow (not the TASK-235 macro texture); if 195a is too big, split the far-shadow casters off as TASK-195c.

## Implementation notes

Completed 2026-12-12 on top of the unverified WIP of the previous session (most of the layer was there and its tests passed; the gaps are listed below).

- **Core**: `HexGrid.set_buildings_source` / `buildings()` / `may_have_buildings()` (lazy, called once); `Scenario._build_map` cut -> `RegionBuildings.cut(layer, region, WATER_MARGIN_M)`; the imported Suwalki battle map -> `RegionBuildings.for_imported` (the theatre layer with its CRS and spacing that holds it, shifted to the map frame). Tests `test_building_source.gd`.
- **Layer** (`src/presentation/buildings/`): `BuildingSet` (per-building values, grid index per LOD built once by centroid), `BuildingMeshes` (LOD0 / LOD1 from `BuildingMass`, silhouette = min-area box at mean roof height, 8 verts / 10 tris; per-id LRU cache, 20 000 entries per LOD), `BuildingLod` (ranges, phase hash, `level_at`, `drawn`, SHADER_FUNCTIONS = `building_lod.gdshaderinc` text), `BuildingGround` (fit, plates, flatten window, `flatten` twin), `BuildingField` (three `ChunkLayer`s, tile mask R8 texture, culling of tiles no building of which can draw). Tiles: LOD0 3 x 3 units (= 3 x 3 near chunks), LOD1 6 x 6, silhouette 12 x 12 (the assumption said 3 x 3 for LOD1; 6 x 6 keeps the LOD1 ring at ~36 draws in the town).
- **Sliced plans** (this session): `ChunkLayer.parts` / `plan_part` (each part its own worker job) plus the new `ChunkLayer.assemble`, run by the worker that finishes a chunk's last part (counter under a Mutex in `ChunkManager._plan_batch_job`): it merges the part arrays and creates the tile's `ArrayMesh` off the main thread. Before, the main-thread build of the densest tile was 6.5-7.9 ms (index shift 3 ms + `add_surface_from_arrays` 3-4 ms) – over the 4 ms budget; now 0.1-0.2 ms. `PART_BUILDINGS` 70 -> 50. Worker-side mesh creation ran without problems on D3D12 (screenshots, frame suite). Test `test_a_sliced_layer_assembles_its_parts_once_on_a_worker`.
- **Flattening composite fix** (this session): the window blit of the per-part patches let a later part's ramp overwrite an earlier part's footprint interior; patches now carry a `core` mask and the window is blitted in two passes (all patches, then interiors again). Remaining difference to the reference (`sample`: strongest wins): where two ramps of buildings of different parts / tiles meet at one vertex the later one wins (cosmetic, inside 1.5 m between two houses).
- **Far shadow** (this session): `BuildingField.far_shadow_roofs(texel_m)` (box of each building at lattice ground + top height, max per 4 m texel, `FarShadowMap.roof_image`) – `BattleController` already passed it to `FarSunShadow.start_for` but the method was missing (would have crashed every `true` battle with buildings). Bake binding 4 / params 112 bytes; reference `FarShadowMap.roof` / `caster`. Bake: 116 ms on the Suwalki battle, 71 ms on the town cut (<= 1 s). Roof image: 133 ms for 5 979 buildings of the test cut (main thread, behind the loading screen). Building shaders receive the far shadow (`building_body.gdshaderinc`, receiver at the building top).
- **LOD1 wall winding bug** (found by the human in the close-up screenshots, fixed this session): `BuildingMass` LOD1 builds rectangle plans as box rings from `Box.corner(0..3)`, which run counter to the outer rings of `_clean_rings` (signed area <= 0), so every LOD1 wall was wound inwards: back-face culling dropped the near walls and the far walls were seen from inside (a house showed only two walls). The box ring is now reversed when its signed area is positive. Over all 1 468 buildings of the Suwalki battle map, 0 of 16 499 LOD0 and 0 of 16 695 LOD1 wall triangles now face into their footprint (before: most LOD1 walls). Regression test `test_building_mass.gd: test_every_wall_faces_out_of_its_footprint_at_both_lods` (samples + rectangles at six turns, LOD0 and LOD1; fails without the fix). Before / after: `.screenshots/b195_wall_fix_pair.png`. The frame suite above was run before this fix (same triangle and draw counts).
- **Ridge cap fix** (playtest 2026-12-12): `BuildingExtras.ridge_cap` was an open box, 0.2 m wide and 0.1 m tall, standing on the slopes. Its sides stood up to 0.16 m clear of the roof and its ends were open, so from a gable you saw a hole. It is now a closed tent of ridge tiles: two faces from the roof surface 0.12 m either side of the ridge up to a crest 0.08 m above it, plus a triangular end at each end of the ridge, flush with the roof's ends. It is still 6 triangles, so the sheet total of 367 and the frame cost are unchanged. Regression test `test_building_extras.gd: test_the_ridge_cap_hugs_the_slopes_and_is_closed` (gabled and hipped, five turns; fails on the old cap). Before / after: `.screenshots/compare/195a_ridge_cap.png` (gable view: `SCREENSHOT_SCENE=buildings SCREENSHOT_SHEET_CLOSE=4:90`; the sheet close-up now takes an optional `:<yaw>`). The tall dark box over the apex in the playtest shot is a chimney on the ridge, seen in line from the gable.
- **Perf views** (`tools/perf_views.json`): `suwalki/village` focus [41.5, 3.0, 30, 1.2] (the densest built-up spot inside the Suwalki battle map, 51 buildings within 300 m). **Deviation**: Suwalki town is not on the Suwalki battle map (it lies ~12 km south; the map holds 1 468 buildings), so `town` is a new group `suwalki_town` (scenario `contact_battle`, the theatre cut at Suwalki town, 10 957 buildings) at [60.5, 34.5, 30, 1.2] (542 buildings within 300 m). For that, `BattleController` and `tools/screenshot.gd` accept `Scenario.SIMULATION_NAMES` when a tool sets the scenario. `tools/perf_profile.gd`: rows `buildings` (hide the field) and `building shadows`.
- **Tests added this session**: assemble (chunk manager), 10 km jump (cold caches, play batches: LOD1 within 1 km in 1.73 s headless on 4 cores; `tests/timing_tests.txt`), densest-tile jobs (LOD0 423 buildings, 9 jobs, slowest 36 ms incl. assembly; LOD1 676 buildings, 14 jobs, slowest 30 ms; main-thread build 0.2 ms; `tests/timing_tests.txt`), LRU cache, `true`-only (`test_building_lod_rules.gd`), far shadow casters (`test_far_shadow_map.gd` 10 m building fixture; `test_building_field.gd` roof image).

### Measurements (RX 580, D3D12, HIGH/fsr2_quality, 1920x1061, `true`)

Layer breakdown (`tools/perf.sh --only=buildings`, layer off vs on):

| view | frame avg | layer cost | layer draws | layer k tris |
|---|---|---|---|---|
| village (1.2) | 12.35 ms | -0.06 ms (noise) | 18 | 7 |
| town (1.2) | 11.07 ms | 0.23 ms | 36 | 243 |
| town (5) | 11.14 ms | 0.24 ms | 28 | 215 |
| town (24) | 9.99 ms | -0.14 ms (noise) | 17 | 109 |

Frame suite (`tools/perf.sh --suite --compare`, exit 0; not recorded by this session):

```
group           view           avg ms    max ms   GPU ms   CPU ms  draws  k tris hitch ms hitches compiles
default_battle  overview         6.88      7.34     6.28     1.00    303     165     7.36       0        0
suwalki         overview         8.43      8.84     7.81     1.37    402     634    10.59       0        0
suwalki         mid             13.15     13.75    12.51     1.76    676    2498    57.46       2       45
suwalki         shore           12.11     12.41    11.51     1.72    659    2543    23.07       0        0
suwalki         in_forest       13.89     15.77    13.13     1.78    615    4469    40.80       2        0
suwalki         crop_field      12.92     13.41    12.29     1.63    502    1986    39.31       2        0
suwalki         village         12.10     13.25    11.28     1.46    475    1863    65.19       2        0
suwalki         first_fight     14.05     31.18    13.18     1.73    648    2583    31.18       2        8
suwalki         stress          16.29     17.92    15.52     2.16    852    3880    97.78       2        2
suwalki_town    town            10.86     11.40    10.14     1.69    566    3798    64.14       3       46
```

Against the last recorded rows: +0.06 to +0.33 ms, draws +19 to +28 (+2 to +6 %), no new compiles.

### Checks

- `tools/check.sh --full`: 4095 tests, 1 failed – `test_real_scale_suwalki.gd: test_the_shrub_masks_build_once_and_fast`, which fails identically on a clean worktree of HEAD c7ad10b (not this task). Lint clean. Orchestrator re-run (after the wall winding fix): same pre-existing failure plus `test_staff_map_journal_window: test_a_long_operation_opens_fast` (timing, passes alone 10/10).
- `tools/readme_screenshot.sh` re-run: the README shot is the default (generated) battle, which draws no buildings – unchanged look.

### Frame suite hitch regression (open, not fixed)

The orchestrator's `--suite --compare` exits 3 on hitch ms (the worst frame of a view); the parent c7ad10b does not show it. Single-group runs (`SCREENSHOT_SUITE=suwalki`) with per-frame timing of the settle frames (temporary instrumentation in `tools/perf_suite.gd`, removed again):

- Only `in_forest` moves reliably: its worst frame is frame 2 after the camera jump, GPU-bound: with the layer 42-47 ms (GPU 37.7-38.7 ms) in 9 runs, without it 34.0-34.5 ms (GPU 30.9 ms) in 2 runs and 34.1 ms at the parent. `first_fight` (16-35 ms), `crop_field` (41-45 ms, also 43-45 ms with the layer off) and `stress` (84-103 ms) vary from run to run as much with the layer off as with it on; `mid` and `village` were sometimes worse with the layer off.
- The suite calls `finish_chunks` inside `debug_focus_point`, outside the timed frames, and `MapView._process` is disabled in the screenshot tool, so the hitch is not script work: the timed frames only render.
- Ruled out (in_forest still 42-47 ms): `ChunkLayer.assemble` (meshes on the main thread again: 44.8), the near-terrain flattening (off: 42.5), the LOD0 layer (not registered: 45.4), the far-shadow roof casters (off: 46.7), drawing the buildings at all (field hidden: 45.7), and pipeline warm-up nodes per LOD material (attempt 1, 43.2; removed again).
- Not yet isolated: what remains between "field built but hidden" and "no field". That leaves the three chunk layers' registration in `ChunkManager` (rescan distance, job order of the other layers at a jump) and the `BuildingGround` / mask globals and textures. A run without the registration ended after 17 s with no output (probably `set_enabled` or `update` on a layer that was never registered) and was not repeated.

**Human decision (2026-12-12): accepted as a known regression; follow-up TASK-265.** The recorded run (orchestrator, `--suite --compare --record`, exit 0) happened to pass the gate, so the hitch is intermittent:

```
group           view           avg ms    max ms   GPU ms   CPU ms  draws  k tris hitch ms hitches compiles
default_battle  overview         6.88      7.69     6.28     1.06    303     165     7.69       0        0
suwalki         overview         8.39      8.89     7.80     1.35    402     634     8.89       0        0
suwalki         mid             13.13     13.83    12.48     1.80    676    2498    57.98       2       45
suwalki         shore           12.15     14.13    11.58     1.74    659    2543    23.39       0        0
suwalki         in_forest       14.10     14.69    13.37     1.65    615    4469    31.96       2        0
suwalki         crop_field      12.85     13.95    12.22     1.63    502    1986    30.48       2        0
suwalki         village         12.15     13.11    11.32     1.50    475    1863    51.88       2        0
suwalki         first_fight     14.03     16.03    13.25     1.69    648    2583    16.17       0        8
suwalki         stress          16.22     16.73    15.46     2.13    852    3880    97.89       2        2
suwalki_town    town            10.65     11.33    10.01     1.66    566    3798    47.84       3       46
```

Parent c7ad10b (clean worktree, same day): in_forest 34.10, first_fight 17.62, stress 84.04 hitch ms.

### Open

- Loading the town cut (`contact_battle`, `true`) takes ~200 s to "scene built" in the screenshot tool (Suwalki battle ~51 s). Measured by stage (temporary prints, removed): `MapView.build` 168 s, of which **`FeatureRibbons.add_to` (road / river / rail ribbons, water surfaces, bridges) 148 s** – the dense town road net, not this task; the rest: water shaping 4.1 s, coarse terrain 6.1 s, forest 2.4 s, tree lines 1.5 s, buildings setup 0.6 s, unit portraits 8.2 s, terrain macro 1.9 s. Chunk prebuild 9.2 s (buildings LOD1 plans 3.6 s, silhouettes 1.7 s, on all cores). Follow-up: a separate task for the ribbon build time on dense road nets.
- The mesh of a tile is created on the worker that finishes its last part (`ChunkLayer.assemble`); verified on D3D12 (Windows, the target) only, not on Vulkan / Compatibility.
- `BattleController` accepts `Scenario.SIMULATION_NAMES` (`contact_battle`) as `scenario_name`; only tools set that field (the frame suite's town view) – nothing enforces it.
- Where ramps of two buildings from different plan parts meet, the later part wins in the flatten texture, while the reference `BuildingGround.flatten` takes the strongest weight – cosmetic, not covered by the shared-text test.
- The `shrub masks` test failure above (pre-existing).
- LOD1 plans cost ~0.6 ms a building (ground fit samples); the 10 km jump in the densest town is at 1.73 of 2 s.

