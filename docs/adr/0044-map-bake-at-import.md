# ADR 0044: Map bake at import – baked meshes and rasters per layer chunk, streamed, hash-guarded

- **Status**: accepted as a study (2026-12-17); **the bake is not implemented** – the human withdrew TASK-272b / 272c on 2026-12-17 because ~14.3 GB buys only −5 s (battle) / −21 s (town). The measurements stay the reference for load-time work (TASK-275a).
- **Date**: 2026-12-17
- **Task**: TASK-272a (study, measurements, spike). TASK-272b and TASK-272c were withdrawn.

## Context

Every battle load recomputes the heavy geometry from the semantic map data. The town cut (`contact_battle`) takes 65.6 s to "scene built" and `suwalki_battle` 42.7 s (TASK-266, Windows, RX 580). The human decided on 2026-12-16 and 2026-12-17 (TASK-272a "Decisions"):

- Bake everything that can be baked, and keep the runtime as lean as possible. Nothing is cached on first load.
- A headless Godot tool runs the existing GDScript builders. The Python importer keeps writing the semantic data.
- A per-layer hash guards against stale bakes. In dev a stale or missing bake is built live with a warning; release refuses to start the battle.
- Bakes are stored per tactical layer chunk and per layer, streamed through `ChunkManager`, and committed under `data/maps/<map>/bake/`. Git LFS is used only if the clone becomes painful.

This ADR decides the design with measured numbers. The numbers are in the appendix ("Measurements").

**Campaign area.** Two maps have battle scenes. The bake covers both:

- `data/maps/suwalki_tactical`: the theatre layer. 121 chunks of 128 × 128 hexes, 1370 × 1288 hexes of 250 m, about 95 500 km². It holds 2 507 367 buildings (ADR 0043) and 249 047 km of road runs, measured by `tools/spike/bake_measure.sh layer`. By class: 1: 3 871, 2: 6 408, 3: 26 590, 4: 62 721, 5: 126 592, 6: 22 865 km.
- `data/maps/suwalki.tres`: the imported `suwalki_battle` map, 30 × 24 hexes.

`suwalki_theatre.tres` is the operational map. It draws no battle scene, so it gets no bake.

## Findings that shape the decision

1. **Terrain meshes cannot be baked for the whole area.** The near terrain (`terrain_near`, 4.5 m) weighs 1.6 MB/km² after zstd, which is **156 GB** for the theatre and 55–61 h of one core to bake. The fine terrain chunks (`terrain`) would be 3.0 GB. Both are built only in a ring around the camera, and the coarse terrain is 0.2 s on all cores. Their load cost is small and their bake size is huge. The expensive input they share with everything draped on the ground can be baked, though: the water-conditioned ground (`WaterTerrain.for_grid`: 1.2 s on the battle and 2.5 s on the town headless, 4.1 s on the town on Windows).
2. **The ribbons dominate both bake size and load cost.** Roads are 63 % of the zstd bake size (8.96 of 14.3 GB, range 6.8–11.2 GB) and 58 % of the all-cores bake time (1.14 of 1.97 h). `FeatureRibbons.add_to` is the largest load item: 13.2 s of the town's 65.6 s and 3.0 s of the battle's 42.7 s.
3. **Buildings come second.** LOD0 2.91 GB, LOD1 1.54 GB, silhouettes 0.31 GB and masks 0.22 GB make 35 % of the size. Buildings with their fit, set and masks cost 0.66 h on 4 cores, 33 % of the bake time. LOD0 is 61 % of the building bytes.
4. **Ground and drape are cut dependent today.** A cut's drawn height is `metres × scale + offset`, fitted per cut (`WaterTerrain.vertical_of` on `TacticalLayer._set_game_elevation`, which clamps the scale for hilly cuts). The water conditioning is built on the cut's own water within `WATER_MARGIN_M`. The terrain lattice origin follows the cut's rectangle. A mesh baked once for the layer only lines up with every cut if the bake and the cuts share one ground, one lattice and an affine vertical.
5. **The far bakes cannot be baked offline.** The far sun shadow depends on the sun, and the macro texture on the quality tier and look. Their sizes run to tens or hundreds of GB (decision 10).

## Decision

### 1. What is baked, per map

| Bake layer | Content | Tile (layer frame) | Owner |
|---|---|---|---|
| `ground` | Water-conditioned ground in metres (RenderHeightfield after `WaterTerrain` conditioning and lake pull). uint16 decimetres at the 25 m heightfield step, plus the river-carve data `drawn_height_at` needs. | 8 units (1 155 m, the terrain chunk) | 272b |
| `roads` | Real-road ribbon mesh: strips, junction patches and verges, draped on the baked ground with `LatticeDrape` | 8 units | 272b |
| `water` | `WaterSurfaces` reaches and lakes | 8 units | 272b |
| `bridges` | `Bridges` mesh plus the bridge sites as data (road furniture reads them, ADR 0042) | 8 units | 272b |
| `buildings_near` | LOD0 masses with their flattening patches (`BuildingGround.patch_of`) | 3 units (as today) | 272c |
| `buildings` | LOD1 box and roof | 6 units (as today) | 272c |
| `buildings_far` | Silhouettes | 12 units (as today) | 272c |
| `building_attrs` | Per building: ground fit (2 floats), style picks, wall roles, street direction, box. Feeds `BuildingSet` without `make`, and the far-shadow roof image. | 8 units | 272c |
| `masks` | `BuildingMask` near (0.5 m) and far (2 m) bit tiles | 256 m (as today) | 272c |

