# TASK-274d: Real-scale look: Towns (5/6): street furniture

- **Status**: to playtest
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

- [x] Each row above gives the stated spacing, side and zones on a fixture street; changing the `.tres` changes the plan.
- [x] Along streets without a sidewalk, and on maps without town data, the existing furniture is identical to before.
- [x] Lamps are moved, not doubled: the count per kilometre stays within ±5 %.
- [x] No item stands on a carriageway, cycle path, bay, footprint, railway bed or water, or within 1 m of another item of this layer or a street tree (TASK-274c).
- [x] At least 1.2 m of every sidewalk stays free beside an item.
- [x] A village with a class 2–4 road near its centre has exactly one bus shelter; two villages have two; the result does not depend on the chunk order.
- [x] Every block building ≥ 400 m² in zone 3 has at most one carpet-beating frame, on class 5 or 6 ground, on the side away from the street.
- [x] GDScript reference and shader give the same items (existing twin test extended to the new kinds); two runs are identical; no `GameState.rng`.
- [ ] The chunk plan stays ≤ 20 ms on a worker for the densest Suwałki town chunk.
- [x] LOW draws bus shelters, lamps and bin shelters only.
- [x] New assets, if any, are credited in `credits.json`.
- [ ] Load: "scene built" grows by ≤ 0.2 s for `contact_battle` and `suwalki_battle` on the target GPU.
- [ ] Layer budget: ≤ 0.5 ms avg and ≤ 10 % draws at `town` and `village`, ≤ 0.2 ms at `stress` (series table in TASK-274b); all views hold 60 FPS.
- [x] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [x] Before / after images (`tools/side_by_side.sh`): the old town, an estate, a village bus stop; `tools/readme_screenshot.sh` re-run and checked.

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

### Technique
- ADR 0042 path. `TownFurniture` is made on the main thread (`MapView._add_town_furniture`, about 0.1 ms: paving, footprints, road index) and given to `RoadFurnitureField`. Away from towns the chunk plan is exactly `plan_rect`; in a town `apply` plans the planner's stretches once over the rectangle grown by `margin_m`, crops them, moves the lamps behind the kerb and adds the items. Each item is a one-item stretch (`slice_of`, `free` = no earthwork height). No per-instance upload.
- Chosen once per map, never per chunk, and cached (computed outside the mutex, on workers): village shelters, and the estates' carpet frames and bin shelters (`TownFurnitureYards`, per cell of `bin_shelter_cell_m`). Street trees, town places and squares are indexed on the first worker that plans. A village whose shelter would overlap that of a lower-numbered one gets none (two centres at one point: one shelter).
- New kinds: `LANTERN`, `STREET_SET` (bench with bin, bin, rack, railing, bollard), `SHELTER`, `BIN_SHELTER`, `YARD` (carpet frame, column). The two sets are one mesh each, the variant in `UV.x`; the shader (`is_set`) collapses the others.
- Places covered by `BuildingMask` are refused (the shader would drop them); a lamp then takes the next free place or stays where it stood.
- Numbers: `data/visuals/town_furniture.tres` (`TownFurnitureRules.problem()` checks them); draw distances in `road_furniture_rules.tres`. Procedural meshes, no new assets.
- LOW: `GraphicsQuality` `town_furniture_small` off leaves out `STREET_SET` and `YARD`. The quality is chosen once at start-up and no layer reacts to a change during a battle, so there is nothing to re-apply.
- `TOWN_FURNITURE_OFF=1` switches the layer off (added to `GODOT_WIN_ENV` of `tools/screenshot.sh`). The "every kind has a row" loop of `test_road_furniture.gd` runs over `ROW_KINDS`.

### API for TASK-274f
- `MapView.road_furniture().items_in(rect_m)`: Array of `{item (TownFurniture.Item), position (m), dir, half (along, across), lift}`; yard items also carry `block`.
- `TownFurniture.distance_to(item, point)`; `TownFurniture.stands_at(planner, point, radius)` for one question. Pure, any thread.
- Lamps that did not move are not in the items; they stay planner stretches.

### Whole-map probe (`contact_battle`, 43 x 30 chunks, 4042 items, headless)

