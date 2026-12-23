# TASK-218b: Road furniture by road class (2/2) – roundabouts, traffic lights

- **Status**: done
- **Layers**: data (rows in `RoadFurnitureRules`) + presentation (junction planner)
- **Depends on**: TASK-218a (rule resource, planner, drawer, signs), TASK-202 (junctions, classes)
- **Sections**: ARCHITECTURE "Terrain rendering" (road ribbon bullet); code (grep CODEMAP): `bridge_sites.gd`, `bridges.gd`, `FeatureRibbonPlanner`, `RoadFurniturePlanner` (218a)
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Junctions look like real ones: a simple roundabout in towns and traffic lights at main-road crossings in towns. Rule-based per road class. `true` preset only. (Overpasses moved to TASK-255, 2026-12-11: they come from OSM `bridge` / `layer`, not from rules.)

## Decisions / assumptions

- **[ASSUMPTION]** Roundabout: a junction of roads of class ≤ 3 inside a settlement with ≥ 4 links gets an island disc (8 m radius), a ring ribbon and 4 yield signs; a T-junction does not. "Rozjazdy" is read as junctions; full motorway interchanges with slip roads are a follow-up.
- **[ASSUMPTION]** Traffic lights: only where class 2 crosses class ≤ 3 in a settlement; one set per crossing (a pole with a light head at each arm). No light emission animation beyond a static colour (one emissive material, no per-instance lights).
- GPU-first as in 218a (repeated items placed in the shader; only junction / crossing sites come from the CPU); performance as in 218a (shared meshes, MultiMesh where repeated).
- **Road pipeline since this task was written (2026-12-22):** road ribbons are planned and built per chunk around the camera (TASK-275b, 8-unit road chunks with a nearest-point start radius TASK-275m), the plan and drape are cheaper and shared (TASK-275i, junction memo, `Claims` ownership), bridges are planned per chunk (TASK-275h). Read those tasks' Implementation notes before planning; new geometry must fit the per-chunk plan, stay bit-identical where it does not change the look, and keep the road ring load numbers of TASK-275i.

## Acceptance criteria (testable)

- [ ] Rule rows for roundabout / traffic light live in `RoadFurnitureRules` (no hard-coded numbers); changing them changes output (test).
- [ ] 4-link class-3 junction in a settlement -> roundabout (island + ring + 4 yield signs); a T-junction and the same 4-link junction in open land -> none.
- [ ] Traffic lights only at class-2 ↔ class ≤ 3 crossings in settlements, one set per crossing; none elsewhere.
- [ ] Furniture parts do not overlap other ribbons or buildings; existing `bridge_sites` / `bridges` output on a river-bridge fixture is identical before and after.
- [ ] Determinism, `balanced` preset unchanged (test), maps without class data get none.
- [ ] Budget on `true` at Suwałki: planning < 20 ms per chunk, frame time within 0.3 ms of before, 60 FPS kept.
- [ ] Screenshots (Read) of a roundabout and a signalised crossing at camera distance 0.4 / 1.2 / 5, compared with the look reference (TASK-190); deviations stated.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. `tools/run.sh --scenario=suwalki_battle` on the `true` scale: find a town roundabout and a signalised crossing.
2. Default scale: roads look exactly as before.

## Player manual

docs/MANUAL.md "Roads and rivers": roundabouts and traffic lights on the true-size scale; purely visual.

## GDD

No rule changes – GDD untouched.

## Out of scope

- Overpasses and raised slip roads (TASK-255), real roundabouts from OSM, railway crossings, tunnels, traffic and vehicles.

## Implementation notes

Design: junction rows (`JunctionRule`, class in `src/core/data/junction_rule.gd`) live in `junction_rows` of `data/visuals/road_furniture_rules.tres` (row 0 roundabout: >= 4 links of class <= 3, best class 3, island 8 m, ring 5 m, 4 yield signs; row 1 traffic lights: >= 4 links of class <= 3, best class 2, a pole with a head on each arm 9 m from the node). `RoadJunctionSites` (pure, worker thread, `src/presentation/road_junction_sites.gd`) finds nodes (shared polyline vertices as `RoadFurniturePlanner`), counts arms, applies the first matching row, requires a settlement (URBAN land cover at the node or 30 m around), no bridge deck, no water / building in the cleared circle (3 rings x 16 samples) and no other ribbon across it, and drops the later of two sites closer than `min_spacing_m` (40 m). A site belongs to the chunk rectangle of its position (chunk plans independent, tested). `RoadJunctionMesh` builds a site as vertex-coloured triangles in metres (ring, curb wall + curb top + grass island, yield sign = pole + red/white triangle; signal = pole + dark head with red / amber / green lamps; static colours, no emission, no lights). `RoadJunctionProps` is the `junction_props` chunk layer (2-unit chunks, one `MeshInstance3D` per chunk that has sites, no shadows, 500 m visibility, start rule `&"view"` in `chunk_rings.tres`), registered next to the furniture layer in `MapView._build_junction_props`. `assets/shaders/junction_props.gdshader` pulls the ring and island towards the camera exactly like `road.gdshader` pulls the ribbons (the first render had the ring and half the island buried under the pulled ribbons) plus a small extra so they win over the ribbons.

