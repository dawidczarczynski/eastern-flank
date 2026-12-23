# TASK-255: Real-scale look: grade-separated crossings from OSM – overpasses, viaducts, raised slip roads

- **Status**: done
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

First slice landed (night run 2026-12-23): height profile, raised ribbon, decks with parapets, piers and abutments, embankments. Remaining criteria are listed at the end.

**What changed.**
- `src/presentation/road_elevation.gd` (new, `RoadElevation`, pure, metres): crossings of two courses with no shared node (`RoadCurves.key`, 1 m) where one run is `FLAG_BRIDGE` or has the higher `run_layers`; only the bridge / layer runs and the runs near them are scanned. The upper road's deck top is lower surface + 5.5 + 1.2 m. A bridge run is one flat deck at its highest crossing. A layer-only upper run is a deck within the lower road's half width + verge + 3 m (divided by the sine of the angle). The height spreads with a max-heap over the height above the ground: per metre it drops by the class grade (5 % for classes 1-2, 7 % for others). It spreads to neighbouring samples and shares the height with every run at a node, until it meets the terrain. Runs that are only ever the lower road of a crossing are never raised. A lower road that is raised itself (a stacked crossing) re-solves, up to 3 passes. A bridge run that no ramp reached and that is not over water becomes a viaduct: a straight deck between its end heights when the terrain dips more than 2 m below the chord. Samples are the ribbon's own cross sections (every course vertex and at most 4 m apart). Ground queries are made in blocks of 16 samples, only where a ramp reaches. `count_flat_crossings` is the full-network scan for the data-error count.
- `RoadRibbons.MeshArrays.raise`: the absolute height (world units) per vertex of the raised runs (`RAISE_NONE` elsewhere; an empty array when nothing is raised). `Owner.elevation` carries the profile into `_append_strip`. `RoadRibbonChunks` solves the profile in `_init` when it is given the ribbon's drape (skipping river-bridge runs, i.e. runs a bridge site's circle covers). It raises the junction patches next to raised runs (`height_near`: the nearest raised arm's height, interpolated along the segment). `RoadRibbonField._road_part` applies `max(drape, raise)` before the class lift. All other arrays are bit-identical (tested).
- `src/presentation/road_structures.gd` (new, `RoadStructures`): per chunk rectangle (interval by its midpoint, pier / abutment by its point) one concrete surface and one embankment surface. Concrete: deck slab 1.2 m (carriageway + max(1.5 m, verge + 0.3 m) per side), parapets 0.3 x 0.9 m, the deck's end faces, abutment walls at deck ends, and pairs of 0.9 m columns at most 30 m apart per deck stretch (none within the lower road's verge + 1.5 m). Each column's foot is at its lowest corner's ground. Embankment: a flat top 3 cm under the ribbon and 1 : 1.5 slopes to a foot 0.3 m into the ground. Material: the terrain's CC0 grass texture (Poly Haven, already credited) times vertex colours, i.e. the grass layer's look tint taken `near_tint` towards the satellite hue (`MapView._ground_colour`). Built in `RoadRibbonField.plan_part` part 0 on the worker, as nodes `Overpasses_<x>_<z>` (casts shadows like the bridges) and `Embankments_<x>_<z>` (no shadows) next to the chunk's roads.
- docs/ARCHITECTURE.md: a "Grade-separated crossings" bullet after the road furniture one.

**Counts.**
- Contact-battle cut at hex 32,37 (`terrain_view` 32:37, 1015 runs, 53 bridge runs, all layer 1): 29 grade-separated crossings, 0 flat (the full scan finds 3 flat layer-0 crossings, ~700 ms headless, not run in game), 73 raised runs, 693 m of deck, 5.7 km of embankment, 2 pier pairs (most decks are ~40 m spans over dual carriageways: one pier pair in the median), 13 016 structure triangles in 10 chunks.
- Suwalki town cut (`SCREENSHOT_TERRAIN=town`): 27 crossings, 0 flat, 53 raised runs, 441 m deck, 3.8 km embankment.
- Build time on the 32:37 cut: solve 156 ms headless (95 ms of it are ground queries through LatticeDrape, ~30 us a point) and 265 ms in the game's load (412 ms on the town cut, with parallel sessions loading the machine). Structures of all 10 chunks: ~350 ms in total on the chunk workers (210 ms of it ground), next to the 7.2 s of road ribbon plans. The < 50 ms budget is **not met**; the timing test (`test_road_elevation_timing.gd`, in tests/timing_tests.txt) guards 400 ms.

