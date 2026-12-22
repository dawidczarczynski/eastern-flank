# TASK-255: Real-scale look: grade-separated crossings from OSM – overpasses, viaducts, raised slip roads

- **Status**: ready
- **Layers**: presentation (height profile of the road network, deck / pier / embankment geometry, raised road ribbon); importer untouched (data already in `RoadGeometry`)
- **Depends on**: TASK-202 (road polylines, junction rules), TASK-108c (bridges: deck builder, `WaterBridges`) (soft: TASK-219a railway data, TASK-218a guardrails / parapets, TASK-134 drape)
- **Sections**: ARCHITECTURE "Terrain rendering" (road ribbon bullet); code (grep CODEMAP): `road_ribbons.gd`, `road_junctions.gd`, `road_curves.gd`, `water_bridges.gd`, `bridges.gd`, `bridge_sites.gd`, `feature_ribbons.gd`, `road_geometry.gd`
- **Model**: opus (graph height solver, new geometry matched to the terrain)
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Where OSM says one road passes over another, it really does in the battle: the overpass stands on a deck with piers and abutments, its approaches and the slip roads climb on embankments, and the road below runs on underneath, as at the S61 interchange (operational hex 32,37; the human's aerial photo from 2026-12-11). Today these crossings lie flat on the ground, one over the other. `true` preset only.

## Decisions / assumptions

- **Source = OSM, not rules.** A road crossing is grade-separated when the two runs cross without a shared node and one of them is a bridge run (`FLAG_BRIDGE`, OSM `bridge=yes|viaduct|…`) or has a higher `layer`. Both are already stored per run (`RoadGeometry.run_flags`, `run_layers`); no re-import. This replaces the rule-based overpasses of TASK-218b, which no longer draws them.
- **Which road is up**: the bridge run, or else the run with the higher `layer`. A crossing with neither (two layer-0 ways without a node, a data error) stays flat and is counted in the build stats.
- **[ASSUMPTION] Deck height**: the deck top is the lower road's surface + 5.5 m clearance + 1.2 m deck. Over a railway (TASK-219a data when present) it is rail + 7.0 m + 1.2 m. A bridge run over neither (a valley viaduct) runs straight between its two end heights and is never lower than the terrain + 1 m. River bridges keep `WaterBridges` as they are.
- **[ASSUMPTION] Height profile** (a "road elevation solver", pure, in metres): every vertex of a bridge run gets its deck height. From each deck end the height spreads along the connected runs: approaches, slip roads, and roads that join at a node. The ramp drops at most 5 % on classes 1–2 and 7 % on the others until it meets the terrain. Where two ramps meet, the higher one wins. Nodes shared by runs have one height (no step at a junction). Deterministic; worked out once per map / cut.
- **[ASSUMPTION] Geometry**:
  - **Deck**: carriageway + 2 × 1.5 m wide, 1.2 m thick, with concrete parapets. A deck end stands on an abutment wall.
  - **Piers**: a pair of piers every ≤ 30 m of span, standing on the terrain.
  - **Embankments**: a raised stretch above 0.3 m gets a trapezoid skirt with 1 : 1.5 side slopes from the verge edge down to the terrain, in the ground material (grass / dry grass).
  - **Draw calls**: everything merged into at most 2 meshes, one for concrete and one for embankments; nothing per instance.
- The road ribbon (`RoadRibbons`) is lifted by the profile instead of draped on the terrain; markings, junction patches and kerb returns stay as in TASK-202. The road below is unchanged.
- No trees, shrubs or grass on decks or embankment tops: the plant clearance reads the raised stretches. The embankment slopes may carry grass.
- Visual only: movement rules are untouched. TASK-133 / TASK-206 must treat a grade-separated crossing as no connection; this is noted there, not implemented here.
- **Road pipeline since this task was written (2026-12-22):** road ribbons are planned and built per chunk around the camera (TASK-275b, 8-unit road chunks with a nearest-point start radius TASK-275m), the plan and drape are cheaper and shared (TASK-275i, junction memo, `Claims` ownership), bridges are planned per chunk (TASK-275h). Read those tasks' Implementation notes before planning; new geometry must fit the per-chunk plan, stay bit-identical where it does not change the look, and keep the road ring load numbers of TASK-275i.

## Acceptance criteria (testable)

- [ ] **Overpass**: a fixture with a class-1 road at grade and a class-4 bridge run (`layer` 1, no shared node) crossing it at 90°. The deck top is 6.7 m ± 0.1 above the class-1 surface at the crossing. Every ramp grade is ≤ the class limit. The class-1 ribbon is byte-identical to before.
- [ ] **Raised ribbon**: on the raised stretches, no ribbon vertex is more than 0.1 m off the deck / embankment top. The ramp meets the terrain with no step > 0.05 m.
- [ ] **Slip road**: a slip road joined at a deck end rises with the profile. Its node height equals the deck's within 0.01 m, and its grade is ≤ 5 %.
- [ ] **Viaduct**: a bridge run over a valley fixture (no road below) gets a straight deck between its end heights. Piers reach the ground within 0.1 m, at most 30 m apart.
- [ ] **Flat cases**: two layer-0 runs crossing without a node or bridge flag stay flat and are counted. A grade-separated crossing has no junction patch and no cuts (RoadJunctions).
- [ ] **River bridges**: `bridge_sites` / `bridges` / `WaterBridges` output on the river-bridge fixture is identical before and after.
- [ ] **Plants**: none on decks or embankment tops (mask test).
- [ ] **Determinism and fallbacks**: same input twice gives identical meshes. `balanced` preset and maps without roads are unchanged (test).
- [ ] **Build budget**: solver + geometry < 50 ms for the contact-battle cut at hex 32,37 (headless, timing test in `tests/timing_tests.txt`). At most +2 draw calls; frame time within 0.3 ms of before on `true`.
- [ ] **Screenshots**: `SCREENSHOT_SCENE=terrain_view` at operational hex 32,37 (the S61 interchange) at camera distance 0.4 / 1.2 / 5, before / after side by side (`tools/side_by_side.sh`). Read them and compare with the human's photo of the node: overpass over the expressway, slip roads on embankments, no flat overlap. Deviations stated.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Terrain viewer (`tools/run.sh --terrain-viewer`, devtools) → operational hex 32,37 on the `true` scale. The crossing road goes over the expressway on a deck with piers. The slip roads climb on embankments and meet the deck without a step.
2. Fly under the deck. The expressway runs on beneath it, with no road painted on its surface.
3. Look along a ramp. The embankment slopes blend into the terrain, with no gaps, floating edges or trees on the road.
4. On the default scale, roads look exactly as before.

## Player manual

docs/MANUAL.md "Roads and rivers": on the true-size scale, roads that cross over others stand on bridges and embankments; purely visual, no rule change.

## GDD

No rule changes – GDD untouched.

## Out of scope

- Movement over / under crossings (TASK-133 / TASK-206), destroying overpasses (TASK-220).
- Railway bridges and level crossings (TASK-219b/c).
- Tunnels (`layer` < 0 with `tunnel`: still not drawn).
- Noise screens and signs (TASK-218a).
- Cuttings dug into the terrain heightfield: the lower road stays at the terrain height.
- Importer tags `embankment` / `cutting` / `bridge:structure` (possible follow-up if the rule heights look wrong).

## Implementation notes

_Filled in by the agent when done._
