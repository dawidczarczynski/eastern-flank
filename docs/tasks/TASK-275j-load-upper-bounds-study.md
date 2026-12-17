# TASK-275j: Terrain load time – upper bound of each stage (study)

- **Status**: done
- **Type**: study (measurement only, no code kept)
- **Layers**: presentation (map build, chunk prebuild, foliage plans), tooling (measurement)
- **Depends on**: TASK-275a, TASK-275b
- **Sections**: Implementation notes of TASK-275a and TASK-275b; docs/GPU_SCATTER_PATTERNS.md
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

Find out how much each big load stage can really save. Each stage is switched off in turn and
"scene built" is measured again. 275a / 275b cut stages one by one and gained less than planned,
because the work moved to other stages that share the same 4 cores. The study names the 2–4 changes
that together reach **≤ 30 s on every reference hex** on the target machine (i5-2500K, 4 cores,
RX 580).

## Acceptance criteria (testable)

- [x] Every big stage has a measured upper bound: "scene built" with the stage skipped or
  stubbed, on Suwalki 47:45 and Vilnius 64:17. The combinations and the floor are measured on the
  town too.
- [x] It is settled whether the equal `plan scatter` / `plan trees` worker times are duplicated work.
- [x] Every stage above ~1 s is classified as (a) first frame near the camera, (b) far / could
  stream, or (c) a CPU per-element loop that belongs on the GPU. The hot loops are named with
  file:line and element count.
- [x] A recommendation of 2–4 changes, each with its measured upper bound and a rough size.

## Playtest (for the human)

None (study).

## Player manual

None.

## Out of scope

Implementing any of the changes. The throwaway skip switches were not committed.

## Implementation notes

### Method

- Throwaway `LOAD_SKIP=<names>` switches. They lived in an isolated worktree and were never
  committed. The diff is kept outside the repository.
  - `veg`: quality `foliage` off. This removes every vegetation stage: forest / shrub / shore
    mask jobs, forest shell, tree lines, forest, GPU shrubs, grass, crops, and the `scatter` /
    `trees` chunk layers.
  - `tree_lines`.
  - `sites`: no bridge sites.
  - `clearance`: `FeatureRibbonPlanner.is_clear` always returns true, so the index is never built.
  - `ribbons`: no `FeatureRibbons.add_to`, no road layer.
  - `terrain_coarse`.
  - `macro`: no terrain macro wait.
  - Any chunk layer id: the layer is registered disabled.
- Measured on the Windows Godot through `tools/screenshot.sh` with `SCREENSHOT_SCENE=terrain_view`,
  which is what `tools/load_time.sh` runs, but without `SCREENSHOT_ROAD_RING`. The run used its
  own Windows mirror and was serialised with the main checkout's render lock. Each run waited
  until no WSL process used more than 30 % CPU, because parallel agents were running tests.
- Single runs. Base 47:45: 57.64 / 61.91 / 58.77 s (median **58.8**). Noise is about ±2 s, so
  savings below ~3 s are not significant.
- The `clearance` run at 47:45 hit the 240-frame terrain macro cap: 11.1 s instead of 1.4 s
  (TASK-275d). Its corrected total is about 60.9 s.
- Engine start is not part of "scene built": `engine + scripts` takes 14.3 s in every screenshot
  run. In the game it is paid once, at the menu.

### 1. Upper bounds ("scene built", s; Δ against the base; stage = the stage's own ms)

| Switch (what is gone) | 47:45 | Δ | stage's own time | Vilnius 64:17 | Δ | stage's own time |
|---|---|---|---|---|---|---|
| base | 58.8 | – | | 123.0 | – | |
| `sites` (bridge sites) | 57.8 | −1.0 | 2.7 s main | 123.5 | +0.5 | 6.7 s main |
| `clearance` (ribbon index + every is_clear) | ~60.9¹ | +2 | 4.9 s main + 5.6 s filter [w] | 102.0 | **−21.0** | 10.9 s main + 20.0 s filter [w] |
| `terrain_coarse` | 58.6 | −0.1 | 2.7 s | 124.1 | +1.0 | 3.2 s |
| `tree_lines` | 53.7 | −5.1 | 4.0 s | 118.8 | −4.3 | 5.4 s |
| `macro` (terrain macro wait) | 58.3 | −0.5 | 1.4 s | – | – | 1.4 s |
| layer `terrain` + `terrain_near` | 55.4 | −3.4 | 12.4 s [w] | 118.5 | −4.6 | 15.3 s [w] |
| layer `road_ribbons` | 55.6 | −3.1 | 15.7 s [w] | 104.9 | **−18.1** | 77.2 s [w] |
| layers `buildings*` | 56.5 | −2.3 | 9.2 s [w] | 112.3 | −10.7 | ~43 s [w] |
| layers `scatter` + `trees` | 48.1 | **−10.7** | 20.3 + 26.1 s [w] | 95.3 | **−27.7** | 55.6 + 66.5 s [w] |
| `veg` (all vegetation) | 30.6 | **−28.2** | | 68.7 | **−54.4** | |
| all layers except terrain | 40.4 | −18.4 | prebuild 21.9 → 3.3 s | 62.0 | −61.0 | prebuild 65.6 → 4.0 s |
| `veg` + roads + buildings layers | 22.0 | −36.8 | | – | | |
| **floor** (everything above off) | **13.2** | −45.6 | | **17.5** | −105.5 | |

