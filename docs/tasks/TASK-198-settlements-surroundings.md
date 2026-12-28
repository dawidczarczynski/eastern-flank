# TASK-198: Villages and towns as places – plots, fences, yards and gardens, garden and street trees

- **Status**: merged – withdrawn 2026-12-16, superseded by TASK-274a to 274d
- **Layers**: presentation (new pure `SettlementPlots` planner, fence / hedge `ScatterPolyline` layer, yard / garden ground mask layer, garden / street tree rules) + data (`data/visuals/settlement_rules.tres`)
- **Depends on**: TASK-195a, TASK-195b, TASK-108g, TASK-199b, TASK-215b, TASK-236, TASK-218a (all done)
- **Sections**: ARCHITECTURE "Chunked world", "Trees", "Terrain rendering"; ADR 0043 (decisions 4, 7), ADR 0042, ADR 0036; docs/GPU_SCATTER_PATTERNS.md §3, §6, §8, §9; look reference (TASK-190, `docs/design/look_references.md`); Implementation notes of TASK-199b, 195b, 218a; code (grep CODEMAP): `BuildingFootprints`, `BuildingMask`, `ScatterPolyline`, `TreeFeatures`, `LandCover`, `RoadFurniturePlanner`, `RoadFurnitureField`
- **Model**: opus (rule-derived plot geometry, GPU twins of several hashes, determinism)
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

A village or town is more than houses: every building cluster sits in a fenced or hedged plot with a gate toward the road, yards and gardens on the ground, trees in the gardens and on the green, and avenues along town streets – the readable pattern of the reference images.

## Decisions (2026-12-13)

- Scope, all four in ONE task: (1) plot fences / hedges + gates; (2) yard and garden ground (texture, not objects); (3) garden trees + village-green trees; (4) town street trees / avenues, denser and regular, on top of the roadside rule fill of TASK-199b.
- Plots are derived by rule from `BuildingFootprints` and the roads: cluster buildings by proximity to a road, buffer toward the road, bounded by neighbours. No importer change. The planner is pure and deterministic (hash only, no `GameState.rng`).
- Real OSM farmyard polygons (TASK-199a) get no special handling, except that nothing duplicates TASK-199b's farmyard orchard block.
- Fence kind hashed per plot: wooden picket / wire mesh / hedge / none; village and town weights live in a `data/` Resource (no numbers in code); gate toward the road.
- `true` VisualScale preset only; other presets stay unchanged (identical output, tested).
- Out of scope stays: field parcels (TASK-200), hedgerows between fields (TASK-199 / 215b), landmark buildings (TASK-197). Already done, reused not redone: orchards, roadside tree lines, solitary field trees (TASK-199b), parcel hedges (TASK-215b), street lights (TASK-218a), footprint mask (TASK-195b).
- Budget: the whole feature <= 0.5 ms avg at the `village` (suwalki) and `town` (suwalki_town) views of `tools/perf_views.json`, draw calls +<= 10 %.

## GPU-first design (CLAUDE.md)

- Fence / hedge repetition: `ScatterPolyline` (TASK-236, GPU_SCATTER_PATTERNS §8) places posts, panels and hedge segments along plot rings; the CPU only extracts the rings (plus gate gaps, kind id) into a small per-chunk texture, like `RoadFurnitureTexture`.
- Yards / gardens: a ground layer (shader / mask sampled by the terrain ground shader, like the `BuildingMask` window), not per-instance objects. Rows of garden beds come from a shader stripe function of plot-local coordinates.
- Garden / green / avenue trees: slots hashed on the GPU where a layer exists (reuse the tree layer path of `TreeFeatures`); if they must be CPU-planned they join the existing `trees` list like TASK-199b (no new draw calls). Any per-chunk CPU plan above ~20 ms needs a written reason in Implementation notes.
- CPU work is only plot extraction from footprints + roads on a worker (<= 20 ms per chunk, justify in the notes if exceeded). A GDScript reference for every shader hash / rule, with a shared-text or numeric-pin test.

## Assumptions

- **[ASSUMPTION]** Plot depth limits 12–60 m from the road side of the cluster; a plot never extends past a neighbouring cluster's plot (split at the midline), a road edge + 1 m, or the settlement's land-cover edge.
- **[ASSUMPTION]** Fence height by kind: wooden picket 0.9–1.4 m, wire mesh 1.0–1.6 m, hedge 1.2–2.0 m (full 1.8 m max for tall hedges); post spacing 2–3 m (picket / mesh); gate gap 3–4 m, toward the nearest road.
- **[ASSUMPTION]** Kind weights, village: picket 0.35 / mesh 0.2 / hedge 0.2 / none 0.25; town: picket 0.2 / mesh 0.35 / hedge 0.2 / none 0.25 (a data row each).
- **[ASSUMPTION]** Yard: packed earth within 6 m of a house / barn footprint, and around a gate; the rest of the plot is lawn or vegetable beds (hash, 0.4 beds). Bed rows spaced 0.6–1.0 m, regular within a plot, direction = plot long axis.
- **[ASSUMPTION]** Garden trees 1–4 per plot (fruit and ornamental by the regional species shares), >= 4 m from footprints + 1 m mask margin; village green (a built-up open patch >= 400 m² bounded by roads / plots): 1 tree per 150 m² by hash.
- **[ASSUMPTION]** Town avenues: both sides of town streets of road class 2–4, spacing 8–12 m, offset 4–6 m from the centre line, regular (jitter <= 0.5 m); village roads keep only the TASK-199b rule fill.
- Nothing stands on footprints (+1 m mask margin), roads (carriageway + verge), water, forest or slopes steeper than 35 %.