**Not baked** (decision with numbers in the appendix):

- `terrain`, `terrain_near` and the coarse terrain. They are built at runtime from the baked `ground`, which makes their plans cheaper too.
- GPU scatter (grass, crops, shrubs, forest, road furniture).
- Grid lines: 0.23 GB for a trivial overlay.
- The far sun shadow and the terrain macro (decision 10).
- Units, effects, destruction, weather and time of day.

Maps without semantic real-road / water / building data (generated maps, test fixtures) keep the live build with no warning. The bake applies only to maps that have a `bake/manifest.json`.

### 2. File format and compression

Measured on the battle cut: 91 LOD1 tiles and 200 near-terrain chunks, written and read back headless (appendix, "Format candidates").

| Candidate | LOD1: bytes / read ms | Near terrain: bytes / read ms |
|---|---|---|
| Godot `.res` ArrayMesh | 3 181 220 / 16.5 | 16 876 000 / 38.8 |
| `.res` with `FLAG_COMPRESS` | 761 233 / 22.4 | 4 262 434 / 79.4 |
| `var_to_bytes(arrays)` + deflate | 855 643 / 27.4 | 4 730 292 / 133.6 |
| `var_to_bytes(arrays)` + zstd | 901 833 / 20.8 | 4 442 050 / 104.7 |
| **`var_to_bytes(ArrayMesh._surfaces)` + zstd** | **724 710 / 17.8** | 4 326 962 / 73.2 |

**Chosen format:** a tile blob is `zstd(var_to_bytes(mesh._surfaces))`, the GPU-ready surface buffers (`vertex_data`, `attribute_data`, `index_data`, `aabb`, `format`) that a `.res` ArrayMesh stores. It is the smallest candidate, its read is as fast as the uncompressed `.res`, and it is read with `ArrayMesh.set("_surfaces", …)` on a worker thread with no `add_surface_from_arrays` conversion. In the spike a 278-building LOD1 tile was 127 208 bytes and read in 1.27 ms. Rasters (`ground`, `masks`) and data (`bridges` sites, `building_attrs`) are `zstd` of their packed bytes in the same container.

`_surfaces` is Godot's internal serialisation property, so the engine's `major.minor` version enters every layer hash. A Godot upgrade therefore rebakes everything.

**Containers.** Files are grouped by layer chunk:

```
data/maps/<map>/bake/manifest.json
data/maps/<map>/bake/<layer>/chunk_<cx>_<cy>.efb
```

`<cx>_<cy>` is the `TacticalChunk` key. An imported map has the single key `0_0`. A container whose blobs would pass 50 MB is split by tile rows into `chunk_<cx>_<cy>_<part>.efb`: GitHub warns at 50 MB and rejects files over 100 MB, and dense chunks such as Kaunas or Vilnius would pass that for roads.

Container layout:

- **Header**:
  - magic `EFB1` and format version (u16)
  - layer id
  - generator hash (32 bytes)
  - Godot `major.minor`
  - tile size (units) and tile-grid origin (layer metres)
  - tile count
- **Index**, one record per tile: tile x, z (int32), offset (u64), compressed size (u32), raw size (u32), input hash (8 bytes, decision 6).
- **Blobs.**

A tile is the tile whose origin corner lies in the layer chunk. Files are written to a temporary name and renamed, so an interrupted bake never leaves a half-written container.

**Size target.** The table total with today's vertex formats is 14.3 GB zstd. TASK-272b and TASK-272c must use Godot's compressed vertex attributes (`ARRAY_FLAG_COMPRESS_ATTRIBUTES`: 16-bit positions in the tile AABB, octahedral normals) and TASK-270 must leave out the town footway and service ribbons. Target: **≤ 6 GB** for the theatre (roads ≤ 4 GB, buildings ≤ 2 GB).

### 3. Frame: one ground, one lattice, affine vertical

- **Layer frame for every bake.** Positions are in metres east and south of tile (0, 0) of the layer, as in `RoadGeometry` and `BuildingGeometry`. Tile grids are anchored at the layer origin.
  - A cut is a translation of the layer frame (it starts on an even row, `region_problem`).
  - TASK-272b snaps the cut's terrain lattice origin to the layer's 8-unit grid. That way terrain chunks, near chunks (1 unit), building tiles (3 / 6 / 12 units on a 24-unit super-grid), the `LatticeDrape` lattice (`TerrainNear.STEP`) and the mask tiles of a cut coincide with the baked ones.
  - A baked `ChunkLayer` uses `origin` = bake grid origin − cut offset.