Town (base 36.2 s): `veg` 18.1 (−18.1), all layers except terrain 26.1 (−10.1), floor **8.2**
(−28.0).

¹ The macro cap hit during this run. On 47:45 the work only moves: the road centrelines the index
primed are planned later in `ribbons` (+2.3 s), and `parcels_apply` waits for the shrub masks
anyway. On Vilnius the 20 s of ribbon filtering in the foliage plans dominates (see 2).

**What the floor still costs** (47:45 / Vilnius / town):
- Cover colour raster: 1.7 / 1.6 / ~1.6 s.
- `water_terrain`: 1.3 / 2.1 s.
- Ground material water field: 3.4 / 3.4 s. Nothing runs beside it here, so its wait shows in full.
- `buildings`: 1.5 / 3.2 s.
- `grid_and_furniture`: 1.4 / 3.1 s.
- Far shadow: 1.5 / 1.8 s.
- Backdrop: 0.7 s.

**Why single stages gain less than their own time.** The load is CPU-throughput-bound on 4
cores:
- The chunk prebuild wall time is about (summed worker plan time) / 4. At 47:45 that is
  85.7 s / 4 ≈ 21.9 s, and the prebuild wall is 21.9 s.
- The map build's main thread waits for the vegetation worker jobs: shrub masks 12.5 s, forest
  mask 9.5 s, forest shell 5.5 s, lake shores 2.2 s. It waits in `parcels_apply` (`clip_parcels`
  joins the shrub base masks) and in `forest`.
- So removing a serial main-thread stage such as `sites` or `terrain_coarse` only lengthens that
  wait: about 0 s gained. The work has to leave the CPU, or leave the load.

### 2. Duplicated work: `plan scatter` ≈ `plan trees` is one plan plus a sleeping thread

`FoliageChunks.source()` (src/presentation/foliage_chunks.gd:114-153) computes one ScatterPlanner
plan per chunk for both layers. Both layers' jobs for a chunk are in the same batch, so they
usually run at the same time. The second job then loops `OS.delay_usec(500)` until the plan is
ready.

Instrumented at 47:45:

| | 47:45 | Vilnius | town |
|---|---|---|---|
| summed waiting of the second layer | 20.3 s | 55.6 s | 12.3 s |
| real planning, in `plan trees` | 26.1 s | 66.5 s | 15.7 s |

So `plan scatter` is almost all sleep. That sleep **holds a pool thread**: the pool is full
(85.7 s of summed worker time in 21.9 s × 4 threads), but 23 % of that capacity sleeps. That is
about 5 s of prebuild wall time at 47:45 and about 14 s at Vilnius. The `scatter` layer's own
output is only rocks: 20 at 47:45, 15 at Vilnius, 0 in the town.

Real cost of the shared plan per item kind (seconds of worker time; 85 chunks, 1 200 hexes):

| | 47:45 | Vilnius | town |
|---|---|---|---|
| generate open-land trees | 0.85 | 1.39 | 0.52 |
| generate bushes + rocks (bushes dropped afterwards) | 1.95 | 2.99 | 1.17 |
| generate edges: ground cover, young edge trees, edge shrubs (dropped) | 1.41 | 2.08 | 0.96 |
| generate meadow scrub (dropped) | 0.05 | 0.04 | 0.06 |
| **filter: building mask** `BuildingMask.blocks` | **11.86** | **33.03** | **7.70** |
| **filter: ribbons** `FeatureRibbonPlanner.is_clear` | **5.60** | **20.04** | **2.09** |
| filter: parcels | 0.15 | 0.16 | 0.11 |
| hedge trees / riparian alders / OSM tree features | 0.32 / 0.71 / 0.23 | 0.23 / 1.59 / 0.06 | 0.28 / 0.80 / 0.33 |
| `TreeField.plan_chunk` | 2.96 | 4.82 | 1.63 |
| candidates → trees kept / shrubs planned and dropped | 19 636 → 10 302 / 4 831 | 27 679 → 14 204 / 6 122 | 14 018 → 7 308 / 3 795 |

