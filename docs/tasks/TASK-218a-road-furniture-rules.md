# TASK-218a: Road furniture by road class (1/2) – guardrails, noise screens, signs, lights, crossings

- **Status**: to playtest
- **Layers**: data (`data/` resource with the per-class rule table) + presentation (new `RoadFurniturePlanner` + `RoadFurniture` drawer; edge lines / zebra markings in `FeatureRibbonPlanner` / `road.gdshader`)
- **Depends on**: TASK-202 (road class + surface per tile, widths, junctions); soft: TASK-198 (settlement surroundings), TASK-216; TASK-236 (compacted scatter layer, ADR 0036)
- **Sections**: ARCHITECTURE "Terrain rendering" (road ribbon bullet), "Two layers"; code (grep CODEMAP): `FeatureRibbonPlanner`, `FeatureRibbons`, `bridge_sites.gd`, `ScatterPlanner` / `scatter_chunks.gd` (MultiMesh chunking pattern), `MapScale`, `road.gdshader`
- **Model**: sonnet
- **Tags**: battle-look

## Goal

Roads carry the furniture their class implies: expressways have guardrails and noise screens, main roads have signs, towns have street lights and zebra crossings, junctions have give-way signs. Everything comes from **rules per road class** (TASK-202 class + existing settlement / building data), **not** from OSM nodes or tags. `true` preset only; `balanced` / default unchanged. Roundabouts, traffic lights and overpasses are TASK-218b.

## Decisions / assumptions

- **[ASSUMPTION]** No importer change. Inputs: road class and surface (TASK-202), ribbon centre lines from `FeatureRibbonPlanner`, settlement / building hexes, terrain slope. Placement is deterministic (hash of tile coordinate + kind; no `GameState.rng`).
- **[ASSUMPTION]** Rule table lives in a `data/` Resource (`RoadFurnitureRules`): per class and kind -> spacing, side offset from the carriageway edge, context (`open` / `settlement`). TASK-218b adds its own rows to the same resource. Starting values:

| Kind | Class 1 (motorway/trunk) | Class 2 (primary) | Class 3 (secondary/tertiary) | Class 4 (residential) | Class 5-6 |
|---|---|---|---|---|---|
| Guardrail (W-beam, 0.8 m) | both sides, always | on embankments / bends / by bridges | by bridges only | – | – |
| Median barrier (concrete, 0.9 m) | when another class-1 ribbon is < 30 m away | – | – | – | – |
| Noise screen (3.5 m, panels) | where a building is < 80 m from the edge, over its length + 20 m | – | – | – | – |
| Road signs (speed limit, warning, direction) | every ~400 m, speed sign after each junction | every ~250 m | settlement entry/exit + bends | settlement entry (name plate) | – |
| Junction signs (give-way / stop) | – | minor road at a T-junction with it | minor road at a T-junction | give-way at junctions with a higher class | – |
| Street lights (8 m pole, 40 m spacing) | at junctions only | in settlements | in settlements | in settlements | – |
| Delineator posts (0.1 m, 50 m spacing) | – | open land | open land | – | – |
| Zebra crossing + sign | – | in settlements, at settlement entry | in settlements near a junction | near a junction in settlements | – |
| Edge lines (solid) | yes | yes | yes | – | – |

- **[ASSUMPTION]** "Settlement" = the tile or a neighbour is a built-up hex (reuse the village / building test).
- **[ASSUMPTION]** Signs: flat plates with pictograms from one small atlas (speed limits 30/50/70/90/120, give-way, stop, pedestrian crossing, warning triangle, town name plate); no readable text beyond numbers.
- **GPU-first (CLAUDE.md, decided 2026-11-26):** the repeated furniture (guardrails, posts, signs, lights, screens, edge marks) is **placed by the GPU**, not planned per instance on the CPU: the CPU only extracts the few things that need game / map data (centre lines, class, junction / bridge / settlement sites, building spans) into a small texture or buffer per map; a MultiMesh without instance data and a vertex shader derive each item from its index (spacing and offset per class from the rule resource as uniforms), with a GDScript reference of the hash and rule for tests (ADR 0027 / 0033 pattern). A CPU per-chunk plan above ~20 ms, or any per-instance CPU list, needs a written reason in Implementation notes.
- Performance: furniture scales with road length, not map area; a CPU plan, where one remains, stays < 20 ms per chunk (TASK-217 rule). One MultiMesh per kind per chunk, shared meshes (< 300 triangles), visibility range per kind (signs / lights 250 m, barriers 400 m, screens 600 m), no per-instance lights.

## Acceptance criteria (testable)