- **Vertical.** Baked y is in metres. A cut applies its affine `WaterTerrain.vertical` (`y = metres × scale + offset`) as the node transform of the baked meshes: positions are exact, and normals go through the renderer's normal matrix. Lifts that must be constant in world units (ribbon +0.024, crest lift, river +0.02) move into the vertex shaders (`road.gdshader`, `water_surface.gdshader`) as uniforms, set by 272b.
- **Ground.** A cut's `TerrainSurface.water` reads the baked `ground` instead of conditioning the cut's own water. The ground is then cut independent, and the near terrain, drape, ground fit and units all stand on the same heights. `RingSurface` reads the baked ground in the margin of a layer cut as well, so there is no blend at the cut border. An imported map has its own bake with its own ground.

### 4. Streaming through `ChunkManager`

Every baked layer is a `ChunkLayer` with the bake's tile size and the cut-frame origin:

- `plan_chunk` reads the tile on a worker. It opens the container (one `FileAccess` per call), seeks to the index entry, reads, decompresses, builds the `ArrayMesh` from `_surfaces` and applies the vertical transform. The spike read a tile in 1.27 ms.
- `build_chunk` only adds the node: about 0.1 ms on the main thread, as `ChunkLayer.assemble` does today.

Ring and loading rules:

- The building layers keep their `ChunkRings` reaches.
- `ground` follows the `terrain` ring plus one tile and is read before the terrain plans that use it.
- `roads`, `water` and `bridges` are read over the whole cut behind the loading screen, because ribbons are drawn to the map edge as today. The town is 36.9 MB of roads in today's format: about 0.9 s single-threaded, about 0.3 s on 4 workers.
- The index of each container is read once per battle and kept, a few KB per layer chunk.
- Missing or stale tiles fall back to the live plan (decision 7). The live plan is the same per-tile builder the bake tool runs.

### 5. Chunk borders: ownership by centroid, no clipping, no stitching

- **Ribbons, water, bridges.** A tile's builder takes every road run, junction and water body whose geometry reaches the tile plus a margin of 30 m (the widest half width + verge + junction disc). It builds those pieces exactly as one pass over the whole map would:
  - cross sections sampled by arc length from the run's start
  - junction patches from the node's arms
  - lakes triangulated per whole body
  - drape on the global lattice

  It then keeps the triangles whose **centroid** lies in the tile. A triangle across a border is identical in both tiles' builds and is kept by exactly one, so the shared points are the same bytes on both sides. There is no gap, overlap or T-junction. The determinism rule TASK-266 already tests ("threads = one pass", `WorkerBlocks`) is extended to "tile = one pass".
