# TASK-272a: Map bake at import (1/3) – study, ADR and measurement: semantic data + baked meshes, lean runtime

- **Status**: done
- **Layers**: tooling (importer / headless bake tool), core (data formats), presentation (loading)
- **Depends on**: – (soft: TASK-266, TASK-270)
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; ADR 0043; Implementation notes of TASK-195a, TASK-266
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

A battle loads by reading finished data, not by computing geometry. This task measures the cost, decides the bake design in an ADR and proves it with a throwaway spike; TASK-272b / 272c implement.

## Context

- Today the importer writes semantic data into the tactical layer chunks and every battle load recomputes the heavy geometry: town cut 65 s to "scene built" after TASK-266 (`FeatureRibbons.add_to` 13 s, chunk prebuild 9.2 s, buildings setup 0.6 s), `suwalki_battle` ~43 s; Vilnius terrain viewer drape did not finish in 8 min (TASK-266 notes).
- Existing pieces to reuse: `ChunkManager` / `ChunkLayer` streaming, `tools/layer_to_res.sh` (headless Godot tool writing `.res`), far bakes at load (`FarSunShadow` TASK-234, `TerrainMacro` TASK-235), `TASK-270` (town ribbon cuts) and `TASK-266` (`LatticeDrape`, `WorkerBlocks`) which also speed up the bake.
- Siblings: TASK-272b (ribbons + drape), TASK-272c (buildings + ground + style). TASK-273 builds on the baked style.

## Decisions

Dated 2026-12-16 (human):
- Bake everything that can be baked; runtime as lean as possible.
- No disk cache filled on first load; baked data ships with the game for the whole campaign area.
- Two formats from one import pass: (1) semantic data for `src/core/` / `src/ai/` (footprints, road graph, water, terrain, building attributes incl. `shop` / `amenity`), (2) baked meshes for the presentation (ribbons, drape, flattened ground, building masses, masks, style picks in vertex data). Raw OSM stays outside the game (only extract + date recorded).
- Runtime keeps only GPU camera-local scatter, LOD choice / culling and dynamic things (units, effects, destruction, weather, time of day).
- Split: study + ADR (this task), 272b ribbons, 272c buildings.

Dated 2026-12-17 (human interview):
- Scope: study + ADR + a throwaway spike (one chunk of one layer). No production bake framework.
- Bake runner: a headless Godot tool (like `tools/layer_to_res.sh`) runs the existing GDScript builders and writes baked meshes; the Python importer (`tools/import_map*.py`) keeps writing semantic data. One implementation per generator, no Python port.
- Stale guard: per-layer hash of generator sources + `.tres` style data stored in the bake; a `tools/check.sh` test fails when a bake no longer matches.
- Mismatch / missing bake at runtime: dev build computes live with a warning; release build refuses to start the battle with a clear message.
- Granularity: per tactical layer chunk, per layer, streamed through `ChunkManager`; compression decided by the study.
- Location: `data/maps/<map>/bake/`, committed in git (data size is not a constraint, load time is); Git LFS only if the study finds the clone painful.
- Far bakes (`FarSunShadow`, `TerrainMacro`) are measured; the ADR says bake or keep at runtime, with numbers.

## [ASSUMPTION]

- "Whole campaign area" = the Suwałki theatre map(s) under `data/maps/`; the study names the exact maps and chunk count it measured.
- Bake-time measurements run on the dev machine (WSL2); runtime load times on the target GPU machine, both stated in the table.
- The spike uses the layer with the simplest chunk-local input (study picks, e.g. building LOD1 or road ribbons of an interior chunk); chunk-border handling is analysed in the ADR with one border-crossing example, not fully built.
- Spike code is throwaway: lives under `tools/spike/`, is not wired into the game and may be deleted by 272b.
- Presentation code running inside a headless tool is acceptable if the ADR keeps `src/core/` and `src/ai/` pure; moving builders to a shared layer is decided by the study, not pre-judged.

## Acceptance criteria (testable)

