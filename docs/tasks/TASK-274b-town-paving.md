# TASK-274b: Real-scale look: Towns (3/6): sidewalks with kerbs, cycle paths, parking markings, square edges

- **Status**: to playtest
- **Layers**: presentation (`RoadRibbons`, `RoadPatchMesh`, `road.gdshader`), data (`data/visuals/town_paving.tres`)
- **Depends on**: TASK-274e (soft: TASK-270, TASK-273)
- **Sections**: ARCHITECTURE "Terrain rendering" (only the bullet Roads and rivers); ADR of TASK-274a; ADR 0039; Implementation notes of TASK-202, TASK-275b
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Town streets have sidewalks with kerbs in the surfaces Polish and Lithuanian towns use, red cycle paths and marked parking, instead of thin earth footpaths beside the road.

## Decisions (human)

- 2026-12-15 / 16: sidewalks come from rules, not from the OSM footway net; several surfaces (setts, slabs, pavers, asphalt).
- 2026-12-24: this task stops drawing OSM foot ways in towns (TASK-270 keeps service roads and bridges).
- 2026-12-24: foot ways inside parks stay, paved ones too.
- 2026-12-24: the kerb is painted in the road shader (concrete edge, shadow, normal), no real step.
- 2026-12-24: cycle paths only from OSM, red asphalt or pavers. No parked cars, only markings and bays along streets.
- 2026-12-24 (later): the red cycle paths are replaced in TASK-314: plain grey asphalt in every zone with a painted bicycle every 40 m.
- 2026-12-24: a large village gets a sidewalk on one side, about 1.5 m, along its main road; a small village none. This is the one exception to "no paving in villages".

## Defaults **[ASSUMPTION]** (all in `town_paving.tres`)

| Zone (TASK-274a) | Class 2 | Class 3 | Class 4 | Surface |
|---|---|---|---|---|
| 1 old town | 3 m, both sides | 2.5 m, both | 2 m, both | setts, granite kerb |
| 2 inner city | 3 m, both | 2.5 m, both | 2 m, both | slabs |
| 3 block estate | 3 m, both | 2.5 m, both | 2 m, both | slabs, worn |
| 4 detached houses | 2.5 m, both | 2 m, both | 1.5 m, both | grey pavers |
| 5 outskirts | 1.5 m, both | 1.5 m, both | – | asphalt |
| 6 wasteland, 7 village | – | – | – | – |
| 8 large village | 1.5 m, one side | 1.5 m, one side | – | grey pavers |

- Classes 1, 5 and 6 never get a sidewalk. "Main road" of a village = its class 2–3 roads.
- **One side** = the side with more buildings within 30 m, judged per stretch between two junctions, ties to the right; so the side changes only at a junction.
- **Green strip** of 2 m between kerb and sidewalk: classes 2–3 in zones 3–5, where the next footprint is ≥ 8 m from the carriageway.
- **Street bays**: 40 % of the class 4 stretches in zones 2–3 (hash) get parallel bays (2.5 × 6 m) between carriageway and sidewalk, where the room allows it.
- **Earth verges**: in zones 1–5 a street (classes 2–5) has no orange-brown earth shoulder (it stands out against the clean ground since TASK-274e): with a sidewalk the kerb takes its place, without one the ground class of TASK-274e runs up to the carriageway. Zones 6–8 and the open country keep today's verge.
- **Room**: a sidewalk narrows to 1.2 m before a footprint and stops where even that does not fit. Width changes run over 4 m.
- **Junctions**: sidewalks of neighbouring arms join in a 3 m rounded corner; an arm without one ends square. The kerb is painted lowered at zebra crossings (TASK-218a) and where a class 5 road joins.
- **Bridges and raised roads**: no sidewalk on the deck; it ends square before it.
- **Parking areas** (TASK-274a polygons ≥ 300 m²): rows of 2.5 × 5 m bays along the long axis with 6 m lanes. Squares and parking areas get a 0.3 m kerb line along the outline.
- **Cycle path**: 2 m, red asphalt in zones 3–6, red pavers elsewhere; also in villages and open country.
- **Technique**: extra lanes and strips in the existing per-chunk road mesh, painted by the shader; no new node, material or draw call. Geometry along unique roads needs mesh building, so it stays on the road workers.
- New CC0 texture only for pavers; setts and slabs come from TASK-274e.