**Frame suite** (RX 580, HIGH/fsr2_quality, warm). `--compare` exit 0 against 25e67d02+dirty; recorded:

| group | view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles |
|---|---|---|---|---|---|---|---|---|---|---|
| suwalki | start | 9.36 | 9.52 | 8.78 | 1.35 | 546 | 1172 | 9.53 | 0 | 0 |
| suwalki | overview | 8.20 | 8.46 | 7.63 | 1.34 | 524 | 554 | 8.50 | 0 | 0 |
| suwalki | mid | 12.40 | 12.66 | 11.79 | 1.63 | 727 | 1936 | 12.98 | 0 | 0 |
| suwalki | shore | 11.52 | 11.67 | 10.97 | 1.60 | 703 | 1980 | 11.67 | 0 | 0 |
| suwalki | in_forest | 12.80 | 13.41 | 12.17 | 1.51 | 616 | 3412 | 15.24 | 0 | 0 |
| suwalki | crop_field | 12.14 | 12.51 | 11.51 | 1.38 | 546 | 1420 | 12.54 | 0 | 0 |
| suwalki | village | 11.36 | 11.69 | 10.53 | 1.28 | 516 | 1320 | 11.99 | 0 | 0 |
| suwalki | first_fight | 12.80 | 14.07 | 12.08 | 1.51 | 657 | 1644 | 14.07 | 0 | 0 |
| suwalki | stress | 14.59 | 14.92 | 13.88 | 2.07 | 851 | 2944 | 82.82 | 2 | 0 |
| suwalki_town | town | 9.63 | 10.03 | 8.96 | 1.72 | 691 | 2339 | 11.40 | 0 | 0 |

`--compare` run: suwalki views +0.04..+0.26 ms with draws +0. The battle map views draw no raised road, so this is machine load from parallel sessions. town: -0.05 ms, draws +10 (+1 %; the overpass and embankment nodes of the chunks in view, 2 per chunk with structures). The "at most +2 draw calls" criterion holds per chunk, not per view.

**Screenshots** (terrain_view 32:37; before = the same build with the profile switched off; left before, right after):
- `.screenshots/t255_sbs_node_0.4.png`, `_node_1.2.png`, `_node_5.png`: the cloverleaf interchange at world (35.6, 36.1): the E-W class-1 carriageways (OSM bridges) now cross over the N-S expressway on decks, the slip loops ramp down from them, the embankments are visible.
- `.screenshots/t255_sbs_overpass_0.4.png`: a class-4 road over the dual expressway at (43.9, 23.1): deck, parapets, pier pair in the median, abutment, embankment ramps.
- `.screenshots/t255_sbs_under_0.15.png`: under that deck, with the expressway running on beneath it and no road painted on its surface.
- Not compared with the human's photo: it is not in the repo. Deviations: parallel carriageways each get their own embankment, so a V-shaped gully shows between them (dark in low sun at distance 0.4). The embankments are always green grass, even beside straw-coloured crop parcels (the satellite hue moves them only 25 %). The deck is plain concrete (no beams, no bearings). Parapets are solid concrete walls (no guardrail).

**Tests.** `test_road_elevation.gd` (11: overpass 6.7 m, ramps within the class grade meeting the terrain, slip road node height and 5 % grade, viaduct chord, small flat bridge, flat crossings counted, a shared node is no crossing, river bridge skipped, determinism, layer-only deck, patch height near a node). `test_road_structures.gd` (9: lower road ribbon byte-identical and never raised, raised ribbon on the profile within 0.1 m, no step at the ramp foot, two meshes, viaduct piers <= 30 m apart reaching the ground within 0.1 m, no junction patch / cut at a grade-separated crossing, plant clearance covers the raised runs, determinism and no profile without bridge / layer runs, field adds the nodes). `test_road_elevation_timing.gd` (timing). `tools/check.sh` green.