- **Example** (the spike's 6 × 6-hex cut at Suwałki): 2 040 of the 734 563 road ribbon triangles (0.28 %) straddle an 8-unit chunk border. Triangle 1134 at (9.111, 0.251, 4.465) touches chunks (1, 1) and (2, 1). Its centroid is in (1, 1), so only the (1, 1) file holds it, and (2, 1)'s triangles that share its vertices hold the same vertex bytes.
- **Buildings** keep today's rule: the tile of the centroid owns the whole building, and the mesh may reach past the tile. In the spike tile (2, 2) owned 278 buildings and reached 49.2 m past its edge. A building is never cut.
- **Masks** rasterise every footprint that overlaps the 256 m tile (+1 m), so mask borders are exact.
- **Ground** tiles carry one 25 m sample beyond each edge, so bilinear reads across a border agree.

### 6. Stale bakes: the hash

**Hash function.** Each layer's generator hash is SHA-256 (`HashingContext.HASH_SHA256`) over, in the order of the layer's sorted file list:

- each file's `res://` path (UTF-8) and its bytes
- the bake format version
- Godot `major.minor`

It is stored in every container header and in `manifest.json`. The manifest also records, per layer: the file list, the hash, the commit and date of the bake, and the importer's OSM extract date.

**File lists.** The lists are explicit, in a `BakeLayers` table that TASK-272b creates. A layer's hash also covers the layers it depends on: `roads`, `water`, `bridges` and `building_attrs` include the `ground` list. Shaders are left out because they draw but do not build geometry. The one exception: TASK-272b's lift uniforms move into the shader, so the shader reads them and the mesh does not.

| Layer | Generator sources | Style / settings data |
|---|---|---|
| `ground` | `src/core/render_heightfield.gd`, `water_terrain.gd`, `water_network.gd`, `terrain_surface.gd`, `hex.gd`, `src/core/data/water_geometry.gd`, `water_terrain_settings.gd`, `water_network_settings.gd`, `region_water.gd`, `src/core/data/tactical_layer.gd` | `data/map/water_terrain.tres`, `data/map/water_network.tres` |
| `roads` | `src/presentation/feature_ribbons.gd`, `road_ribbons.gd`, `road_junctions.gd`, `road_curves.gd`, `lattice_drape.gd`, `worker_blocks.gd`, `overlay_geometry.gd`, `terrain_lattice.gd`, `terrain_near.gd` (STEP), `map_scale.gd`, `src/core/data/road_geometry.gd`, `road_styles.gd`, `road_class_style.gd`, `region_roads.gd` + `ground` | `data/visuals/road_styles.tres` |
| `water` | `src/presentation/water_surfaces.gd`, `map_scale.gd`, `src/core/data/water_look_settings.gd`, `src/core/data/water_bank_settings.gd` + `ground` | `data/map/water_look.tres`, `data/map/water_banks.tres` |
| `bridges` | `bridges.gd`, `water_bridges.gd`, `feature_ribbon_planner.gd`, `river_shape.gd` + `roads` | `data/visuals/road_styles.tres` |
| `building_attrs`, `buildings_near`, `buildings`, `buildings_far` | `src/presentation/buildings/`: `building_meshes.gd`, `building_mass.gd`, `building_extras.gd`, `building_footprint.gd`, `building_set.gd`, `building_ground.gd`, `building_field.gd` (assemble), `building_style.gd`, `building_palette.gd`, `building_facade_layout.gd`, `building_streets.gd`, `building_lod.gd` (tile sizes); `src/core/data/building_defaults.gd`, `building_style_data.gd`, `building_tags.gd`, `building_geometry.gd`, `building_footprints.gd`; `src/presentation/terrain_lattice.gd` + `ground` | `data/buildings/building_defaults.tres`, `data/buildings/building_styles.tres`, `data/map/building_tags.tres`, `data/visuals/building_palette.tres` |
| `masks` | `src/presentation/buildings/building_mask.gd`, `src/core/data/building_footprints.gd`, `building_geometry.gd` | none: style tweaks do not rebake the masks |

The spike's `buildings` (LOD1) list has 22 files. The test in decision 8 keeps the lists complete.

**Release builds** cannot hash sources: an export may ship tokenised scripts. The bake tool therefore also writes `data/maps/bake_hashes.tres` (layer → hash). Release compares the manifest with that resource. Dev compares with the hash computed from the sources.

### 7. Runtime policy

When the battle is set up, `BakeStore.open(map)` reads the manifest and, for each layer, compares the stored hash with the current one. For each tile the manifest's tile set is checked as well.

- **Dev** (`OS.is_debug_build()`, editor and debug exports): a stale layer or missing tile is built live through the same per-tile builder. Every affected chunk gets `push_warning("Bake stale: layer <layer> chunk <cx>_<cy> (bake <hash12>, sources <hash12>): built live – run tools/bake_map.sh <map> --layers=<layer>")`. The first 8 chunks of a layer are named, then one summary line with the count. The Map build log line gets `bake {layer: baked/live tiles}`.
- **Release**: the battle does not start. The loading screen shows "Map data of <map> is out of date (layer <layer>, chunk <cx>_<cy>). Reinstall the game." and returns to the menu. Nothing is built live.

### 8. The `tools/check.sh` stale-bake test

`tests/unit/test_map_bake.gd` (TASK-272b) has three tests:

1. **`test_every_committed_bake_matches_its_generator`.** For every `data/maps/*/bake/manifest.json`:
   - recompute each layer's hash from its sources
   - compare it with the manifest, `bake_hashes.tres` and the 64-byte header of every container
   - check that every tile in the manifest is present in an index

   It fails naming the layer, chunk and the files of the list that changed: the manifest keeps the per-file SHA-256, so the test can say which file. It hashes about 25 files per layer (< 50 ms) and reads about 121 × 9 headers (< 0.5 s), **< 1 s** in total, so it stays in the fast suite.
2. **`test_the_hash_lists_cover_every_script_a_generator_uses`.** Takes the closure of global class names referenced from each layer's root scripts, within `src/` (via `ProjectSettings.get_global_class_list()` and an identifier scan), minus an allowlist of runtime-only classes (Node wiring, `ChunkManager`, materials). It fails naming a class whose file is in the closure but not in the list. Under 1 s.
3. **`test_a_fixture_tile_bakes_byte_identical_to_its_live_build`.** A fixture bake: a `TacticalLayer.from_grid` fixture with a few roads, a pond and about 30 buildings, about 50 KB committed in `tests/fixtures/bake/`. The test re-bakes it in-process and compares the GPU surface bytes, as the spike does. This catches a generator change without a rebake (in CI, where the real bake is not rebuilt) and any non-determinism (thread count, tile order). Expected 1–2 s. Above 2 s it goes into `tests/slow_tests.txt`.

The real bake is never rebuilt by `check.sh`. Test 1 only reads headers.

### 9. Rebake: invalidation, incremental, parallel

The tool is `tools/bake_map.sh <map> [--layers=a,b] [--chunks=cx_cy,…] [--changed] [--jobs=N]`: `tools/bake_map_main.gd`, headless Godot, modelled on `tools/layer_to_res.sh`.

- It runs one Godot process per layer chunk. That bounds memory: the dev machine has 7 GB, and a layer chunk plus its 8 neighbours' semantic data is a few hundred MB.
- Inside a process the tiles run as a `WorkerThreadPool` group task. The builders are already thread-safe because `ChunkManager` plans them on workers.
- `--jobs` (default 1) runs that many processes at once for machines with more memory.
- Each process writes its containers atomically. The driver then merges the manifest.

**Invalidation per tile.** A tile is rebaked when its layer's generator hash changes, which rebakes the whole layer, or when its input hash changes. The input hash is an 8-byte truncated SHA-256 of the semantic bytes the tile reads:

| Layer | Tile inputs (input hash) |
|---|---|
| `ground` | DEM planes and water geometry of the layer chunk and its 8 neighbours within `WaterTerrain` `AREA_MARGIN_M` + lake pull reach |
| `roads`, `bridges` | road runs within the tile + 30 m (they cross into neighbour chunks), the `ground` tile hashes under them |
| `water` | water bodies and reaches touching the tile (a whole lake: all its tiles), `ground` |
| `building_attrs`, `buildings*` | buildings owned by the tile, roads within 40 m (street side), `ground` |
| `masks` | footprints overlapping the tile + 1 m |

`--changed` rebakes exactly the tiles whose stored input hash or generator hash differs. Layer dependencies run in order: `ground` first, then `roads`, `water`, `bridges` and `building_attrs`, then the building LODs and `masks`. A rebake of `ground` therefore cascades through the input hashes.

**Full-rebake time.** Extrapolated from both cuts, today's code on the 4-core WSL2 dev machine:

- **5.2 h of one core, about 2.0 h on all 4 cores**. Roads are 1.14 h of the 2.0 h.
- A style tweak rebakes the building LODs and attributes only: 0.35 h ≈ **21 min** on 4 cores. Masks and ground stay.

Targets for TASK-272b and TASK-272c:

- **full rebake ≤ 30 min on 8 cores**, through the drape on the baked ground (the road drape is 56 % of the road time), TASK-270 (classes 5 and 6 are 60 % of the road km) and a faster `ground`
- **a style tweak ≤ 5 min on 8 cores**

### 10. Far bakes: kept at runtime

- **`FarSunShadow`** (TASK-234) stays at runtime.
  - Load cost: 116 ms on the battle and 71 ms on the town for the GPU bake, plus 133 ms for the roof image (TASK-195a, RX 580).
  - Baked size: R32F at 4 m over the theatre is 23.9 GB **per sun direction**, plus the 16 m ring level, and the sun and time of day are runtime state.
  - With `building_attrs` baked, the roof image reads the baked boxes and fits instead of `BuildingGround`.
- **`TerrainMacro`** (TASK-235) stays at runtime.
  - Load cost: 1.9 s behind the loading screen on the town (3 bake pairs, RX 580).
  - Baked size: two RGBA8 arrays at 2 m are 191 GB for the theatre (254 GB with mips), or 64 GB at 4 m.
  - It also depends on the quality tier (texture size), the satellite colour, the parcels and crops and the look preset.

  Neither can run headless: there is no `RenderingDevice`. Shortening the macro's load share (fewer pairs at load, bake in play) is a separate task, not part of this bake.

### 11. Code: bake-only builders and sharing

- **The builders stay in `src/presentation/`** and the headless tool calls them. They make `Mesh` arrays and `ArrayMesh` surfaces (presentation types), and the dev live fallback needs them at runtime anyway, so moving them to a shared layer would only add a boundary. `src/core/` and `src/ai/` stay pure. The bake tool reads semantic data through the existing pure classes (`TacticalLayer`, `RegionRoads`, `RegionWater`, `RegionBuildings`, `WaterTerrain`).
- **Builders that become bake-only** run only in the bake tool and the dev fallback, never in a release battle:
  - the whole-cut ribbon planning: `RoadRibbons.mesh`, `RoadJunctions.build`, `WaterBridges.sites`, `LatticeDrape.drape`
  - `WaterSurfaces` mesh building and `Bridges.build`
  - `WaterTerrain` conditioning (from `ground`)
  - `BuildingMeshes.plan_tile` / `plan_far` with `BuildingMass`, `BuildingExtras`, `BuildingFacadeLayout.wall_roles` and `BuildingStyle` picks
  - `BuildingGround.fit` / `patch_of`
  - `BuildingMask.raster`
  - `BuildingSet.make`'s street index (`BuildingStreets`)

  They need a per-tile entry point that does not need a `MapView`. TASK-272b adds a `BakeContext`: the layer, the baked `ground` of a tile plus its margin, and the cut-free semantic data.
- **Format code** goes in `src/presentation/bake/`:
  - `BakeContainer`: header, index, tile read and write
  - `BakeLayers`: ids, tile sizes, file lists, dependencies
  - `BakeStore`: manifest, hash checks, policy
- **Runner** in `tools/bake_map.sh` and `tools/bake_map_main.gd`. The spike (`tools/spike/`) is throwaway: TASK-272b may delete it.

### 12. Dev tuning loop

A dev preview re-bakes only around the camera with the same code. In a debug build a file watch (polled once a second, dev only) reacts when a file of a layer's list changes on disk:

1. `BakeStore` recomputes that layer's hash.
2. Every baked tile of the layer within its build ring is marked stale.
3. `ChunkManager.invalidate(layer, ring rect)` rebuilds those tiles live with the new code or data.
4. Optionally, `--write-back` stores the rebuilt tiles into the bake, so a later `tools/bake_map.sh --changed` skips them.

`.tres` changes reload through `ResourceLoader.load(..., CACHE_MODE_REPLACE)`. `.gd` changes need the editor's script reload; outside the editor, restart.

**Target: ≤ 5 s** from saving a style `.tres` to the rebuilt tiles on screen:

- LOD1 ring of about 16 tiles: the town's LOD1 is 1.28 s on all cores for all 116 tiles.
- Roads ring of 9 tiles: about 1.2 s at the town's 0.13 s per 8-unit chunk.

Ownership: the preview mechanism (watch, invalidate, write-back) belongs to **TASK-272c**, where style tuning happens (`BuildingStyleData`). TASK-272b delivers the per-tile ribbon builders and the dev fallback the preview reuses.

### 13. Git size and Git LFS

Today:

- A local clone (`git clone --no-local`, this machine) takes **54 s** for a 525 MB `.git` plus a 320 MB working tree. `data/maps` is 111 MB.
- Git LFS is not installed here (`git lfs` missing). The remote is GitHub.

Bake sizes:

- With today's formats the theatre bake is **14.3 GB** (zstd blobs do not delta-compress). That is about 24 min of extra clone at the measured local rate, ≥ 20 min of download at 100 Mbit/s.
- Every full rebake of a layer adds its whole size to history again. A style tweak adds 4.8 GB with today's formats, about 2 GB at the target.
- Even the ≤ 6 GB target is well past what plain git handles comfortably.

**Threshold:** plain git only while the committed bake is ≤ 500 MB **and** a typical rebake changes ≤ 200 MB. Above either, Git LFS.

**Recommendation:** Git LFS for `data/maps/*/bake/**` (`.gitattributes`: `data/maps/*/bake/** filter=lfs diff=lfs merge=lfs -text`) from the first committed theatre bake.

- The imported `suwalki` map's bake (about 7 MB) is below the threshold and can stay in plain git if the human prefers. One rule for all bakes is simpler, though, and is the recommendation.
- `lfs.fetchinclude` lets a dev machine fetch only the layer chunks it works on.
- GitHub's free LFS quota is 1 GiB of storage and 1 GiB a month of bandwidth. A theatre bake needs paid data packs (50 GB each). **The human decides on the quota before TASK-272b commits a theatre bake.**
- Until then 272b commits only the bake of the two reference areas: the `suwalki` map, and the layer chunks under the town contact cut. That is ≤ 4 layer chunks, about 0.5 GB with today's formats.

### 14. Hand-off

**Load-time targets.** Derived from the table: what the bake removes, minus what reading it costs.

| | `suwalki_battle` | town cut (`contact_battle`) |
|---|---|---|
| Today (TASK-266, Windows, RX 580, scene built) | 42.7 s | 65.6 s |
| `add_to` (sites, plan, drape, mesh, water, bridges) → read baked ribbons | 3.0 → 0.2 s | 13.2 → 0.6 s |
| Water shaping → read baked `ground` | ~2.0 → 0.1 s (headless ratio) | 4.1 → 0.2 s |
| Buildings setup (`BuildingSet.make`) → `building_attrs` | 0.2 → 0.05 s | 0.6 → 0.1 s |
| Chunk prebuild, building plans → baked tiles | ~0.5 → 0.1 s | 5.3 → 0.3 s |
| **Target after TASK-272b** | **≤ 39 s** | **≤ 50 s** |
| **Target after TASK-272c** | **≤ 38 s** | **≤ 45 s** |

What remains is outside this bake:

- engine and script start
- unit portraits: 8.2 s on the town
- the terrain coarse, fine and near ring plans
- GPU scatter setup (forest 2.4 s, tree lines 1.1–2.0 s)
- terrain macro 1.9 s
- the backdrop and ring
- warm-up

Candidates for later tasks: a portrait cache built at export, a tree-line bake, and the macro load share.

**TASK-272b** (ribbons + ground + framework) bakes:

- `ground`, `roads`, `water`, `bridges` (with the sites as data)
- rail ribbons, if they exist by then, by the `roads` rule

It builds:

- the framework: `BakeContainer`, `BakeLayers`, `BakeStore`, `tools/bake_map.sh` with `--changed` / `--jobs`, manifest, `bake_hashes.tres`
- the layer-frame and lattice snapping, and the affine vertical with shader lifts (decision 3)
- per-tile ribbon builders with centroid ownership and the dev live fallback (decision 7)
- the three `test_map_bake.gd` tests
- the LFS setup
- bakes of `suwalki` and the town's layer chunks (theatre after the human's quota decision)