- [x] Measurement table in the ADR (or an appendix next to it), one row per layer (terrain / drape, ribbons, water, bridges, buildings LOD0 / LOD1, ground fit, masks, far sun shadow, terrain far macro): bake time (s, 1 core and all cores), runtime load time today (s, from `ChunkManager.stats()` / Map build log), data size (MB raw and compressed) for the whole campaign area with today's generators; the dominating layers are named with their share of the total.
- [x] ADR `docs/adr/0044-map-bake-at-import.md` (next free number) exists, status accepted, and decides each point with a number or a rule: file format + compression (measured size and read time per candidate), file naming per chunk / layer, and how `ChunkManager` streams it.
- [x] ADR states chunk-border handling for ribbons / drape crossing chunks (ownership, overlap or stitch rule) and demonstrates it on one border-crossing example from the spike or the real map.
- [x] ADR defines for each layer exactly which files enter the hash (generator `.gd` sources incl. shared helpers, `.tres` style data, shader / constant files if they affect geometry) and states the hash function and where it is stored in the bake.
- [x] ADR defines rebake invalidation per layer (chunk's map data, neighbour chunks for ribbons / drape, generator hash, style data) and the incremental + parallel rebake design, with a measured or estimated full-rebake time of the campaign area (target proposal: minutes, not hours).
- [x] ADR defines the `tools/check.sh` stale-bake test (what it hashes, runtime in s, fixture bake for CI if the real bake is too big to check) and the runtime policy: dev = live build + warning naming the layer and chunk, release = refuse with a clear message.
- [x] ADR lists which runtime builders become bake-only code, how the headless tool shares code with presentation (allowed in tool vs. moved to a shared layer; `src/core/`, `src/ai/` stay pure), and where bake format code lives.
- [x] ADR decides the far bakes: `FarSunShadow` and `TerrainMacro` baked or kept at runtime, each with measured load time and size.
- [x] ADR states the dev tuning loop: a dev preview re-baking only around the camera with the same code, target latency in seconds, and whether it belongs to 272b / 272c.
- [x] Git size: total bake size (MB), clone / checkout impact (MB, s on the dev machine), and a recommendation on Git LFS (only if clone gets painful, threshold stated).
- [x] Spike: `tools/spike/bake_spike.sh` bakes ONE chunk of ONE layer with the headless Godot tool, loads it back and reports the result identical to the live build (same vertex count, same arrays byte-for-byte or max diff 0); numbers (bake ms, live build ms, load ms, file bytes) are in Implementation notes. A deliberately changed generator source or style `.tres` makes the stale check in the spike report a mismatch.
- [x] Hand-off in the ADR: for TASK-272b and TASK-272c a list of what each must bake, the data files / format it uses, plus a load-time target proposal in seconds for the Suwałki battle (today ~43 s) and the town cut (today ~65 s), derived from the table (the share that remains: GPU scatter, units, portraits, terrain coarse).
- [x] Hand-off names the changes TASK-272b / 272c / BACKLOG need (dependencies, criteria, the Frame suite gate line, which both must carry).
- [x] The spike adds no battle-scene drawing change (study only); `tools/check.sh` passes.

## Playtest (for the human)

1. Read the ADR and the measurement table; check that the layer shares add up and the 272b / 272c scopes are acceptable.
2. Run `tools/spike/bake_spike.sh`: expect the bake, the load and the line "identical to live build" with the numbers, and a reported mismatch after touching a generator source.
3. Nothing to check in the game window.

## Player manual

None (load time only).

## Out of scope

- A runtime cache filled on first load (rejected).
- The bake implementation (TASK-272b, TASK-272c) and any production bake framework.
- Terrain / vegetation GPU scatter changes.
- Frame suite gate: no drawing change here; TASK-272b / 272c must carry it.

## Implementation notes

Done 2026-12-17. ADR: `docs/adr/0044-map-bake-at-import.md`. Its appendix has the full measurement table and the method. Throwaway tools are in `tools/spike/`, not wired into the game, and TASK-272b may delete them:

- `bake_measure.sh` / `bake_measure_main.gd`: per-layer bake time on 1 and 4 cores, sizes, format candidates, whole-layer stats.
- `bake_spike.sh` / `bake_spike_main.gd`: the spike.

**Measured** (dev machine, WSL2, 4 cores, Godot 4.5.1 headless):

- The two battle cuts:
  - `suwalki_battle`: 720 hexes, 66 km², 1 468 buildings, 116 km of road.
  - Town `contact_battle`: 1 200 hexes, 100 km², 10 957 buildings, 823 km of road.
- The whole layer `suwalki_tactical` (121 chunks, about 95 500 km²): 2 507 367 buildings and 249 047 km of road runs.

**Extrapolated to the theatre** (today's code and formats):

- The baked set is 14.3 GB zstd and takes 5.2 h on one core or about 2.0 h on 4 cores.
- Roads dominate: 63 % of the size, 58 % of the bake time and 56 % of today's town load cost (12.9 of 23.2 s).
- Buildings are 35 % of the size and 33 % of the bake time.
- The near terrain would be 156 GB and the fine terrain 3 GB, so terrain meshes are not baked.
- Runtime load numbers come from TASK-266 / TASK-195a (Windows, RX 580). GPU bakes cannot run headless.

**Spike** (`tools/spike/bake_spike.sh`, about 33 s; layer `buildings` = LOD1; cut `suwalki_tactical` (692, 682) 6 × 6 hexes; densest tile (2, 2), 278 buildings, 9 804 vertices; output in Godot's `user://bake_spike/`):

| Step | Result |
|---|---|
| Bake | 331 ms (plan 325 + write 6.2) |
| Live build | 269 ms |
| Load (file → ArrayMesh) | 1.27 ms |
| File | 127 208 bytes (raw 577 492; format `zstd(var_to_bytes(ArrayMesh._surfaces))`) |
| Comparison | GPU surface buffers byte-identical, decoded arrays max diff 0.0 → "identical to live build" |
| Stale check | SHA-256 over the 22 generator / style files of the layer. A simulated edit (`SPIKE_STALE=<path>`) of `building_mass.gd` or `building_styles.tres` reports `Stale bake: layer buildings chunk (2, 2) – hash dc6a68164e9e in the bake, 86a0b9f99e74 / 509542c2a867 now` |
| Border example | 2 040 of 734 563 road triangles (0.28 %) straddle an 8-unit chunk border, owned by centroid |

Timings vary between runs: a review run under load measured bake 547 ms / live build 786 ms. The byte-identical result is stable. The stale edit is simulated (`SPIKE_STALE` adds a marker to the hash input, no file is changed); the Godot `major.minor` that ADR decision 7 adds to the hash is not in the spike's hash.

**ADR decisions, in short:**

1. **What is baked**, per map (`suwalki_tactical`, `suwalki`): `ground` (the water-conditioned ground, 25 m), `roads`, `water`, `bridges`, `building_attrs`, `buildings_near` / `buildings` / `buildings_far`, `masks`.
2. **Not baked**: terrain meshes (near 156 GB), grid lines, GPU scatter, `FarSunShadow` (23.9 GB per sun direction; the sun is runtime state; 0.07–0.25 s at load) and `TerrainMacro` (191 GB at 2 m; depends on quality and look; 1.9 s at load).
3. **Format**: `data/maps/<map>/bake/<layer>/chunk_<cx>_<cy>.efb`. Each container has a header (magic, version, generator hash, Godot `major.minor`, tile grid) and an index (tile, offset, sizes, input hash). The blobs are zstd GPU surfaces. It was the smallest and fastest of five measured candidates. Containers are split above 50 MB.
4. **Frame**: one layer frame and lattice for bake and cuts (the lattice origin is snapped to the 8-unit grid). Baked y is in metres, and the cut's affine vertical is applied as the node transform. The lifts move into shaders. Cuts read the baked ground, so the ground no longer depends on the cut.
5. **Streaming**: baked `ChunkLayer`s read tiles on workers. Ribbons are read over the whole cut behind the loading screen.
6. **Chunk borders**: ribbons and water are built per tile from the same global pieces plus a 30 m margin, and each tile keeps the triangles whose centroid is inside it. Buildings belong to the tile of their centroid and may overhang. Masks are exact per 256 m tile.
7. **Stale guard**: SHA-256 per layer over explicit file lists in the ADR table, stored in every header, in `manifest.json` and in `data/maps/bake_hashes.tres` (for release builds). Per-tile input hashes drive `tools/bake_map.sh --changed`, one Godot process per layer chunk. Full rebake today is estimated at about 2.0 h on 4 cores; the target is ≤ 30 min on 8 cores. A style tweak takes about 21 min today; the target is ≤ 5 min.
8. **check.sh**: `test_map_bake.gd` with three tests: header/hash match (< 1 s), hash-list closure, and a fixture tile that must stay byte-identical. Dev builds a stale chunk live with a warning naming the layer and chunk; release refuses with a message.
9. **Builders** stay in `src/presentation/`, run by the headless tool. Format code goes in `src/presentation/bake/`. `src/core` and `src/ai` stay pure.
10. **Dev tuning loop** (watch → invalidate the ring → live rebuild, optional write-back): ≤ 5 s, owned by TASK-272c.
11. **Git**: today a local clone takes 54 s (525 MB `.git`). With the bake ≫ 500 MB / 200 MB per rebake, the ADR recommends Git LFS for `data/maps/*/bake/**`. LFS is not installed on this machine. The GitHub LFS quota needs the human's decision. Until then only the reference areas are committed.
12. **Load targets**: `suwalki_battle` 42.7 → ≤ 39 s after 272b and ≤ 38 s after 272c; town 65.6 → ≤ 50 s and ≤ 45 s. The rest of the load is outside the bake: portraits 8.2 s, scatter, macro 1.9 s, terrain rings, engine.
13. **Hand-off**: the changes for TASK-272b / 272c / BACKLOG, including the Frame suite gate line both must carry, are listed in ADR decision 14.

**Not measured:** runtime load on the target GPU (Windows) for the baked path, and the GPU bakes (far shadow, macro). No `RenderingDevice` headless; the existing TASK-266 / TASK-195a numbers are used. The `ground` raster size is estimated, not measured (25 m uint16). The all-cores time of the fit, masks and ground is estimated at ÷ 3.2.

No battle-scene drawing change, no new event type, no change to the game code. `tools/check.sh` passed (4007 fast tests, 0 failed; lint clean; tool tests passed).