**What still shows of the class 6 ways**: in zones 1–6 only cycle paths and the paved foot ways inside park / garden polygons (TASK-274a) are drawn as ribbons, and unpaved footpaths show as the trodden ground of TASK-274a; paved footways outside parks are gone. A park path keeps its OSM course and `surface` (no tag: pavers **[ASSUMPTION]**), 2 m wide, without a kerb. In zone 8 a foot way within 8 m of the new sidewalk is dropped. Everywhere else class 6 is drawn as today.

## Acceptance criteria (testable)

- [x] A fixture street per zone and class gives exactly the widths, sides and surfaces of the table; changing the `.tres` changes the result.
- [x] A class 6 run crossing a town border is cut at the zone cell edge: none inside, unchanged outside; a cycle path (id list of TASK-274a) runs through.
- [x] A paved foot way crossing a park polygon in a town is drawn inside the polygon and cut at its edge; plants keep off it.
- [x] `RoadGeometry`, hex road links, movement costs and the plant keep-off along foot ways are unchanged; plants also keep off the new sidewalks and bays.
- [x] No sidewalk, bay or parking row overlaps a footprint, water, a railway bed or another carriageway (fixture and one Suwałki town chunk).
- [x] A street in zones 1–5 has no earth verge on either side; outside the town it is unchanged.
- [x] Zone 8: one side only, never changing between junctions; zone 7: none.
- [x] Corners: two arms with sidewalks leave no gap wider than 0.1 m; an arm without one ends square.
- [x] A raised or bridge run has no sidewalk.
- [x] A 60 × 40 m parking polygon gives bays of 2.5 × 5 m, all inside the polygon, with lanes ≥ 6 m; one under 300 m² gives none.
- [x] Chunk plans add up to the whole-cut plan (as TASK-275b) and are identical on two runs; no `GameState.rng`.
- [x] Maps without town data give byte-identical road arrays.
- [ ] Kerb and bay lines fade out before they fall under a pixel; no shimmer at far zoom (screenshots).
- [ ] Load: "scene built" grows by ≤ 0.5 s for `contact_battle` (met: no growth) and ≤ 0.2 s for `suwalki_battle` on the target GPU (not confirmed: the scenario swings by ~3 s between runs with and without the paving).
- [x] Layer budget: ≤ 0.5 ms avg and ≤ 10 % draws at `town` and `village`, ≤ 0.2 ms at `stress`; all views hold 60 FPS.
- [x] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [x] Before / after images (`tools/side_by_side.sh`): `town`, a street close-up, a parking lot, a large village; `tools/readme_screenshot.sh` re-run and checked.

Order of work: foot ways and sidewalks, then corners and kerbs, then cycle paths, then parking and squares; tests green after each.

## Frame budget of the series (274e, b, c, d, f)

Each task has its own gate against the last recorded run. Rough estimates in ms, not measured:

| View | 2026-12-23 | Expected after the series | If every task uses its full budget |
|---|---|---|---|
| `town` | 9.72 | ~11.5 | 12.2 |
| `village` | 11.47 | ~12.4 | 14.0 |
| `stress` | 15.57 | ~16.0 | 16.6 (0.2 ms per task) |

Over budget (human, 2026-12-24): the series does not stop for performance. Optimise within the task first (at most two attempts); if a gate still fails, record the numbers in Implementation notes, add a separate optimisation task to the backlog (view, ms over, suspected cause) and go on with the next task. This applies to 274e, b, c, d and f.

## Playtest (for the human)

1. `contact_battle`, Suwałki town: sidewalks on both sides of the streets, setts in the centre, slabs at estates, pavers at houses; the thin earth footpaths are gone, but parks keep their paths.
2. Zoom in on a junction: rounded corners, a visible kerb, lowered at the zebra crossing.
3. Find a red cycle path, a marked parking lot and bays along an estate street.
4. `suwalki_battle`: a small village has no sidewalk; a large village (if one is in view) has one side only. Forest and field paths look as before.

## Player manual

"Maps from real terrain": one line – town streets are drawn with sidewalks, cycle paths and parking; they have no effect on movement or cover.

## Out of scope

- Service road ribbons and bridges (TASK-270); parked cars; `cycleway=*` and `sidewalk=*` tags on roads.
- Trees on the green strip (TASK-274c); lamps and bollards (TASK-274d).

## Implementation notes