Files: `data/maps/<map>/bake/{ground,roads,water,bridges}/chunk_<cx>_<cy>.efb`, `manifest.json`, `data/maps/bake_hashes.tres`.

**TASK-272c** (buildings) bakes:

- `building_attrs`, `buildings_near` (with flatten patches), `buildings`, `buildings_far`, `masks`
- `BuildingSet` from the attributes; `far_shadow_roofs` from the attributes
- the dev tuning loop (decision 12)
- compressed vertex attributes for buildings (≤ 2 GB)

Files: `data/maps/<map>/bake/{building_attrs,buildings_near,buildings,buildings_far,masks}/…`.

**Changes the task files and BACKLOG need:**

- **TASK-272b**
  - "Depends on": TASK-272a (done) and TASK-270. Make TASK-270 a hard dependency: it removes the town footway and service ribbons before the first bake, which saves bake size and time.
  - Answer its open questions from this ADR: baked pieces (decision 1), targets (table above), what stays runtime (road furniture, ADR 0042), chunk borders (decision 5).
  - Criteria:
    - each baked tile is byte-identical to its live build (fixture test)
    - Map build log `bake {…}` counts
    - load times measured on Windows against the targets
    - size table per layer
    - stale test green
    - dev warning and release refusal tested
    - rebake times recorded
  - **The Frame suite gate line**: "Frame suite: `tools/perf.sh --suite --compare` exits 0 on the target GPU (baked meshes must draw what the live build draws: same draws and triangles), then `--record`; commit `docs/perf/history.csv` and put the rows in Implementation notes."
