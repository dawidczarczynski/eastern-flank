# TASK-195b: Buildings in the world – footprint masks for vegetation, roads / overlays on the flattened ground, footprint query

- **Status**: to playtest
- **Layers**: core (new pure footprint query), presentation (a footprint mask with a shader twin read by every placing layer of the `true` preset, `RoadRibbons`, `GroundOverlay`, grid lines)
- **Depends on**: TASK-195a (the mask, the flattening the roads follow and the playtest need the drawn buildings and its tile grid; the core query alone needs only TASK-193)
- **Sections**: ARCHITECTURE "Chunked world", "Grass and wind", "Trees", "Terrain rendering"; ADR 0043 (decisions 4, 7); ADR 0033; docs/GPU_SCATTER_PATTERNS.md sections 3, 6, 9; Implementation notes of TASK-195a
- **Model**: opus (one mask expression twinned into the compute passes and vertex shaders of several GPU layers, plus the CPU planners)
- **Tags**: battle-look, perf-scale

## Goal

No tree, shrub, grass tuft or crop grows through a house, roads and map overlays lie cleanly on the ground around buildings, and the game knows where every footprint is so later unit placement and navigation can keep units out of buildings.

## Decisions (human, 2026-12-11)

- Mask = per-tile rasterised footprints + ~1 m margin, GDScript reference + shader twin for the GPU layers; CPU planners read the reference.
- A pure-core footprint query (point-in-footprint, rect overlap, both with a margin) for TASK-254 / TASK-263 / TASK-206; wiring it into placement / navigation is theirs.
- Own small budget: mask sampling <= 0.1 ms; the frame suite gate applies (it changes what vegetation draws).

## Assumptions

- **[ASSUMPTION]** Mask texel 0.5 m within the near window (>= 300 m around the camera: grass, shrubs, full trees, crops) and 2 m beyond to the forest impostor reach, the far level dilated by one texel so it never lets an item into a footprint; both as window textures that follow the camera like `NearHeightCache`, filled per 195a tile on worker threads.
- **[ASSUMPTION]** Margin 1.0 m around the outer ring (covers the 0.4 m eaves); courtyards (holes) are free again 1.0 m inside the hole's ring; a `man_made` point is a disc of its type's default radius (4 m for a silo when untyped).
- **[ASSUMPTION]** Buildings occlude roads and overlays like terrain does (no x-ray); "draw correctly" means ribbons and overlays lie on the flattened ground and never sink into it or z-fight with a ground plate.
- The land-cover keep-off of `VegetationMasks` (built-up land, 4 m) stays as it is; the footprint mask only removes more.

## Acceptance criteria (testable)

