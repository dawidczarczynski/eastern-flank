# TASK-274d: Real-scale look: Towns (5/6): street furniture

- **Status**: blocked
- **Layers**: presentation (`RoadFurniturePlanner`, `RoadFurnitureItems`, `RoadFurnitureMeshes`, `road_furniture.gdshader`), data (`data/visuals/road_furniture_rules.tres`)
- **Depends on**: TASK-274b (sidewalk positions) (soft: TASK-274c, TASK-273)
- **Sections**: ADR 0042; docs/GPU_SCATTER_PATTERNS.md §2, §8, §9; ADR 0039; ADR of TASK-274a; Implementation notes of TASK-218a
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Streets and estates get the small things that make them recognisable: lamps, benches, bins, bus shelters, carpet-beating frames and bin shelters.

## Decisions (human, 2026-12-24)

- Fences, walls, heating pipes, transformers and power lines moved to TASK-274f. (The filename still names them, because other files link to it.)
- Everything comes from rules by zone and street. No OSM points are used.
- Villages get one bus shelter at their main road, nothing else from this task.
- Look only.

## Defaults **[ASSUMPTION]** (rows and numbers in the rules file)

| Item | Where | Rule | Drawn to |
|---|---|---|---|
| Street lamp | as today (TASK-218a) | with a sidewalk: 0.5 m behind the kerb, every 40 m; modern pole, in zone 1 a lantern | 250 m |
| Bench with bin | zones 1–3, parks, squares | every 60 m along sidewalks ≥ 2 m, at the outer edge | 150 m |
| Single bin | zones 1–3 | every 80 m, not within 10 m of a bench | 150 m |
| Bus shelter | class 2–3 streets, zones 2–5 | every 500 m, both sides, ≥ 25 m from a junction | 400 m |
| Bus shelter, village | zones 7–8 | one per settlement, on the class 2–4 road point nearest its centre; none if that is > 300 m away | 400 m |
| Bollards | zone 1 | every 2 m along 30 % of the sidewalk stretches (hash) | 150 m |
| Advertising column | zones 1–2 | at 20 % of junctions | 250 m |
| Bike rack | zones 1–3 | at 20 % of the bus shelters | 150 m |
| Railing | zebra crossings on class 2 | 6 m on both sides of the crossing | 150 m |
| Carpet-beating frame ("trzepak") | zone 3 | one per block building ≥ 400 m², 10–20 m behind it, on lawn | 250 m |
| Bin shelter with recycling bins | zone 3 | one per 3 block buildings, ≤ 40 m away, beside a street or parking area | 250 m |

- **Technique**: the existing path of ADR 0042: the CPU plans stretches per chunk, the GPU derives the items. Items at buildings are stretches of one item. "One per village" sites are found once per map from the settlement rows of TASK-274a, like the junction sites.
- Bench, bin, bollard, rack and railing share one node per chunk, so few draws are added.
- Meshes are simple boxes and tubes ≤ 300 triangles, as the present furniture; a CC0 / CC-BY model is used where one fits that size. Bus shelter glass is opaque grey, no transparency. No lights are switched on.

## Acceptance criteria (testable)

- [ ] Each row above gives the stated spacing, side and zones on a fixture street; changing the `.tres` changes the plan.
- [ ] Along streets without a sidewalk, and on maps without town data, the existing furniture is identical to before.
- [ ] Lamps are moved, not doubled: the count per kilometre stays within ±5 %.
- [ ] No item stands on a carriageway, cycle path, bay, footprint, railway bed or water, or within 1 m of another item of this layer or a street tree (TASK-274c).
- [ ] At least 1.2 m of every sidewalk stays free beside an item.
- [ ] A village with a class 2–4 road near its centre has exactly one bus shelter; two villages have two; the result does not depend on the chunk order.
- [ ] Every block building ≥ 400 m² in zone 3 has at most one carpet-beating frame, on class 5 or 6 ground, on the side away from the street.
- [ ] GDScript reference and shader give the same items (existing twin test extended to the new kinds); two runs are identical; no `GameState.rng`.
- [ ] The chunk plan stays ≤ 20 ms on a worker for the densest Suwałki town chunk.
- [ ] LOW draws bus shelters, lamps and bin shelters only.
- [ ] New assets, if any, are credited in `credits.json`.
- [ ] Load: "scene built" grows by ≤ 0.2 s for `contact_battle` and `suwalki_battle` on the target GPU.
- [ ] Layer budget: ≤ 0.5 ms avg and ≤ 10 % draws at `town` and `village`, ≤ 0.2 ms at `stress` (series table in TASK-274b); all views hold 60 FPS.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [ ] Before / after images (`tools/side_by_side.sh`): the old town, an estate, a village bus stop; `tools/readme_screenshot.sh` re-run and checked.

## Playtest (for the human)

1. `contact_battle`, Suwałki centre at close zoom: lanterns, benches with bins, bollards; nothing blocks the sidewalk.
2. A block estate: a carpet-beating frame behind each block, bin shelters by the street.
3. A main street: bus shelters facing the road.
4. `suwalki_battle`: a village has one bus shelter at its main road.
5. Zoom out slowly: small things disappear without a visible jump.

## Player manual

None (look only).

## Out of scope

- Fences, walls, pipes, transformers, power lines (TASK-274f); building signs (TASK-273); night lighting; parked cars.

## Implementation notes

_Filled in by the agent when done._
