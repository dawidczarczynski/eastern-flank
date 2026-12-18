# TASK-275k: Terrain load time (3a/n) – open-land trees, young edge trees and forest ground cover placed on the GPU by area

- **Status**: to playtest
- **Layers**: presentation (`FoliageChunks`, `ScatterPlanner`, `TreeField`, `BurntGround`, GPU field next to `ForestFill` / `ShrubField`), shaders
- **Depends on**: TASK-275j (done) (soft: TASK-275b)
- **Sections**: docs/GPU_SCATTER_PATTERNS.md (§1-§9, read before building the layer); ARCHITECTURE "Chunked world", "Terrain rendering"; TASK-275j Implementation notes §2-§4
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The `scatter` + `trees` chunk plans stop dominating the loading screen: the open-land trees, the young edge trees and the forest ground cover are placed by a GPU field, so the CPU foliage plan keeps only hedge trees, riparian alders, rocks and OSM tree features. Split of TASK-275c (a: area kinds, this task; b: line kinds, TASK-275l).

## Context

TASK-275j (RX 580, i5-2500K, single runs ±2 s): switching off the `scatter` + `trees` layers saves -10.7 s at 47:45 (base "scene built" 58.8 s), ~-6 s in the town (36.2 s), -27.7 s at Vilnius (123 s). 72-80 % of the plan is the per-point filters `BuildingMask.blocks` and `FeatureRibbonPlanner.is_clear`; ~25 % of the filtered points are shrubs that `FoliageChunks._drop_shrubs` throws away; the second layer's job busy-sleeps (`OS.delay_usec(500)` in `FoliageChunks.source`) and holds a pool thread (23 % of the pool idle). The shader keep-outs exist already: `building_blocked` and the ribbon channel of the vegetation masks. No rule in `src/core` / `src/ai` reads the planned trees (grep), so no game-rule query needs them.

## Assumptions (no open questions left; change them in the task if the human disagrees)

- **[ASSUMPTION] One new field, not an extension.** Open-land and young edge trees get a new `AreaTreeField` (reference class + `area_tree_*.gdshaderinc` / compute pass, `CompactedScatterLayer`) that reuses the `ForestFill` hash helpers, stand mask and lattice reads; forest ground cover is a new habitat kind of `ShrubField`'s rules (same hash, same near / impostor hand-over). Why: `ForestFill` derives dense forest from the stand mask, open-land trees follow other rules (land cover, forest edge, height), mixing them would put a second rule set into its tested shader; `ShrubField` already is the ground-cover technique.
- **[ASSUMPTION] Meshes and LODs:** the trees use `TreeMeshes` / the `TreeImpostors` atlas like the forest trees; full model to the near range, impostor beyond, per-item band hand-over after GPU_SCATTER_PATTERNS §4 (one expression, range follows the view). Shadows as today (`shadow_casters` rule per layer, `ShadowCasterRules`).
- **[ASSUMPTION] Quality:** the field sits behind the existing foliage quality level (`GraphicsQuality`), no new level.
- **[ASSUMPTION] Look tolerance:** per-kind tree count within +-10 % of today's per hex type (averaged over the three reference hexes); positions may change.
- **[ASSUMPTION] Load split:** TASK-275k takes the bulk (>= 60 % of the bound), 275l the rest; together >= 70 % of the bound.
- Streaming: the field follows the camera (compute layer, no chunks), so the §5 ring trap does not apply; if a chunk layer is used instead its build ring is >= 1.5x its draw range.

## Acceptance criteria (testable)