**Technique.** No extra node, material or draw call. `RoadRibbonChunks` asks `TownPaving.look(run)` for each run in a town or on a cycle path; the lane that carries the earth verge in the open country becomes kerb, green strip, bays and sidewalk, painted by `road.gdshader` from the widths in the vertices (`TownPavingMesh`). Dropped foot ways also leave the junctions. `TownPavingRoom` measures the room beside a straight leg against each obstacle edge once instead of a distance query per point. `TownParking` lays the rows in the frame of the smallest rectangle round the car park and tries shifted layouts, keeping the one with the most bays, so the rows fit the mapped lanes. The index order is the painter's order: car park markings, sidewalks, then carriageways and junction patches. `VegetationMasks.paved_halves` keeps plants off. All numbers are in `data/visuals/town_paving.tres`. New CC0 texture: Poly Haven "Concrete Pavers" (`assets/third_party/textures/ground/pavers`).

**For TASK-274c / d / f:** `TownPaving.look(run) -> TownPavingLook` (null = open country): `points` / `along` are its cross sections, `side_at(interval, along, side)` gives INNER / OUTER / BAY / LOW in metres from the carriageway's edge (`half[interval]`). Green strip = 0.15 .. INNER where BAY is 0, sidewalk = INNER .. OUTER, side 1 = right of the run. `TownPaving.parking.rows(n)` gives the rows of bays.

**Frame suite** (RX 580, HIGH, against TASK-274e; `--compare` exit 0, recorded):

| View | 274e ms / draws | 274b ms / draws |
|---|---|---|
| start | 9.56 / 547 | 9.61 / 547 |
| overview | 8.56 / 523 | 8.60 / 523 |
| mid | 12.55 / 726 | 12.61 / 726 |
| shore | 11.60 / 703 | 11.68 / 703 |
| in_forest | 12.85 / 614 | 13.21 / 614 |
| crop_field | 12.54 / 545 | 12.59 / 545 |
| village | 11.42 / 519 | 11.48 / 519 |
| first_fight | 13.30 / 652 | 13.10 / 656 |
| stress | 15.57 / 845 | 15.60 / 845 |
| town | 9.91 / 707 | 9.87 / 707 |

**Load** ("scene built" of the final code, alternating runs with and without `TOWN_PAVING_OFF=1`): `contact_battle` 51.8 / 51.8 s with paving, 51.8 / 51.7 s without; `suwalki_battle` 43.3 / 43.3 s with, 43.6 / 40.4 s without (this scenario swings between ~40 and ~43 s in both variants). Before the review fixes `contact_battle` was 50.9 s with and 51.2 s without. The notes of TASK-274e say 47.1 / 37.7 s; the cause of the general difference is not known, it is there without the paving too. Planning all town cells takes 6.6 s of worker time on one thread (3.8 s without paving), spread over the road workers. A plan of the whole town has 407 k instead of 679 k ribbon points (the dropped foot ways).

**Deviations.**
- The corner radius follows the existing kerb return of the junction, not a fixed 3 m.
- No sidewalk between two one-way carriageways less than 15 m apart; pieces under 8 m are left out.
- Service roads without a surface tag are asphalt on paved ground, the others town gravel in grey.
- Unpaved park paths show only as trodden ground; foot way bridges in towns stay.
- A sidewalk may run on under the mouth of another road; the index order draws every carriageway over it. Where another chunk draws that road the order is not certain, so the sidewalk is cut out there (`TownPavingMesh.cut`, 0.15 m of overlap left under the edge; on the Suwałki town 421 m² of such overlaps before, 35 m² of edge slivers after).
- The line of a sidewalk shifts by 3 m over 18 m (`ease_m`: green strips, a wider road at a run's end); only narrowing before an obstacle takes 4 m. At a zebra the paving reaches the kerb and the line runs on.
- A road of class 1-5 that runs along beside a street limits its sidewalk like a building; short one-way links between two carriageways have none. The test on a real Suwałki chunk checks buildings; water, railway beds and roads are checked on fixtures.
- Rows of bays also keep off the width of the sidewalks beside them.

**Trodden ground (class 8 of TASK-274e).** The paths on lawns were dark blotches: now sandy brown (`gravel` instead of `dirt` in `town_look.tres`), with a border of 1.6 m to the grass instead of 4 m and a little more weight in `town_lookup`, so the one-cell line stays whole. No extra texture fetch.

**Known limits.** The carriageway itself still jumps where the data changes its width. Two streets side by side may lay their sidewalks over each other between them. Trees may stand on sidewalks (avenues of `tree_features.gd`: TASK-274c). Still images cannot show shimmer while zooming: for the playtest.