- **TASK-272c**
  - "Depends on" stays TASK-272a and TASK-272b (it needs `ground` and the framework).
  - Answer its open questions:
    - all three LODs are baked; LOD0 is 61 % of the building bytes and gets compressed attributes
    - masks are baked bit tiles
    - the facade grammar stays in the shader; roles and style go into CUSTOM1 as today
    - size target ≤ 2 GB
  - Add the dev tuning loop criterion (≤ 5 s) and **the same Frame suite gate line**.
- **TASK-273** depends on TASK-272c (unchanged).
- **BACKLOG**: rows for 272b / 272c updated as above. Candidate ideas from the remaining load share (human's call): unit portrait cache, tree-line bake, macro load share.

## Consequences

- A battle on a baked map reads finished geometry. Load time drops by the ribbons, the ground conditioning and the building plans (−5 s battle, −21 s town after both tasks). The rest of the load is outside the bake and is named above.
- The ground becomes one shared, cut-independent surface, so a building, a road and a unit stand on the same heights in every cut. Per-cut vertical scaling stays, as a node transform.
- Changing a generator or a style `.tres` without rebaking fails `check.sh` (test 1) and, in dev, warns per chunk. Release cannot ship stale data.
- The repository gains GBs of binary data under LFS, with a quota cost the human has to accept. Until then only the reference areas are committed.
- Terrain meshes stay generated at runtime. The study shows they cannot be baked for the whole area: 156 GB near, 3 GB fine, for under 2 s of load.

## Appendix: Measurements

Measured 2026-12-17 on the dev machine (WSL2, 4 cores, 7 GB, Godot 4.5.1 headless) with `tools/spike/bake_measure.sh <suwalki_battle|contact_battle|layer> [--formats|--formats-only]`. Its `MEASURE {json}` line holds every number below.

The battle cut has 720 hexes, 66.4 km² of terrain lattice, 1 468 buildings and 115.6 km of road. The town cut (`contact_battle`) has 1 200 hexes, 100.3 km², 10 957 buildings and 823.3 km of road.

**Method:**

- "Bake time" is the work of planning every tile of a layer over the whole cut (not only the camera ring): one core, then all 4 cores (`WorkerThreadPool` group task).
- Sizes are `var_to_bytes` of the mesh arrays (raw) and zstd of those bytes.
- "Theatre" is extrapolated from both cuts per km² (terrain, water), per km of road (roads, bridges) or per building, and is the mean of the two cuts. The range across the two cuts is in brackets.
- The near terrain was measured on an even sample of 600 of the town's 4 814 chunks and scaled.
- The ground fit, masks and `ground` were measured on one core. Their all-cores time is estimated as ÷ 3.2, the measured speed-up of the LOD layers. They are marked *est.*
- "Load today" is the Windows / RX 580 number of TASK-266 and TASK-195a (Map build log, chunk prebuild, `FeatureRibbons.stats`) where one exists. GPU load times (far shadow, macro) cannot be measured headless. The rest is headless (`MapView.ring_stats`), marked *hl*.

| Layer | Battle: bake 1 core / 4 cores (s) | Battle: zstd (raw) MB | Town: bake 1 / 4 (s) | Town: zstd (raw) MB | Load today: battle / town (s) | **Theatre: bake 1 core / 4 cores (h)** | **Theatre: zstd (raw) GB** | Baked? |
|---|---|---|---|---|---|---|---|---|
| ground (water shaping) | 1.23 / – | est. 0.2 | 2.54 / – | est. 0.3 | hl 1.2 / 4.1 | 0.58 / est. 0.15 | est. 0.15 (0.31) | yes |
| roads (sites + plan + drape + mesh) | 4.21 / 2.20 | 3.14 (16.26) | 29.73 / 11.51 | 36.87 (209.83) | 2.7 / 12.9 | 2.51 / 1.14 | **8.96** (49.3) [6.8–11.2] | yes |
| water surfaces | 0.07 / 0.07 | 0.14 (0.78) | 0.02 / 0.02 | 0.07 (0.35) | 0.31 / 0.25 | 0.02 / 0.02 | 0.13 (0.73) | yes |
| bridges | 0.01 / 0.01 | 0.01 (0.05) | 0.02 / 0.02 | 0.02 (0.15) | 0.01 / 0.02 | < 0.01 | 0.01 (0.08) | yes |
| buildings LOD0 | 1.33 / 0.42 | 1.73 (9.97) | 10.87 / 3.11 | 12.55 (79.96) | ring only | 0.66 / 0.20 | **2.91** (17.7) | yes |
| buildings LOD1 | 0.57 / 0.22 | 0.91 (4.98) | 4.38 / 1.28 | 6.69 (40.01) | – / 3.6 (prebuild) | 0.27 / 0.09 | **1.54** (8.8) | yes |
| buildings far | 0.17 / 0.06 | 0.20 (1.21) | 1.30 / 0.41 | 1.28 (9.03) | – / 1.7 (prebuild) | 0.08 / 0.03 | 0.31 (2.1) | yes |
| ground fit | 0.61 / est. 0.19 | in attrs | 5.31 / est. 1.66 | in attrs | inside LOD plans | 0.31 / est. 0.10 | attrs est. 0.08 | yes (attrs) |
| buildings setup (`BuildingSet.make`) | 0.13 / 0.06 | – | 1.16 / 0.46 | – | 0.2 hl / 0.6 | 0.07 / 0.03 | (attrs) | yes (attrs) |
| masks near (0.5 m) | 0.93 / est. 0.29 | 0.10 (11.40) | 8.62 / est. 2.70 | 0.72 (19.50) | inside LOD plans | 0.49 / est. 0.15 | 0.17 (12.0) | yes |
| masks far (2 m) | 0.40 / est. 0.13 | 0.03 (0.71) | 3.43 / est. 1.07 | 0.16 (1.22) | inside LOD plans | 0.20 / est. 0.06 | 0.05 (0.75) | yes |
| terrain fine (8 units) | 4.81 / 1.37 | 2.09 (8.63) | 5.77 / 1.63 | 3.10 (12.94) | ring only | 1.72 / 0.49 | 2.98 (12.4) | no |
| terrain near (1 unit) | 152.84 / 45.48 | 109.77 (457.35) | 205.49 / 62.11 | 162.07 (691.27) | ring only | **57.7 / 17.3** | **156** (658) | no |
| terrain coarse | 0.64 / 0.18 | 0.22 (0.72) | 0.78 / 0.22 | 0.33 (1.06) | hl 0.18 / 0.22 | 0.23 / 0.07 | 0.32 (1.0) | no |
| grid lines | 0.18 / 0.09 | 0.15 (0.50) | 0.31 / 0.15 | 0.25 (0.86) | ring only | 0.08 / 0.04 | 0.23 (0.8) | no |
| far sun shadow (GPU) | not headless | – | not headless | – | 0.12 + 0.13 roof / 0.07 + 0.13 | – | 23.9 per sun (4 m R32F) | no |
| terrain far macro (GPU) | not headless | – | not headless | – | – / 1.9 | – | 191 (2 m), 64 (4 m) | no |
| **Baked set total** | 9.7 / – | 6.5 | 67.4 / – | 58.7 | 4.4 + prebuild / 23.2 | **5.2 / ~2.0** | **14.3** | |

**Shares of the baked set:**

| Layer | Size | Bake time, 4 cores | Load today, town |
|---|---|---|---|
| roads | **63 %** | **58 %** | **56 %** (12.9 of 23.2 s) |
| buildings (LOD0 / LOD1 / far / masks / attrs) | 35 % | 33 % | 25 % (prebuild 5.3 s + setup 0.6 s) |
| ground | 1 % | 8 % | 18 % (4.1 s) |
| water + bridges | 1 % | 1 % | 1 % |

If it were baked, the near terrain alone would be 90 % of all bytes (156 of 174 GB). That is the reason for decision 1.

**Today's map build headless** (`MapView.build`, ms):

| Cut | Map build | Water | Backdrop | Buildings | Tree lines | Forest ground | Ring shell | Ribbons (sites + roads + water + bridges) |
|---|---|---|---|---|---|---|---|---|
| Battle | 14 498 | 1 230 | 1 282 | 202 | 1 999 | 13 | 59 | 2 587 |
| Town | 23 353 | 2 538 | 738 | 959 | 1 144 | 17 | 67 | 11 823 |

Both have 0 ms theatre wait.

**Format candidates:** decision 2. The read is file → `ArrayMesh` ready to add. The writes are 17.5–43 ms (LOD1) and 48–819 ms (near terrain) for the same sets.

**Spike** (`tools/spike/bake_spike.sh`, layer `buildings` = LOD1, the cut `suwalki_tactical` (692, 682) 6 × 6 hexes, MapView build 7.4 s, densest tile (2, 2), 278 buildings, 9 804 vertices):

| Step | Result |
|---|---|
| Bake (plan + write) | 331 ms (325 + 6.2) |
| Live build of the same tile | 269 ms |
| Load (file → ArrayMesh) | 1.27 ms |
| File | 127 208 bytes (raw 577 492) |
| Compared with the live build | GPU surface buffers byte-identical, 8 decoded arrays, max diff 0.0: **identical to live build** |
| Simulated edit of `building_mass.gd` | stale: hash dc6a68164e9e in the bake, 86a0b9f99e74 now |
| Simulated edit of `building_styles.tres` | stale: hash dc6a68164e9e in the bake, 509542c2a867 now |