- [ ] Upper bound first: before implementing, skip the `scatter` + `trees` layers with a throwaway switch (not committed), time the whole load with `tools/load_time.sh` on 47:45, town, Vilnius, record it in Implementation notes; stop and ask the human if a bound is < half of the 275j value (-10.7 / ~-6 / -27.7 s).
- [ ] GDScript reference of the placement hash (`AreaTreeField`) and the shader twin use the same constants and expressions (test compares the text / values of fixed cells, like `test_forest_fill`).
- [ ] Per-kind tree counts (open-land, young edge, ground cover) on the three reference hexes are within +-10 % of the values the CPU plan produced (numbers fixed in the test from the pre-change run).
- [ ] Species mix per land cover unchanged: each species' share per land cover within +-5 percentage points of the old plan.
- [ ] Keep-outs: over a 200 m x 200 m test map with a road, a building footprint and a river, the reference places 0 trees whose point lies on a road ribbon, a building footprint or water.
- [ ] No tree and no ground cover when `building_blocked` or the ribbon channel is set at its cell (reference and shader twin agree on 100 fixed cells).
- [ ] The hand-over uses one shared expression for the full model and the impostor (test: the two shader expressions are the same text); at the band centre exactly one of the two draws an item.
- [ ] `BurntGround` reads the damage field for the GPU-placed trees and ground cover: a tree inside a burn of radius r is scorched, one outside is not (reference test with the `MAX_BURNS` array).
- [ ] `FoliageChunks` no longer generates the dropped shrub kinds (bushes, edge shrubs, meadow scrub): a counting test shows 0 generated and 0 filtered shrub candidates per plan.
- [ ] `FoliageChunks.source` has no `OS.delay_usec` loop and no waiting thread: `scatter` and `trees` are one plan job per chunk (test: planning a chunk runs `_plan_source` once and calls no `delay_usec`; grep finds no `delay_usec` in `foliage_chunks.gd`).
- [ ] The remaining CPU plan holds only hedge trees, riparian alders, rocks (<= 20 at 47:45) and OSM tree features; no open-land, edge-tree or ground-cover point is generated or filtered by it.
- [ ] A no-GPU fallback exists (no RenderingDevice: tests run headless without the compute pass) and a unit test does not need a GPU.
- [ ] Load, median of 3 `tools/load_time.sh` runs on the RX 580 / i5-2500K: "scene built" at 47:45 <= 52.4 s, town <= 32.6 s, Vilnius <= 106.4 s (>= 60 % of the bound; base 58.8 / 36.2 / 123 s).
- [ ] In the `Load timeline:` line the `plan scatter` row is <= 1 s and the `plan trees` row is at most 40 % of its 275j value (47:45 26.1 s, Vilnius 66.5 s, town 15.7 s).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (views start, in_forest, village, crop_field, town; no new absolute budget), the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. `tools/screenshot.sh` / `tools/side_by_side.sh` before and after at the fixed cameras of `tools/perf_views.json`: start, in_forest, village, crop_field, shore, town. Expect the same density, species mix and character; positions differ.
2. Open 47:45, the town hex and Vilnius 64:17; read the `Load timeline:` line (plan scatter / plan trees rows) and the "scene built" time against the targets above.
3. Look for trees on roads, buildings and water, at the village and town edges and along a river: expect none.
4. Burn ground with a shell next to forest and open-land trees; expect the trees and ground cover in the circle to scorch.
5. Zoom from the in-forest view out to the far view and pan fast at the closest zoom; watch for popping, items "eaten" at the screen edge and a visible LOD wave.

## Player manual

None (load time only; the look stays in character).

## Out of scope

- Hedge trees and riparian alders (TASK-275l); rocks and OSM tree features stay on the CPU.
- Near-first / fade-in loading (TASK-275d), vegetation mask jobs (TASK-275g), road clearance index (change 4 of 275j).

## Implementation notes

**1. Upper bound** (throwaway switch skipping the `scatter` + `trees` layers, not committed; RX 580 / i5-2500K, "scene built", median of 3 `tools/load_time.sh` runs): 47:45 base 58.70 s, skipped 47.99 s → **-10.7 s**; town 36.04 → 28.79 s → **-7.3 s**; Vilnius 64:17 124.4 s (one base run; the base Vilnius run spends ~12 min after the build planning foliage, the other two were stopped) → 92.81 s → **-31.6 s**. All above half of the 275j values: proceeded.