- [ ] `RoadFurnitureRules` resource loads; every kind above has per-class spacing and offset; changing a value changes planner output (test); no numbers hard-coded in the planner.
- [ ] Straight class-1 fixture, 1 km, open land: guardrail on both sides over the full length, gaps only at junction / bridge sites; signs ~ every 400 m; no street lights; no zebra crossing.
- [ ] Class-1 fixture with a building 50 m from the edge: noise screen over the building's span + 20 m, only on that side; building at 120 m: none.
- [ ] Class-4 settlement road with a T-junction to class 3: give-way sign on the class-4 arm only, lights every 40 m ± 1 m on one side, one zebra crossing near the junction; the same road in open land has none of these.
- [ ] Furniture is outside the carriageway + verge of every ribbon (fixture with parallel and crossing roads), not on water, not inside buildings, not on slopes steeper than 35 %.
- [ ] Determinism: same map twice -> identical output; instance counts per kind appear in `ChunkManager.stats()`.
- [ ] `balanced` preset: no furniture, planner output for a road fixture identical to before (test); maps without class data (style 0) get none.
- [ ] Budget on `true` at Suwałki: planning < 20 ms per chunk, ≤ 8 extra draw calls per chunk view, frame time within 0.3 ms of before, 60 FPS kept.
- [ ] Screenshots (Read; `tools/screenshot.sh` at camera distance 0.4 / 1.2 / 5) of: expressway with guardrails and noise screen next to a village, a village road with lights + zebra, a T-junction with a give-way sign; compared with the look reference (TASK-190); deviations stated.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. `tools/run.sh --scenario=suwalki_battle` on the `true` scale; follow the expressway: guardrails both sides, signs, noise screens beside villages.
2. Go through a village: street lights, a zebra crossing near the junction, give-way signs on side roads; open-land roads have only signs and posts.
3. Switch to the default scale: roads look exactly as before.
4. FPS at the busiest village (HIGH quality): 60.

## Player manual

docs/MANUAL.md "Roads and rivers": on the true-size scale roads carry class-based furniture (guardrails, noise screens, signs, lights, crossings); purely visual.

## GDD

No rule changes – GDD untouched.

## Out of scope

- Roundabouts, traffic lights, overpasses (TASK-218b); importing real signs / lights / barriers from OSM.
- Vehicles and traffic; other street furniture (bus stops, benches), tunnels, toll gates, petrol stations; movement / cover effects of barriers.

## Implementation notes

Design: ADR 0042. Rules are data (`RoadFurnitureRules` + `RoadFurnitureRule` rows in `data/visuals/road_furniture_rules.tres`). `RoadFurniturePlanner` (pure, worker thread) plans stretches per chunk rectangle (2 world units, ~290 m), not items; `RoadFurnitureTexture` packs them per kind into a small RGBAF texture (header texels + road vertices every 8 m); `RoadFurnitureField` is the ChunkLayer "furniture" (one MultiMeshInstance3D per kind per chunk, identity instances, no data); `assets/shaders/road_furniture.gdshader` derives each item from INSTANCE_ID (hash twin in `RoadFurnitureItems` for tests). Edge lines for classes 1-3 are a ribbon code bit (`RoadRibbons.EDGE_LINES_BIT`) read by `road.gdshader`; signs use the procedural numbers-only atlas `RoadSignAtlas`.

CPU justification (per-chunk plan): the plan needs map-data queries the GPU cannot do (ground slope / water / building / ribbon-clearance tests per slot, junction / bridge / settlement extraction). Measured headless on real roads (trivial height lambdas, plan + pack): hex 26:41 avg ~2.5 ms, worst ~30 ms per chunk; hex 11:41 (dense class 1) avg ~1.75 ms, worst ~40 ms (a chunk with ~577 guardrail items). The 20 ms criterion holds on average but NOT for the densest expressway chunks. Planner constructor 233 ms for 86k vertices (once).

Draws: at most 7 per chunk (one per kind with items), far chunks culled by per-kind visibility range, no shadows. Not measured on a GPU: the frame suite (`tools/perf.sh --suite --compare` / `--record`) was NOT run by this agent, table rows still to be added by whoever runs it. No GPU warm-up node per kind, so a first-chunk pipeline compile hitch is possible.

Limitations: no building data exists yet (TASK-193), so noise screens react to URBAN land cover; the median barrier sits 1.8 m from the edge of the lower-id road, not at the midline.

Screenshots (terrain_view 26:41, scale preset): expressway shows guardrails, a median barrier, edge lines, a sign and a noise screen (the first render was too tall and nearly white; panel now 3 m and darker, not re-rendered). Village road view at 1.2 shows thin poles (lights / delineators) beside roads; the give-way sign and zebra close-ups at 0.4 / 5 were not inspected (one image per iteration, runs take ~11 min on the Windows GPU), so the zebra and give-way look is unverified by eye.


### Round 2 (frame suite hitch, review findings)