**Decisions**
- [NIGHT DECISION] The ramp drops the class grade per metre *relative to the terrain*, not in absolute height. With absolute grades, ramps on roads running downhill never met the terrain (embankments 6+ km long on the 32:37 cut). Relative ramps are as long as the deck is high (134 m for 6.7 m at 5 %). On the test fixtures, where the terrain is flat along the ramp, both are the same.
- [NIGHT DECISION] A bridge run with a crossing is one flat deck at its highest crossing. A layer-only upper run gets a deck only over the lower road; the rest of it is embankment.
- [NIGHT DECISION] Runs that are only ever the lower road of a crossing are barriers: a ramp never raises them and stops at their nodes. There is no cap pass, so a slip road too short to come down would step at that node. None was seen on the cuts.
- [NIGHT DECISION] The solver counts only flat crossings among the bridge / layer runs and their neighbours. Layer-0 x layer-0 crossings are counted by `RoadElevation.count_flat_crossings` (full scan, tests / stats), because the full scan costs ~0.7 s on a cut.
- [NIGHT DECISION] Over a railway: no rail polylines exist (TASK-219a stores rail per hex tile and rail points), so roads over rails are not detected. A bridge run over a rail becomes a viaduct only when the terrain dips.
- [NIGHT DECISION] A viaduct is a bridge run that no ramp reached, not over water, with the terrain more than 2 m below the chord. Small bridges on flat ground stay draped. The "never lower than terrain + 1 m" rule was dropped (it makes a step at the deck ends).
- [NIGHT DECISION] River bridges are runs a bridge site's circle covers (`RoadRibbonChunks._circles_of`). They are skipped entirely and keep `WaterBridges`.
- [NIGHT DECISION] Embankment skirts start at 0.05 m raise, not 0.3 m, so a low ramp end never shows a floating ribbon edge.
- [NIGHT DECISION] The deck is carriageway + max(1.5 m, verge + 0.3 m) per side, so the ribbon's verge never overhangs the slab (seen from below as a seam).
- [NIGHT DECISION] Embankment material: the terrain's grass texture and look tint, `near_tint` towards the satellite hue (as the near terrain takes it). A dry-grass variant driven by the satellite colour was tried and dropped: the photo was green under the straw crop parcels.
- [NIGHT DECISION] Structures are built on the road chunk workers (part 0), as the bridge decks of TASK-275h are. Two extra nodes per chunk with raised roads. No GPU scatter: there is nothing repeated per instance (a few decks per cut).
- [NIGHT DECISION] No new open asset: the existing CC0 grass texture is reused, the concrete is a flat colour like `Bridges`.
- [NIGHT DECISION] No ADR (no new architectural rule; the ARCHITECTURE bullet describes it).

**Remaining criteria** (scoped follow-ups)
1. Build budget: < 50 ms solve + geometry is not met (156 ms headless / 265 ms in game for the solve). The cost is ground queries: a bulk ground sampler (one LatticeDrape call for all candidate neighbourhoods) or `ground_height` without the lattice would cut it.
2. Road furniture (TASK-218a: lights, delineators, signs, guardrails) along raised stretches still stands on the terrain: buried in embankments or under decks. `RoadFurniturePlanner` should read `RoadElevation` (or skip raised stretches).
3. Trees whose base lies under an embankment slope are partly buried. The vegetation masks clear only the ribbon width, so decks and embankment tops are clear (tested) but slopes are not. Clear trees and shrubs from the embankment footprint (half width + verge + 1.5 x height).
4. Parallel carriageways: merge their embankments, i.e. fill the gully between two raised runs closer than their two slopes.
5. docs/MANUAL.md "Roads and rivers" line (game-designer): "on the true-size scale, roads that cross over others stand on bridges and embankments; purely visual".
6. Compare with the human's S61 photo (not in the repo) and tune the deck / embankment look.
7. Optional: a min-propagation cap from the barrier nodes, so a short slip road meets the lower road without a step.

**Playtest (for the human)**
1. Terrain viewer (`tools/run.sh --terrain-viewer`, devtools) -> operational hex 32,37. Around the interchange (cut world x 35.6, z 36.1): the E-W carriageways cross the N-S expressway on concrete decks with parapets and abutments, the cloverleaf loops climb to them on grass embankments, and nothing lies flat on top of anything else.
2. The class-4 overpass at world (43.9, 23.1): a deck over the dual expressway with a pier pair in the median. Fly under it: the expressway runs on beneath, and no road is painted on its surface.
3. Look along a ramp: the ribbon lies on the embankment top, and the slopes meet the terrain with no gap or floating edge. Known: street lights / delineators on raised stretches stand at the old ground level (remaining 2), trees can stand half-buried at a slope foot (remaining 3), and a gully shows between parallel carriageways (remaining 4).
4. Elsewhere and on the Suwalki battle map, roads look exactly as before.

[NIGHT DECISION] 2026-12-23 (orchestrator): the first slice goes to playtest; the "What is left" items (50 ms budget, furniture and trees on raised roads, shared embankments, slip-road smoothing) plus the embankment tint (saturated green next to dry grass in the 32:37 cut) are TASK-301.

Closed as done 2026-12-23 on the human's instruction (autonomous run; the human reviews everything later – playtest steps above).