**72–80 % of the foliage plan is the two point filters.**

- `BuildingMask.blocks` costs 0.6 ms per point at 47:45 and 1.2 ms at Vilnius. Its first query in
  a 256 m tile rasterises that tile's 0.5 m NEAR raster (512 × 512 cells) in GDScript:
  src/presentation/buildings/building_mask.gd:262 `tile_bits` → `raster` :310. It does so for the
  whole build ring, only to test about 20 000 points. Two threads can also rasterise the same tile
  twice, because the cache is checked first and the tile is stored only after the raster is done.
- `is_clear` costs 0.29 ms per point at 47:45 and 0.72 ms at Vilnius. Its index buckets segments
  per hex tile (~146 m) plus the 6 neighbours, so every query loops over hundreds to thousands of
  road segments: src/presentation/feature_ribbon_planner.gd:367-400 and :435-497.
- Every shrub candidate (bushes, edge shrubs, meadow scrub) is generated and filtered, then thrown
  away by `_drop_shrubs` (foliage_chunks.gd:182): about 25 % of the filter calls.

Other suspicious pairs: none found. `buildings` vs `buildings_far` and `terrain` vs `macro` have
independent costs. The only other double count is in the timeline's own `lattice blocks
(low priority)` / `(summed)` rows, which repeat the same span.

### 3. Stage classification (stages above ~1 s; 47:45 / Vilnius ms)

| Stage | Class | Hot loop and element count |
|---|---|---|
| Foliage chunk plans `scatter` + `trees` (26.1 / 66.5 s real + 20 / 56 s sleep) [w] | (b) + (c) | ScatterPlanner `_plan_cover` / `_filtered` (scatter_planner.gd:163-210, 559-580): ~20–28 k candidates on 1 200 hexes, each through a 0.5 m building raster and a per-hex segment scan. All 85 chunks are built, i.e. the whole cut, because the build ring is 4 040 m × 1.5. The kinds can be GPU-placed by area (see below). |
| Vegetation mask jobs: shrub masks 12.5 s, forest mask 9.5 s, forest shell 5.5 s, lake shores 2.2 s [w]; main waits in `parcels_apply` 5.7 / 9.2 s and `forest` 2.7 s | (c) | Per texel over the whole cut plus the band. VegetationMasks `_paint_base` (vegetation_masks.gd:208) at 4 m (`TEXEL_M`), and the forest mask (land_cover_forest_mask_source.gd:26) at 32 texels / unit (~4.5 m). That is about 2 800 × 1 900 texels each over ~11 × 7.5 km. |
| `tree_lines` 4.0 / 5.4 s main | (b) / (c) | TreeLines.build: every hedge / row of the cut, cut once. The GPU TreeLineField already draws them. |
| Chunk plan `terrain` 12.4 / 15.3 s [w] | (b) + (c) | TerrainChunks `vertex_attributes` (terrain_chunks.gd:312-400). Per vertex: land cover, splat noise, splat weights and `WaterBankLook.probe` in GDScript, ~115 µs per vertex. 84 fine chunks (35 × 35 vertices each) = the whole cut, though only the near part is needed at the start. |
| Chunk plan `road_ribbons` 15.7 / 77.2 s [w] | (a) for 1 km, (c) | The 1 km start radius selects whole 16-unit (2.3 km) chunks. Then `LatticeDrape` (lattice_drape.gd:26-180) takes the exact ground height per near-lattice vertex under every road point. Vilnius has 4 such chunks in its densest part. |
| Chunk plans `buildings` + `buildings_far` 9.2 / ~43 s [w] | (b) | Mesh building, legitimately on the CPU. At the start camera the build ring covers 54 + 35 chunks. |
| `ribbon_clearance` 4.9 / 10.9 s main | (a) (the index) / (c) (its use) | Whole-cut road centrelines (RoadRibbons.plan) plus `_register` of every segment into 7 hex buckets: 4.0 M road points at 47:45, 8.8 M at Vilnius. |
| `sites` 2.7 / 6.7 s main | (b) | WaterBridges.sites for the whole cut (TASK-275h). It currently hides behind the shrub-mask wait: 0 s gained. |
| `terrain_coarse` 2.7 / 3.2 s main | (b) | Hidden behind the vegetation jobs: 0 s gained. |
| Water field 0.9 s (3.4 s in the floor) | (c) | WaterField stamp per texel. It is hidden beside the vegetation jobs today. |
| Cover colour 1.7 s main | (c) | GDScript sample per raster pixel. |
| `far_shadow` 1.4 / 1.8 s | (b) | Deferrable bake. |
| `grass` 1.2 s, `crops` 0.7 s | (a) | GPU layers' setup. |
| `buildings` 1.2–3.2 s, `grid_and_furniture` 0.8–3.1 s | (a) / (b) | Whole-cut building gather and furniture planner. |
| `terrain_macro` 1.4 s | (b) | Already deferrable; skipping it gained 0.5 s. |

**Which CPU foliage kinds can be GPU-placed by area**, like ForestFill / ShrubField /
TreeLineField:
- Open-land trees, young edge trees and the forest ground cover can. They are hash draws per hex,
  kept by land cover, forest edge and height, which a shader can evaluate from the same cover
  raster and height lattice.
- The building and road keep-outs already exist on the GPU: `building_blocked` in the shader, and
  the ribbon channel of the vegetation masks.
- Hedge trees and riparian alders are line placement, as TreeLineField does.
- Rocks (≤ 20) and the OSM tree features (points from map data, 0.06–0.33 s) can stay on the CPU.

### 4. Recommendation: four changes (expected wall saving 47:45 / town / Vilnius)

1. **Fix the foliage plan (small to medium).** Merge `scatter` into `trees`, so one job makes one
   plan and nothing sleeps. Stop generating the dropped shrub kinds. Test buildings against the
   footprints directly (or the 2 m FAR level) instead of rasterising 0.5 m tiles. Give `is_clear`
   a fine segment grid (e.g. 16 m cells).
   - Upper bound (the `scatter` + `trees` layers off): −10.7 / ~−6 / −27.7 s.
   - Expected about −8 / −4 / −22 s.
   - Larger alternative with the same bound: put these trees on the GPU (see above).
2. **Build only the start view behind the loading screen, stream the rest with the fade
   (TASK-275d, medium).** Today every layer's prebuild covers the 1.5 × build ring, i.e. the whole
   cut. Change every layer's `loading_filter` to "start frustum ∩ draw reach" (the road layer
   already does this), without the 1.5 factor, and fade the rest in.
   - Upper bound (all layers except terrain off): −18.4 / −10.1 / −61.0 s.
   - With the terrain layer limited too: about 3 s more.
   - Expected about −14 / −8 / −50 s once the near part is still built. This overlaps change 1 on
     the foliage share.
3. **Take the vegetation masks off the load (large).** The forest / shrub / shore masks and the
   forest shell are per-texel GDScript over the whole cut. Make them in a compute or viewport pass
   (class c), or near-first in windows. The tree lines' whole-cut cut also goes behind the first
   frame.
   - Upper bound: `veg` minus the foliage layers = −17.5 / ~−12 / −26.7 s. Tree lines alone are
     −5 / −4 s.
4. **Make the ribbon clearance index cheap (small, mostly for Vilnius).** It needs a finer bucket
   (see 1) and lazy priming. Its 10.9 s main-thread build at Vilnius is partly the road
   centrelines, which are needed anyway (+4.9 s show up in `ribbons` when it is skipped).
   - Upper bound: −21 s at Vilnius, of which change 1 already takes the filter share.
   - Expected about −5 s more at Vilnius, ~0 elsewhere.

**Projection.**
- 47:45: 58.8 − 8 − 14 − 17.5 ≈ **19–25 s**. The combined `veg` + roads + buildings run measured
  22.0 s.
- Town: 36.2 − 4 − 8 − 12 ≈ **12–18 s** (floor 8.2 s).
- Vilnius: 123 − 22 − 50 − 26.7 − 5 ≈ **20–30 s** (floor 17.5 s). This is borderline. The Vilnius
  road layer's start-radius chunk alone is 77 s of worker time (2.3 km chunks in the city core).
  Vilnius needs change 2 to cover the roads too: road chunks of 8 units, or the start radius
  measured to the chunk's nearest part. TASK-275i, the cheaper drape, is the other route.
- Changes 1–3 are needed on every hex. Change 4 is needed only for Vilnius.
- Cutting serial main-thread stages (`sites`, `terrain_coarse`, the macro wait) gains nothing
  until change 3 removes the vegetation-job wait that hides them.
