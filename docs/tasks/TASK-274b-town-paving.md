# TASK-274b: Real-scale look: Towns (3/6): sidewalks with kerbs, cycle paths, parking markings, square edges

- **Status**: blocked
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

- [ ] A fixture street per zone and class gives exactly the widths, sides and surfaces of the table; changing the `.tres` changes the result.
- [ ] A class 6 run crossing a town border is cut at the zone cell edge: none inside, unchanged outside; a cycle path (id list of TASK-274a) runs through.
- [ ] A paved foot way crossing a park polygon in a town is drawn inside the polygon and cut at its edge; plants keep off it.
- [ ] `RoadGeometry`, hex road links, movement costs and the plant keep-off along foot ways are unchanged; plants also keep off the new sidewalks and bays.
- [ ] No sidewalk, bay or parking row overlaps a footprint, water, a railway bed or another carriageway (fixture and one Suwałki town chunk).
- [ ] A street in zones 1–5 has no earth verge on either side; outside the town it is unchanged.
- [ ] Zone 8: one side only, never changing between junctions; zone 7: none.
- [ ] Corners: two arms with sidewalks leave no gap wider than 0.1 m; an arm without one ends square.
- [ ] A raised or bridge run has no sidewalk.
- [ ] A 60 × 40 m parking polygon gives bays of 2.5 × 5 m, all inside the polygon, with lanes ≥ 6 m; one under 300 m² gives none.
- [ ] Chunk plans add up to the whole-cut plan (as TASK-275b) and are identical on two runs; no `GameState.rng`.
- [ ] Maps without town data give byte-identical road arrays.
- [ ] Kerb and bay lines fade out before they fall under a pixel; no shimmer at far zoom (screenshots).
- [ ] Load: "scene built" grows by ≤ 0.5 s for `contact_battle` and ≤ 0.2 s for `suwalki_battle` on the target GPU.
- [ ] Layer budget: ≤ 0.5 ms avg and ≤ 10 % draws at `town` and `village`, ≤ 0.2 ms at `stress`; all views hold 60 FPS.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [ ] Before / after images (`tools/side_by_side.sh`): `town`, a street close-up, a parking lot, a large village; `tools/readme_screenshot.sh` re-run and checked.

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

_Filled in by the agent when done._