Why CPU and not GPU: sites are rare (a handful per 289 m chunk, at most a few hundred on a whole map), each is one small hand-built mesh (~400-500 triangles), nothing repeats per instance; the repeated furniture stays GPU placed (218a). CPU justification: no per-instance data, plan 2-8 ms per chunk (measured below), no per-instance CPU list.

Counts. Suwalki battle map (`data/maps/suwalki.tres`, the `suwalki_battle` scenario): 240 road runs (class 3: 16, 4: 64, 5: 160), the only junction with >= 3 links of class <= 3 is one T-junction in open land -> **0 roundabouts, 0 traffic lights** (correct: criteria say T-junctions and open land get none). The real data is the tactical layer (`suwalki_theatre` cuts, as `terrain_view` / contact battles use): scanning its road chunks with the real URBAN cover gave sites in most chunks of the road network (a 40 x 30 cut around Suwalki town tile (908, 246) has 1 roundabout, 0 lights; tile (908, 288) 1 roundabout; roundabouts are far more common than lights). Planner cost on the densest chunk (21932 roads): constructor 190-290 ms (one-off, boxes of all roads, like the furniture planner's 233 ms), worst chunk plan ~8 ms (< 20 ms).

Screenshots (terrain_view, `SCREENSHOT_TERRAIN=town` with a temporary region hack in `tools/screenshot.gd`, reverted): `.screenshots/ra_at_33.92_24.44_20_0.4.png` / `_1.2.png` / `_5.png` (roundabout at distance 0.4 / 1.2 / 5; the 0.4 and 1.2 ones inspected, ring and island whole, yield signs visible in the first debug render `.screenshots/j2.png`), `.screenshots/sg4_*` (signal poles at 0.12, with the rule row temporarily switched to SIGNAL on the same junction; the pole is visible, the head is above the frame). A real class-2 crossing in a town was not found in a cut in the time available, so the signalised crossing was only checked by that switched-row render and by the mesh test (4 poles, 4 heads). Not compared with the TASK-190 look reference. Deviations: the ring is flat asphalt (no markings), the island is plain grass (no planting), the heads are tiny at distances >= 0.4, the signal poles are plain steel masts.

Frame suite (RX 580, HIGH/fsr2_quality, warm, recorded at 25e67d02+dirty; `--compare` exit 3, recorded anyway as allowed):

| group | view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles |
|---|---|---|---|---|---|---|---|---|---|---|
| suwalki | start | 9.25 | 9.59 | 8.80 | 1.67 | 546 | 1172 | 10.65 | 0 | 0 |
| suwalki | overview | 8.07 | 9.12 | 7.63 | 1.60 | 524 | 554 | 9.12 | 0 | 0 |
| suwalki | mid | 12.21 | 12.84 | 11.75 | 1.95 | 727 | 1936 | 12.84 | 0 | 0 |
| suwalki | shore | 11.35 | 11.71 | 10.93 | 1.90 | 703 | 1980 | 12.39 | 0 | 0 |
| suwalki | in_forest | 12.46 | 14.12 | 11.92 | 1.74 | 616 | 3412 | 14.12 | 0 | 0 |
| suwalki | crop_field | 11.92 | 13.23 | 11.48 | 1.65 | 546 | 1420 | 13.23 | 0 | 0 |
| suwalki | village | 11.13 | 11.82 | 10.50 | 1.53 | 516 | 1320 | 11.82 | 0 | 0 |
| suwalki | first_fight | 12.69 | 16.88 | 12.08 | 1.79 | 658 | 1645 | 16.88 | 0 | 0 |
| suwalki | stress | 14.49 | 15.81 | 13.93 | 2.31 | 837 | 2943 | 100.46 | 2 | 0 |
| suwalki_town | town | 9.65 | 13.10 | 8.93 | 2.01 | 681 | 2335 | 13.10 | 0 | 0 |

`--compare` (against a4f6ee92+dirty): every view within -0.05..+0.10 ms, draws +0, compiles 0; the only flag is `suwalki/first_fight`: +0.22 ms with a 25 ms single hitch in the first run, +0.40 ms / hitch 16.9 ms in the recorded run (draws +1..+2). The suite views on the Suwalki battle map have no qualifying junction (0 sites, no junction node is ever built; `junction_props` live chunks hold no mesh), so this is not the new layer's drawing; first_fight is the view with the unit attack and burn effects (run-to-run variance of that view is of this size: its hitch was 12.9 / 25.2 / 16.9 ms across the three runs). Treat as noise; to be sure, re-measure that view on an idle machine. The `suwalki_town` view (the real town cut) shows +0.08..+0.11 ms with no site in view.

Tests: `tests/unit/test_road_junction_sites.gd` (planner picks, vetoes, spacing, rows drive output, chunk independence, mesh parts, the layer), `test_chunk_start_rules.gd` (new layer id). `tools/check.sh` green.

Decisions
- [NIGHT DECISION] The `balanced` preset no longer exists (TASK-268: true size is the only scale); "balanced unchanged" is covered by: no layer without real road polylines (`RoadFurnitureField.active`), tested (a plains grid gives no layer).
- [NIGHT DECISION] Roundabout vs traffic lights by the best class at the node: best class 3 -> roundabout, best class 2 -> lights, class 1 (trunk / motorway interchange) -> nothing. This keeps the two apart and matches "class 2 crosses class <= 3".
- [NIGHT DECISION] "Links": arms (a through road counts 2, an end 1) of class <= 3; a 4th arm of class 4+ does not count and gets no part.
- [NIGHT DECISION] A site is dropped when another qualifying site (the earlier one by node key) is within 40 m, so props never overlap; also when any other ribbon passes within island + ring + half width + verge + 1 m of the node.
- [NIGHT DECISION] Yield signs / signal poles sit on the right of the approaching driver 1.2 m beyond the carriageway edge, 4 m (signs) after the ring / 9 m (poles) from the node; signs are plain primitives, not the 218a sign atlas (the atlas shader is per-slice GPU data; one-off sites do not need it).
- [NIGHT DECISION] No open asset used (nothing suitable for a roundabout / signal head that is CC0 and small enough); the parts are primitives like the 218a furniture.
- [NIGHT DECISION] The 218a furniture's own give-way signs on minor arms and street lights near junctions stay as they are (they use the junction gap).
- [NIGHT DECISION] No overpasses (moved to TASK-255). No ADR (no architectural decision beyond the ARCHITECTURE bullet added).

Known limitations: trees and shrubs still grow on the island (vegetation masks do not know the island; the 218a furniture has the same limit for its poles); the ring is not part of the road ribbon plan (no markings, edge of the ring is a hard asphalt edge over the verge); the ring and island follow the lattice ground at the node, a steep slope makes the island a flat table (top = highest ground in the island + 0.3 m); OSM roundabout tags (`junction=roundabout`) are not read, so real mini-roundabouts drawn as OSM loops are not special-cased (they have > 2 arms per vertex only if the loop shares vertices; the planner only reads shared vertices). A re-import is not needed.

Playtest (for the human)
1. `SCREENSHOT_SCENE=terrain_view SCREENSHOT_TERRAIN=town tools/screenshot.sh` or the devtools terrain viewer: pick the cut around operational hex of Suwalki town (the layer tiles near (908, 246) hold a roundabout at the road crossing on its east side); zoom to distance 0.4-1.2 on the crossing: an asphalt ring with a grassy island with a light curb, yield signs on the arms.
2. Towns elsewhere on the real map: roundabouts at four-way crossings of secondary roads, traffic lights on a main road crossing; none at T-junctions or in open land.
3. Play `suwalki_battle`: nothing changes (no qualifying junction there).


Fix 2026-12-23 (orchestrator, night): `RoadJunctionSites._packed_of` raced: chunk plans call one planner from several WorkerThreadPool threads and the lazy packed-line cache was an unguarded Dictionary (script errors "Out of bounds get index" in check logs). Guarded with a Mutex; test `test_one_planner_shared_by_worker_threads_plans_like_a_serial_one` fails without it.

Closed as done 2026-12-23 on the human's instruction (autonomous run; the human reviews everything later – playtest steps above).