## Acceptance criteria (testable)

- [ ] `data/visuals/settlement_rules.tres` loads; fence weights (village / town), heights per kind, plot depth limits, yard radius, bed spacing, garden tree counts and avenue spacing are fields; changing one changes planner output (test); no such numbers in code.
- [ ] `SettlementPlots` (pure, hash only): on a fixture of 3 houses along one road, one plot per cluster, each ring contains its footprints, lies within 12–60 m depth, touches no neighbour plot's interior; a building far from any road (> 80 m) gets no plot.
- [ ] Fence lines stay outside every footprint (+1 m) and off every road (carriageway + verge), asserted over the Suwałki village and town fixtures; each fenced plot has exactly one gate gap, facing the nearest road.
- [ ] Fence kind per plot is a hash of plot id; over 200 fixture plots the shares are within ±10 percentage points of the data weights; heights stay in each kind's range; `none` plots have no fence but keep yard / garden / trees.
- [ ] Fence / hedge GPU reference: `ScatterPolyline` slots along a plot ring have spacing within the kind's range, no item inside a gate gap; the shader twin's constants and expression equal the reference (shared-text test).
- [ ] Yard / garden ground: a ground-layer reference returns packed earth within 6 m of a footprint inside a plot, lawn or beds elsewhere, and nothing on roads, in forest or outside plots; bed rows are regular (spacing within 0.6–1.0 m, constant within a plot, test over 20 plots); shader twin shared-text test.
- [ ] Garden trees: 1–4 per plot, all inside their plot, >= 4 m from footprints, none in the mask margin; village-green trees only on open built-up patches; same input gives an identical list.
- [ ] Town avenues: on a fixture class-3 town street of 300 m, trees on both sides, spacing 8–12 m, offset 4–6 m, regular; none in a village-class settlement road beyond the TASK-199b rule fill; none on a junction clearance of 6 m or within 3 m of a street light.
- [ ] Nothing of any of the four parts lands on water, forest or slopes > 35 % (asserted over a fixture region).
- [ ] Determinism: same map twice -> identical plots, fence lists, garden trees and avenue slots; chunk results add up to the eager plan (as in TASK-199b); other presets (`balanced`, default) give output identical to before.
- [ ] Per-chunk plot extraction + packing <= 20 ms on a worker for the densest Suwałki town chunk; if not, the reason is in Implementation notes.
- [ ] Budget: fences + ground + trees together <= 0.5 ms avg at `village` and `town`, draw calls +<= 10 % (rows of the suite before / after in the notes).
- [ ] Visuals: screenshots of a village and a town at zoom 0.4 / 1.2 / 5 (`tools/screenshot.sh`) Read and compared with the TASK-190 look reference; before / after side by side per view via `tools/side_by_side.sh` (left before, right after); deviations stated.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. `tools/run_windows.sh --scenario=suwalki_battle` (`true`, HIGH). Fly over a village at zoom 1.2 and 5: houses sit in plots with picket / mesh fences or hedges (some unfenced), a gate gap faces the road, packed-earth yards by houses and barns, lawn or bed rows on the rest, a few garden trees; the green has trees.
2. Check the `suwalki_town` scenario: the same, plus regular street trees along the streets, denser than in the village; street lights are still visible.
3. Nothing grows or stands in a house, on a road, in water or in a forest; framerate stays at 60 in both.
4. Switch to the default scale: villages look exactly as before.

## Player manual

None.

## Out of scope

- Field parcels (TASK-200), hedgerows between fields (TASK-199 / 215b), landmark buildings (TASK-197).
- Importer changes; using plots as game rules (cover, movement); damage to fences.
- Orchards, roadside lines, solitary trees (TASK-199b), street lights (TASK-218a): already done.

## Implementation notes

**Withdrawn 2026-12-16 (human):** implemented once and reverted – "it simply looks bad"; village-style plots and fences are the wrong model for towns ("the town looks as if it was built in mud"). Superseded by TASK-274a (town zones and ground classes), TASK-274b (paving: sidewalks, cycle paths, parking, squares), TASK-274c (urban green and wasteland), TASK-274d (street furniture, urban fences, infrastructure). Kept only as history; do not implement this spec. Whether villages still need anything from it is an open question of TASK-274a.