- Warm-up: `RoadFurnitureField._add_warm_up` adds one collapsed instance per kind (slice_count 0, world-sized bounds, own copy of the kind's material) at setup, so the seven shader variants compile behind the loading screen, not when the first chunk with a kind appears. The per-chunk work on the main thread is one ImageTexture and one identity MultiMesh buffer per kind with items. The frame suite must be re-run to confirm the hitch is gone (not measured by this agent).
- Planning cost, worst chunks (headless, plan + pack, trivial height lambdas): hex 11:41 worst 32-43 ms (run-to-run noise ~10 ms; chunk 4,12: 3 class-1 carriageways, 546 guardrail + 147 median items), hex 26:41 worst 24-30 ms, averages 2.0 and 2.9 ms. Per-row profile of the worst chunk: guardrail 8 ms, median 6.5 ms, noise-screen probes 6 ms (0 screens found), the rest 1-2 ms each, gather 2 ms, pack ~5 ms. Done: ground tests (height / water / building) sampled every `placeable_sample_m` (24 m) with exact road-clearance tests, median search every `parallel_sample_m` (32 m), per-road line / clearance arrays instead of dictionary reads. The 20 ms bound is still exceeded in the densest expressway chunks (3-4 of 864 chunks); this runs on a WorkerThreadPool task, never on the frame thread, and a further cut needs an analytic fast path for whole-length guardrail stretches (follow-up).
- Review: edge-line bit gated on `VisualScale.is_true_size()` + test pinning the ribbon codes on balanced; numbers moved to rules (`reach_margin_m`, `placeable_sample_m`, `screen_probe_every_m`, `parallel_sample_m`) or named consts (`KEY_MIX`, `SURFACE`); the shader twin test now pins numeric hash / jitter values of the reference; `FeatureRibbons.add_to` returns the bridge sites (stored on MapView) instead of a static; `RoadFurnitureRules.load_default` returns a fresh instance (a test that edits rows had leaked into other tests through the shared cache); `runs_of` moved to `RoadFurnitureRuns` (planner file under the 1000-line limit). Splitting the planner further was not done (point-item and slot code share its state).
- Screenshots (terrain_view 26:41, true scale, RX 580 not used - Windows GPU): expressway at (57, 17) distance 0.4: guardrails both sides, a median barrier, edge lines, a sign, and a grey noise screen (3 m, now neutral grey; still a plain wall without panel detail). Village (-0.9, 8.2) distance 0.4: street lights (curved arm) beside a track; distance 5: no furniture visible (beyond visibility range, as intended). NOT captured: a give-way sign and a zebra close-up. The planner puts a zebra / give-way near (-1.08, 8.18) world units of this hex, but the `at:` camera of the screenshot tool did not land there (two attempts, 11-13 min each); those two looks remain unverified by eye. No TASK-190 look reference was compared.

### Frame suite (RX 580, HIGH/fsr2_quality, warm, recorded at abc44e6+dirty)

| group | view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles |
|---|---|---|---|---|---|---|---|---|---|---|
| default_battle | overview | 6.88 | 7.39 | 6.28 | 0.98 | 303 | 165 | 7.39 | 0 | 0 |
| suwalki | overview | 8.28 | 8.68 | 7.76 | 1.21 | 379 | 625 | 8.89 | 0 | 0 |
| suwalki | mid | 13.09 | 13.72 | 12.47 | 1.70 | 648 | 2485 | 56.89 | 2 | 45 |
| suwalki | shore | 12.19 | 12.54 | 11.59 | 1.66 | 636 | 2532 | 22.90 | 0 | 0 |
| suwalki | in_forest | 14.04 | 14.55 | 13.32 | 1.65 | 588 | 4463 | 34.53 | 2 | 0 |
| suwalki | crop_field | 12.91 | 13.52 | 12.29 | 1.62 | 482 | 1982 | 44.98 | 2 | 0 |
| suwalki | first_fight | 13.82 | 15.97 | 13.18 | 1.74 | 628 | 2577 | 27.85 | 1 | 8 |
| suwalki | stress | 15.96 | 16.43 | 15.26 | 2.04 | 833 | 3874 | 84.34 | 2 | 2 |

`--compare` exited 3 twice (before and after the warm-up): avg frame time within ±0.4 ms and draws +7..+14 (≤ 3 %) in every view, no new compiles, but the worst-frame hitch of `suwalki/mid` rose from 33.6 to 57-62 ms (and `first_fight` 16 -> 22-30 ms, a view with no furniture draws in the first run, so partly run noise). The warm-up did not change it (compiles unchanged at 45), so it is likely the per-chunk texture / MultiMesh upload, not a pipeline compile. **Human decision 2026-12-11:** accepted as is (new layers cannot be free), including the 24-43 ms planning of the 3-4 densest expressway chunks; the run was recorded. Possible follow-up: spread the per-chunk furniture upload over frames, analytic fast path for whole-length guardrail stretches.