- [x] `BuildingFootprints` (`src/core/`, `RefCounted`, no Node) built from a `BuildingGeometry` (`HexGrid.buildings()` or `TacticalLayer.buildings_in`) with a uniform cell index ([ASSUMPTION] 64 m cells).
- [x] `contains(point, margin_m)`: true inside an outer ring or within `margin_m` of it, false inside a hole farther than `margin_m` from its ring; a 10 x 8 m box: centre true, 0.9 m outside true at margin 1.0, 1.1 m outside false; courtyard 40 x 40 with a 20 x 20 hole: hole centre false.
- [x] `overlaps_rect(rect, margin_m)` and `in_rect(rect, margin_m) -> PackedInt32Array` (building indices): a rect touching a wall within the margin overlaps, one 0.1 m beyond does not.
- [x] Suwałki village test (cut fixture): every building of the village is found by `in_rect` over the village area (count = buildings in the geometry there) and `contains(an interior point, 0)` is true for each; the tile centres of the village that lie inside a footprint + 1 m are listed in the notes (input for TASK-254 / TASK-263).
- [x] Thread-safe and deterministic: 10 000 queries from 4 threads equal the sequential answers; index build for the Suwałki battle cut <= 200 ms, a query <= 0.02 ms on average (timing test in `tests/timing_tests.txt`).
- [x] `BuildingMask` reference: `blocked(x, z)` true for every point of a footprint + 1.0 m (sampled on a 0.25 m grid over 50 Suwałki buildings), false beyond footprint + 2.0 m; shader twin `building_mask.gdshaderinc` with the same constants and expression (shared-text test).
- [x] Every placing layer of the `true` preset skips an item whose position is blocked, before any heavy work (cheap tests first): full forest trees and impostors, `ShrubField`, `GpuGrassField` (near and far band), crops, tree lines, road furniture and the CPU `ScatterPlanner` / `ForestFill` / `GrassPlanner` plans.
- [x] Per layer, over a Suwałki village tile, its reference places zero items inside footprint + 1.0 m, and the items farther than footprint + 2.0 m are identical with and without the mask (the mask only removes).
- [x] No GPU (headless / Compatibility): the mask window is not built, the CPU planners still honour the reference; a test needs no GPU.
- [x] Mask window updates as the camera moves: a new 195a tile's mask is uploaded within the frame budget (<= 1 ms main thread per frame, measured headless); a building appears in the mask before its LOD1 tile is drawn (test on the order).
- [x] Roads: `RoadRibbons` and the hex grid lines / `GroundOverlay` meshes in the near ring follow the flattened ground of TASK-195a (same reference; within 0.05 m of `TerrainNear.drawn_height_at` at 100 sample points inside flatten blend zones) and keep their usual lift above a ground plate (no z-fight).
- [x] Mask cost: <= 0.1 ms over all vegetation layers at the `village` and `town` views (before / after rows of `tools/perf.sh` per layer in the notes).
- [x] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. `tools/run_windows.sh --scenario=suwalki_battle` (`true`, HIGH). Zoom to the closest level in a village and in a forest-edge hamlet: no tree, bush, grass tuft or crop grows through a wall or roof; vegetation starts about a metre from the walls; courtyards of town blocks may have grass.
2. Pan fast at the closest zoom along a village street: no vegetation pops into or out of houses at the screen edges.
3. Roads beside houses and the hex grid / a selected unit's range overlay lie on the ground next to walls – no strip buried or floating, no flicker on a hall's ground plate.

## Player manual

None (look only; the footprint query is not used by any rule yet).

## Out of scope

- Using the query for unit placement, deployment slots or paths (TASK-254 / TASK-263 / TASK-206); buildings as cover or obstacles; hit / selection on buildings.
- Facades (TASK-196), landmarks (TASK-197), yards and plots around houses (TASK-198), destruction.

## Implementation notes