| check | count |
|---|---|
| blocks with two carpet frames / two bin shelters | 0 of 324 / 0 of 162 |
| on a carriageway, cycle path, parking bay, footprint, railway bed or water | 0 |
| pairs under 1 m (boxes under 0.9 m) | 0 |
| sidewalk left under 1.2 m beside an item | 0 |
| listed but not drawn (building mask) | 0 |
| moved lamps near a street tree | 3 at 1.10-1.12 m from centre (0.97-0.99 m from the box corner) |

Cycle paths, bays, rails, water, footprint mask and chunk borders also have fixture tests. No zebra of a class 2 road exists in `contact_battle` or `suwalki_battle` (275 and 8 zebras, all class 4), so no railing can be pictured in them; `test_railings_stand_both_sides_of_a_class_2_zebra_only` covers the rule.

### CPU plan time
Method: headless, all chunks, `apply(rect)` minus `plan_rect(rect)` of the same chunk, the 40 chunks with most items; paving looks made before (2.0 s for all runs, shared with the road ribbons). Cold = first pass with empty furniture caches, warm = second pass.

| | avg ms | worst ms |
|---|---|---|
| base road furniture plan | 13.9 | |
| town part, cold | 125 | 466 |
| town part, warm | 35 | 83 |

Warm stages (avg ms): racks and benches 8.6, road index 6.6, bollards 6.4, lamps 4.5, bins 4.4, plan over the margin +1.6. Cold adds the yard cells and village sites (19 s of worker time over the whole map). In game the worst `furniture` chunk goes from 109-123 ms to 141-176 ms and the layer's worker time from 1.05 s to 2.0 s.

**Why on the CPU (CLAUDE.md):** an item's place depends on the paving looks, road widths, junctions, footprints, railway beds, water, parking rows, trees and on the other items (1 m gaps, 1.2 m of sidewalk); the GPU has none of these as data and cannot resolve items against each other. The CPU output is one stretch per item (a few hundred a chunk at most); shape, transform and draw stay on the GPU. It runs on workers only.

### Frame suite (`tools/perf.sh --suite --compare --record`, exit 0, RX 580, HIGH, recorded)

| view | avg ms | change | draws | change | hitch ms |
|---|---|---|---|---|---|
| start | 9.65 | +0.04 | 557 | +10 | 9.8 |
| overview | 8.61 | +0.01 | 533 | +10 | 8.8 |
| mid | 12.62 | -0.12 | 734 | +8 | 13.2 |
| shore | 11.62 | +0.01 | 709 | +6 | 12.0 |
| in_forest | 12.88 | +0.02 | 639 | +7 | 15.0 |
| crop_field | 12.64 | +0.07 | 568 | +5 | 14.8 |
| village | 11.46 | +0.00 | 528 | +9 | 11.9 |
| first_fight | 12.90 | +0.08 | 664 | +8 | 15.6 |
| stress | 15.84 | +0.18 | 852 | +7 | 100.4 |
| town | 10.06 | +0.02 | 732 | +7 | 12.3 |

Other runs gave stress +0.08, +0.16 and +0.26 ms.

### Load (`screenshot.sh`, "scene built", alternating)
`contact_battle`: off 34.93 / 34.06 s, on 34.21 / 35.02 s (mean +0.12 s, spread +-0.9 s); prebuild off 13.5 / 12.7 s, on 12.7 / 13.5 s. These runs still had a 70 ms main-thread stage, since moved to a worker (0.1 ms) and not re-run. `suwalki_battle` (3 pairs, before the review fixes): off 22.97 / 21.58 / 21.34, on 22.07 / 21.59 / 21.41.

### Open criteria
- **Chunk plan <= 20 ms**: not met (35 ms warm, 125 ms cold on top of the base plan); moved to TASK-315.
- **Load <= 0.2 s**: the means are within it, but the noise is far larger than the limit, and `suwalki_battle` was not re-measured after the review fixes.
- **Layer budget**: met at `town` and `village`; `stress` +0.08, +0.26, +0.16, +0.18 ms in four runs (limit 0.2).

### Limits
- Only lamps of the old furniture move; signs and other items stay where they were, also on a sidewalk or bay.
- A frame or bin shelter that would crowd one of a neighbouring yard cell is left out, not moved.
- Squares get benches round their ring, parks only along park paths.
- A block building is >= 400 m2 in zone 3 with a block type, levels or height, or no tags at all.
- A village shelter may stand on a class 4 dirt track, as the rule says.
- The "before" images were rendered after the code, with `TOWN_FURNITURE_OFF=1`.