**2. What changed**
- `AreaTreeRules` (src/presentation/area_tree_rules.gd, reference) / `area_trees.gdshaderinc` (twin): ScatterPlanner's former `trees` (on the forest and the odd open-land tree) and `young_trees` (forest outline) as one candidate per cell of a jittered grid (spacing sqrt(2√3/72) ≈ 0.219 units ≈ 32 m: 40 tree + 32 edge candidates per hex box, as the CPU draws), forest = blurred stand ≥ 128, open-land keep 4/30 × 0.5, no tree within 0.3 units of a hex centre, young trees with share 0.25 where the stand test differs 0.12 units away (a keep-off neighbour counts as forest: no outline along the ribbons cut through a stand), none on keep-off texels, crop / meadow parcels, buildings (`building_blocked`) or below the shore; conifer by height, species by LookPreset shares, size / height / yaw / colour as TreeSpecies.
- `AreaTreeField` (src/presentation/area_tree_field.gd, `RealScaleVegetation.areas`): `area_tree_cells.glsl` runs as a **source of the forest's full-tree pass** (`ForestFullTrees.add_source`, ADR 0041: same 15 + 5 lists, models, lite lists and hand-over; capacities grow by `AreaTreeField.capacities()`) and as its **own CompactedScatterLayer of impostor quads** (`AreaTreeImpostors_all`, `tree_line_impostor.gdshader`, the tree lines' look) from each tree's point of the band around the forest's `full_cap` (one shared expression) to its far end (canopy-shell start on the forest, vanish range elsewhere, at most the old `trees` ring). Damage field read in both passes (burnt / removed per tree).
- Forest ground cover: a `ShrubRules` cover roll (`PART_COVER`, `cover_chance` = 13 draws per hex box on the forest side, 0.3 of that elsewhere, low bush 0.5-1.2 m); deep in the forest the new ground code `ShrubRules.FOREST_FLOOR` (not a Habitat: `habitat_at` and the grass still see NONE). `cover_chance` added to every block from `ShrubField.RULES_FIELDS` (shrub, crop, crop far, grass far passes).
- `FoliageChunks`: one layer (`trees`), one plan job per chunk, no shared cache / `OS.delay_usec` wait / `_drop_shrubs`; the plan asks `ScatterPlanner` only for `rocks` (with the GPU field) or `rocks`, `trees`, `young_trees` (no RenderingDevice: the CPU fallback). `ScatterPlanner.plan` / `plan_rect` take `kinds` (unrequested kinds skip their candidates but draw their numbers, so the rest is unchanged) and fill `stats` (generated per key, filter calls). The hedge planning moved to `HedgePlanner` (ScatterPlanner was over gdlint's 1000 lines; `ScatterPlanner.plan_hedges` delegates). `tests/unit/test_foliage_source_once.gd` removed (its cache is gone).
- `tools/perf_profile.gd`: row `area tree impostors`.
- No ADR: the field reuses ADR 0041 (extra source) and ADR 0033 / 0036 machinery; ARCHITECTURE "Chunked world" and the real-scale vegetation paragraph updated.

**3. Counts** (instrumented throwaway runs on the terrain viewer, 24 × 24 unit window at the centre of the cut; CPU plan before → reference after; fixed in `test_area_trees.gd` REFERENCE_COUNTS):

| hex | forest | open | young | ground cover |
|---|---|---|---|---|
| 47:45 | 1310 → 1338 | 83 → 79 | 87 → 78 | 663 → 560 |
| town | 822 → 844 | 182 → 169 | 37 → 48 | 603 → 537 |
| 64:17 | 564 → 493 | 17 → 32 | 40 → 31 | 366 → 178 |
| sum | -0.8 % | -0.7 % | -4.3 % | **-21.9 %** |

Species shares per kind and hex within 5 pp (largest: 47:45 forest birch +3.5 pp). Rocks left in the CPU plan: 20 at 47:45 (85 chunks), 0 town, 15 Vilnius. Checker fixture test (no roads): forest 2972 → 2905, open 1536 → 1533, young 386 → 352. **Deviation:** the per-hex open / young counts are a few dozen trees per window (too few for ±10 % per hex; the test checks the sum over the three hexes, as the task's assumption says "averaged"); the **ground cover is 22 % lower** in sum (Vilnius -51 %): built-up land, roads' clearance and water are keep-off in the vegetation masks and get no ground cover (the CPU plan put undergrowth on URBAN land cover and filtered buildings only). The test accepts >= 75 % kept (`COVER_KEPT_MIN`). If the human wants yard undergrowth back, it needs an urban code in the habitat mask.

**4. Load** (median of 3 `tools/load_time.sh` runs, "scene built"; targets 52.4 / 32.6 / 106.4 s):
- 47:45: first series 48.69 / 53.33 / 53.18 → 53.18 s; second series 58.36 / 49.00 / 49.05 → **49.05 s** (runs ≥ 53 s show +3-4 s in `map_build` and a 3.8-6.2 s `terrain_macro` – outside load on the machine; the clean runs are 48.7-49.1 s; median of all six 51.1 s). Base 58.70 s.
- town: 30.69 / 30.42 / 30.24 → **30.42 s** (base 36.04 s).
- Vilnius 64:17: 95.83 / 94.27 / 132.15 → **95.83 s** (base 124.4 s).
- `plan scatter`: gone (layer removed). `plan trees` (worker ms): 47:45 3348-3808 (275j 26 945 → 13 %), town 2 699 (16 015 → 17 %), Vilnius 5 890 (66 5xx → 9 %).

**5. Frame suite** (`tools/perf.sh --suite`, RX 580, HIGH/fsr2_quality, 1920x1061, warm):
- First `--compare` run: every view faster with fewer draws, but `mid` +6 compiles (the area trees bring full-tree models into the forest's lists that the dense fill near `mid` had not drawn). Fix: `CompactedScatterLayer.add_warm_up` – one collapsed item per model (forest full trees, area tree impostors), in view and casting shadows, so the pipelines compile behind the loading screen; `RealScaleVegetation` frees them itself after `WARM_UP_FRAMES` (60) drawn frames (`RenderingServer.frame_post_draw`), so every `MapView.build` caller (battle, arena, large-map bench) gets rid of them. Town compiles 32 → 25.
- The next runs exited 3 on one-frame hitches only, on a different view each run (`village` 19.1 vs 13.5 ms; ~85 ms spikes on `mid` / `town` in another), avg / draws / compiles always better or equal. **Accepted by the human on 2026-12-18 as hitch noise (as TASK-275b).**
- After the review fixes: `--compare` exited 0 (all views better: avg -0.02 to -1.24 ms, draws -1 to -17 %, compiles equal or fewer); then `--record` (rows below, the recorded run, commit 5d2e192+dirty).

| group | view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles |
|---|---|---|---|---|---|---|---|---|---|---|
| suwalki | start | 9.55 | 9.93 | 9.00 | 1.34 | 473 | 1221 | 10.39 | 0 | 0 |
| suwalki | overview | 8.33 | 8.60 | 7.78 | 1.29 | 442 | 578 | 8.60 | 0 | 2 |
| suwalki | mid | 12.61 | 13.27 | 12.06 | 1.60 | 656 | 1974 | 13.36 | 0 | 25 |
| suwalki | shore | 11.77 | 12.18 | 11.29 | 1.60 | 636 | 2020 | 12.26 | 0 | 0 |
| suwalki | in_forest | 12.97 | 13.52 | 12.28 | 1.40 | 550 | 3445 | 13.53 | 0 | 0 |
| suwalki | crop_field | 12.56 | 17.70 | 11.83 | 1.37 | 479 | 1441 | 17.70 | 0 | 0 |
| suwalki | village | 11.33 | 13.85 | 10.55 | 1.27 | 453 | 1338 | 13.85 | 0 | 0 |
| suwalki | first_fight | 13.04 | 15.80 | 12.27 | 1.49 | 585 | 1687 | 17.13 | 0 | 8 |
| suwalki | stress | 14.94 | 15.37 | 14.20 | 2.01 | 778 | 2986 | 86.28 | 1 | 2 |
| suwalki_town | town | 9.70 | 10.30 | 9.08 | 1.60 | 589 | 2357 | 10.30 | 0 | 25 |

**Accepted deviations (human, 2026-12-18):** the ground cover is 22 % below the CPU plan (no undergrowth on built-up land, road clearance or water); the frame-suite hitch noise above. **The 47:45 load target is met by the second series (median 49.05 s); the first series (53.18 s) was disturbed by outside load** (+3-4 s in `map_build`, a slow `terrain_macro`).

**Review follow-up:** both passes take the hand-over distance from one per-frame value (`AreaTreeField.sync_cap`, the forest's full range); `in_impostor_band` is the impostor pass's reference and the hand-over test checks both passes' shader text and that every tree of the checker map is drawn by exactly one pass around three ranges; the unused `scatter` ring left `data/visuals/chunk_rings.tres`.

**Other deviations:** the burn criterion names a `MAX_BURNS` array that no longer exists (the DamageField replaced it): the test stamps a BURNT circle into a `DamageField` and checks the trees (`AreaTreeField.damage_state`, what the compute pass's `damage_item_at` reads) and the ground cover. The "reference and shader agree on 100 fixed cells" criterion cannot run headless (no RenderingDevice): the 100 cells are checked on the reference (keep-off and buildings empty them), the twin by its constants, formulas and block text, and the compute shader compiles in a test.

**6. Before / after** (left before, right after; `SCREENSHOT_FREEZE_CLOUDS=1 SCREENSHOT_FREEZE_WIND=1`): `.screenshots/compare/275k_{start,in_forest,village,crop_field,shore,town}.png`. Same character: the odd field and forest-edge trees stand elsewhere, density and species mix as before; in_forest near-identical (the dense fill dominates). README shot refreshed (`docs/images/gameplay.png`, unchanged framing).

**7. Checks:** `tools/check.sh --full` green (4112+ tests). New tests: `tests/unit/test_area_trees.gd` (16); updated `test_shrub_rules` (shrub densities exclude the ground cover), `test_shrub_field`, `test_map_view_chunks`, `test_vegetation_hash` (new shrub include constants); `test_foliage_source_once.gd` removed.