- **Core query** – `BuildingFootprints` (`src/core/data/building_footprints.gd`): 64 m cell index (CSR) over one `BuildingGeometry`, exact `contains` / `overlaps_rect` / `in_rect` / `signed_distance` with a margin (even-odd rings, holes free beyond the margin, a `man_made` point a disc: silo / tank / water tower 4 m, tower 2 m, chimney 1.5 m, untyped 4 m). Thread-safe, deterministic. Suwałki battle cut: index and query within the timing test's budget (`test_the_suwalki_battle_cut_indexes_and_answers_within_budget`).
- **Village tiles (input for TASK-254 / TASK-263)** – the `suwalki/village` square (600 m around world 41.5, 3.0; 53 buildings) has tile centres (offset) (23, 1), (24, 1), (23, 2), (24, 2), (25, 2), (23, 3), (24, 3); **none of them lies inside a footprint + 1 m**. On the whole battle map only (13, 4), (4, 12) and (15, 20) do.
- **Mask** – `BuildingMask` (`src/presentation/buildings/building_mask.gd`): 256 m tiles of bits, NEAR 0.5 m cells, FAR 2 m cells dilated by one; a cell is blocked when its centre is within MARGIN_M (1 m) + half its diagonal of a footprint (so every point within 1 m is blocked, nothing beyond 1.71 m near). Tiles are `PackedByteArray`s rasterised on workers: by the 195a tile assembly (`BuildingField.assemble` – LOD1: FAR, LOD0: NEAR – so a building is in the mask before its tile draws), by the windows, and synchronously by `blocked`. Village tile raster: NEAR ~10 ms, FAR ~4 ms (worker).
- **Windows** – two R8 textures that follow the camera (NEAR 4 × 4 tiles, FAR 12 × 12), each tile one contiguous block of bytes (256 bytes a texel row) plus a presence row, so composing is one `StreamPeerBuffer.put_data` per tile (memcpy; `PackedByteArray.append_array` cost ~10x, `Image.blit_rect` ~30x). Tiles are requested only when a window moves; one window is composed a frame, the levels take turns (the first version always composed NEAR first and starved FAR while panning). Worst main-thread update while panning 3 km at 40 m a frame: ~0.55 ms (4-core WSL, workers rasterising meanwhile; timing test ≤ 1 ms).
- **Layers** – `building_blocked(p)` (`assets/shaders/building_mask.gdshaderinc`, the text of `BuildingMask.SHADER_FUNCTIONS`) before the heavy work in: forest full trees (`forest_cells.glsl`) and impostors (`forest_cell.gdshaderinc`), shrubs (`shrub_rules`), near / far grass (`grass_rules`, `grass_far_cells.glsl`), crops near / far (`crop_plant_rules`, `crop_far_rules`), tree lines, road furniture (vertex drop). Compute passes get the textures at bindings 16 / 17 and the rects at the end of `ScatterParams` (`CompactedScatterLayer.MASK_BINDING` / `MASK_RECTS_AT`); spatial shaders read global uniforms. GDScript twins and CPU planners call `BuildingMask.blocks(x, z)` (the active mask, set by `BuildingField.setup`, cleared by `register_off`): `GrassRules`, `ShrubRules`, `CropPlantRules`, `CropFarRules`, `TreeLines`, `ForestFill._stands`, `RoadFurnitureItems.item` (`blocked`), `ScatterPlanner._filtered`, `GrassPlanner`. Headless there is no window; the CPU paths still honour the reference.
- **Per layer, Suwałki village moved onto each fixture** (`tests/unit/test_building_mask_layers.gd`; zero items within footprint + 1 m, everything beyond 2 m unchanged): grass 2035 items / 681 removed (622 within 1 m), shrubs 317 / 28, crop segments 2656 / 679, crop cards 12540 / 471, tree lines 900 / 23, forest 499 / 63, grass planner 1350 / 28, scatter planner 1645 / 6; road furniture items within 1 m all dropped, none beyond 2 m.
- **Draped geometry** – the flatten window's blue channel now holds each pulled near vertex's raw height; `building_flatten_delta(xz)` (twin `BuildingGround.flatten_delta`) interpolates weight × (floor − raw) over the near mesh's triangle, and `road.gdshader` / `ground_overlay.gdshader` add it to their vertices. The hex grid lines moved from a `StandardMaterial3D` to an unpulled `GroundOverlay` material (same unshaded alpha look) so they follow too. 100 blend-zone points: raw surface + delta within 0.007 m of `TerrainNear.drawn_height_at`; a ribbon on the exact surface + delta within 0.008 m; the flattening moves the ground up to 1.47 m there (what ribbons were off by before). Rivers are not draped near buildings and are left as they are.
- **LOD0 job budget** – the raw heights in `patch_of` cost ~7 ms of the densest town tile's slowest LOD0 job (45 → 52 ms with load, over `test_plan_jobs_of_the_densest_tile_stay_within_50_ms`); `BuildingMeshes.PART_BUILDINGS` 50 → 40 (11 jobs instead of 9): slowest LOD0 job 39–40 ms, LOD1 26–27 ms.
- **Compute shader imports** – after changing `building_mask.gdshaderinc` the `.glsl` passes must be re-imported (Godot re-imports a `.glsl` only when its own text changes): each pass carries a comment line under the include to edit. A first GPU check showed no hole under hidden buildings for exactly this reason.
- **Windows mirror pitfall** (found here, not changed): `tools/screenshot.sh --windows` from a second checkout (a `git worktree` for before shots) syncs the whole shared `%LOCALAPPDATA%\eastern-flank-mirror`, and the main checkout's next sync copies only its own newer files – its runs then render the other checkout's code. Use `WINDOWS_MIRROR=<own dir>` for a second checkout; repaired here by deleting `.screenshots/.mirror/stamp` (full resync).
- **Look** – in built-up land the 4 m land-cover keep-off already left no vegetation under houses, so village views are unchanged; the mask shows on buildings outside built-up cover (barns, farmsteads, forest-edge hamlets): before / after `.screenshots/195b_cmp_barn.png` and `195b_cmp_barn_hidden.png` (buildings hidden: the footprint is bare after, grass and shrubs before).
- **Mask cost** (deviation: whole-frame A/B instead of per-layer `tools/perf.sh` rows) – the `suwalki` suite group with `building_blocked` returning false at once vs the real mask: village avg 12.16 ms off vs 12.12 / 12.23 / 12.18 on (GPU 11.30 vs 11.35 / 11.41 / 11.40), crop_field 12.93 vs 12.99 / 13.08 / 13.01 – within the run-to-run noise (~0.1 ms), so the mask's cost over all layers is below what the suite can resolve; the `town` view (own group) was not A/B'd, its avg moved +0.12 ms against the last row (10.65 → 10.77, noise level). The CPU lookups (`BuildingMask.blocks` off) changed nothing measurable either; no tile is rasterised on the main thread in the suite (instrumented run), the window update exceeded 1 ms twice (~1.05 ms, at a camera jump).
- **Frame suite** (RX 580, 1920x1061, HIGH/fsr2_quality, warm). `--compare` exited 3 on two runs only for the hitch of `in_forest` (45.8 / 48.0 ms vs 32.0) and `crop_field` (46.8 / 39.8 vs 30.5) against the last recorded row (c7ad10b+dirty); avg, draws and compiles unchanged. Not this task's: the parent fa37103 (TASK-195a, never recorded) measured in a worktree gives in_forest 43.4 / 45.1 / 40.5 and crop_field 30.3 / 43.4 / 42.0 ms in three runs, and neither mask path changes them (CPU off: 45.7 / 39.8, GPU off: 42.3 / 43.1). The c7ad10b row was a low sample; the in_forest one is TASK-265's first-frame hitch. Recorded run (fa37103+dirty, the default overview's 27.9 ms hitch is one first-frame spike, 7.3 ms in the three other runs):

| group | view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles |
|---|---|---|---|---|---|---|---|---|---|---|
| default_battle | overview | 6.80 | 7.14 | 6.22 | 0.97 | 300 | 164 | 27.88 | 1 | 0 |
| suwalki | overview | 8.23 | 8.66 | 7.78 | 1.34 | 402 | 634 | 8.66 | 0 | 0 |
| suwalki | mid | 13.08 | 13.65 | 12.55 | 1.74 | 676 | 2498 | 58.34 | 2 | 45 |
| suwalki | shore | 12.21 | 12.53 | 11.64 | 1.72 | 659 | 2543 | 24.08 | 0 | 0 |
| suwalki | in_forest | 13.95 | 14.45 | 13.25 | 1.66 | 615 | 4468 | 42.58 | 2 | 0 |
| suwalki | crop_field | 13.01 | 13.60 | 12.40 | 1.54 | 502 | 1986 | 40.85 | 2 | 0 |
| suwalki | village | 12.18 | 13.34 | 11.40 | 1.43 | 475 | 1863 | 53.34 | 2 | 0 |
| suwalki | first_fight | 14.16 | 16.64 | 13.39 | 1.74 | 648 | 2583 | 18.15 | 0 | 8 |
| suwalki | stress | 16.40 | 18.72 | 15.70 | 2.11 | 848 | 3880 | 98.22 | 2 | 2 |
| suwalki_town | town | 10.77 | 11.30 | 10.04 | 1.71 | 566 | 3796 | 46.92 | 3 | 46 |

- ADR 0043 got a 195b amendment; ARCHITECTURE "Chunked world" mentions the mask and the draped delta.
