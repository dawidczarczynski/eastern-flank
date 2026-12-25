# TASK-274f: Real-scale look: Towns (6/6): fences and walls, heating pipes, transformers, power lines

- **Status**: to playtest
- **Layers**: presentation (furniture chunk layer, fence and wire shaders), data (`data/visuals/town_fences.tres`)
- **Depends on**: TASK-274b (sidewalk edges) (soft: TASK-274c, TASK-274d, TASK-273)
- **Sections**: ADR 0042; docs/GPU_SCATTER_PATTERNS.md §2, §8, §9; ARCHITECTURE "Terrain rendering" (only the bullet Railway furniture); ADR 0039; TASK-198 (Assumptions, Implementation notes)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Industry, schools, cemeteries and houses have the fences they really have, and heating pipes, transformers and power lines show how the place is supplied.

## Decisions (human, 2026-12-24)

- Everything comes from rules by zone and street. No OSM lines or points are used.
- Villages get power poles with lines along the road and fences at houses. This is a second attempt after TASK-198, and the human knows that.
- Look only; rules for fences are TASK-312.
- 2026-12-25, after seeing the checkpoint images: the village fences are accepted and ship switched on.

## Village fences: not TASK-198 again

TASK-198 was reverted because "it simply looks bad", and its village-style plots were the wrong model for towns; the notes record no closer reason. The likely causes and the answer here **[ASSUMPTION]**:

| TASK-198 | Here |
|---|---|
| A guessed closed plot ring around every cluster, in villages and towns | Only a street-front line parallel to the road, no plots, no back or side fences |
| Four kinds picked per plot, a patchwork | One kind and height per row of neighbours |
| Fences on bare earth yards | Stands on the lawn ground of TASK-274e |
| Everything built, then judged | The human judges one village before the rest is built |

## Defaults **[ASSUMPTION]** (all in `town_fences.tres`)

| Item | Where | Rule |
|---|---|---|
| Village fence | zones 7–8, houses ≤ 30 m from a class 3–4 road | row = neighbours ≤ 40 m apart; 60 % of rows fenced; 1 m from the verge or sidewalk; wooden pickets 1.1 m, wire mesh 1.3 m or low hedge 1.2 m; a 3.5 m gate gap per house |
| House fence, town | zone 4 | as above, 80 % of rows; low clinker wall with panels 1.3 m, or metal panels |
| Concrete panel fence, 2 m | borders of industrial and railway areas ≥ 0.5 ha | |
| Metal panel fence, 1.5 m | building types school and kindergarten | rectangle around the building + 15 m, cut back at roads and other buildings (no school grounds in the data) |
| Wire mesh fence, 1.5 m | borders of allotments and pitches | |
| Wall, 2 m | borders of cemeteries; zone 2 gaps ≤ 8 m between street-front buildings | plaster or brick; a 3 m passage in yard walls |
| Heating pipes | zone 5 within 300 m of zone 3 | along 15 % of the class 3–5 stretches (hash), 6 m from the road, two pipes on supports 0.8 m high, a 5 m portal over side roads |
| Transformer station | zones 3–5, 7, 8 | one per 300 m cell, none within 300 m of an OSM building of type transformer tower; brick tower in villages, kiosk in towns |
| Power line | zones 5, 7, 8, along class 3–4 roads | concrete or wooden poles 9 m high every 40 m, 2 m off the road edge, four sagging wires; opposite the sidewalk |

- Every border fence has a gap (road width + 2 m) where a road or path crosses it, and at least one 5 m gate towards the nearest road.
- Estates (zone 3) stay unfenced. The heating-plant chimney is left out: tagged chimneys are already drawn as OSM buildings.
- **Technique**: fence panels, posts, pipes and poles are stretches with GPU-derived items as in ADR 0042, with polygon borders as extra courses next to the roads. Wires follow the railway wires (one line mesh per chunk, widened to about a pixel and faded), a CPU plan because each span needs the heights of two poles. The transformer is a single item.
- Mesh fences are drawn with a pattern that turns into an even tint before it shimmers. Walls and concrete panels cast near shadows, wire does not. Range: fences 300 m, walls, transformers and pipes 500 m, poles 800 m, wires 400 m.

## Checkpoint (before anything else is built)

- [x] Village fences alone are built first. Before / after images (`tools/side_by_side.sh`) of one village at zoom 0.4, 1.2 and 5 go to the human; work on the other items' polish and on more villages waits for the answer. In an unattended run: build the rest with `village_fences_enabled = false`, attach the images and leave the decision open. (It was an unattended run; accepted by the human on 2026-12-25: village fences on.)
- [x] `village_fences_enabled` in the `.tres` switches off only the village fences; everything else is then unchanged (test).

## Acceptance criteria (testable)

- [x] Each table row gives the stated kind, height, offset and share on a fixture (shares ± 10 percentage points over 200 rows); changing the `.tres` changes the plan.
- [x] A row of houses has one kind and height; a gap over 40 m starts a new row; each house has one gate gap.
- [x] No fence, wall, pipe or pole crosses a carriageway, sidewalk, cycle path, footprint, railway bed or water; pipe portals over side roads and wires are the only things above a road.
- [x] A border shared by two polygons gets one fence (the higher one), not two.
- [x] A school next to a road has its fence cut back to the road edge; one with no room gets none.
- [x] Wires hang between consecutive poles only, sag 0.5–1.5 m and stay ≥ 5 m above every road.
- [x] Poles stand ≥ 3 m from lamps, street trees and bus shelters.
- [ ] Reference and shader twin give the same items; any chunk order and two runs give the same result; no `GameState.rng`.
- [x] Maps without town data are unchanged; hex terrain, cover, movement and line of sight are unchanged.
- [x] The chunk plan stays ≤ 20 ms on a worker for the densest Suwałki town chunk, or the reason is in the notes.
- [x] LOW draws walls, concrete panels and poles only.
- [x] New assets are CC0 or CC-BY and credited in `credits.json`.
- [x] Load: "scene built" grows by ≤ 0.3 s for `contact_battle` and `suwalki_battle` on the target GPU.
- [x] Layer budget: ≤ 0.5 ms avg and ≤ 10 % draws at `town` and `village`, ≤ 0.2 ms at `stress` (series table in TASK-274b); all views hold 60 FPS.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [x] Before / after images also of an industrial area, a cemetery and a house district; `tools/readme_screenshot.sh` re-run and checked.

## Playtest (for the human)

1. Look at the village checkpoint images: do the street-front fences look right? If not, they are switched off by data and the rest stays.
2. `suwalki_battle`, a village: poles with sagging wires along the road, one transformer tower.
3. `contact_battle`, Suwałki: concrete panels around industry, a fence at a school, walls at a cemetery, heating pipes at the outskirts with a portal over a side road.
4. Zoom out and pan: wires and mesh fences fade without flicker; no fence cuts a road or a house.

## Player manual

None (look only).

## Out of scope

- Cover, movement, line of sight, damage to fences (TASK-312); field fences; high-voltage pylons between towns; railway wires (TASK-219c).

## Implementation notes

### Technique
- Fences, walls, pipes and poles are ADR 0042 stretches (CPU plans the lines, the GPU derives every panel and post from `INSTANCE_ID`). New in this layer: every *vertex* takes its own point of the line (`town_line.gdshaderinc`), so panels bend and climb without gaps, and an instance reads its stretch from a table instead of searching. `TownFenceItems` is the GDScript twin.
- Everything that belongs to an area, school, street, row or cell is made once per map from its own neighbourhood and cached (`TownFences.once`, maker outside the lock); a chunk only cuts by position. Poles and rows are cached one by one: a whole street at a time cost 11.1 s of worker time at the start of `contact_battle`, now 1.2 s.
- Patterns finer than a pixel become their even tint; fences fade over the last quarter of 300 m, walls sink over the last tenth of 500 m. Shadows: walls only, first cascade (`town_walls`).
- Switches: `TOWN_FENCES_OFF=1` (layer off), `TOWN_VILLAGE_FENCES=0` / `1` (village fences off / on, whatever the rules say). No assets were added; no ADR (ADR 0042 is followed).
- Architecture: docs/ARCHITECTURE.md "Town fences and supply".
- Fences keep off street furniture, trees, sheds, playground things, beds, graves, car parks and each other (`TownFenceSpace.thing_room`, `TownFenceCrowd`); stations are at least 150 m apart and never in allotments or cemeteries. All these distances are in the `.tres`.
- Two chunk layers: `town_fences` (500 m) and `town_supply` (poles, stations, pipes; drawn to 800 m). Both have the `view` start rule in `chunk_rings.tres`. The ring of `town_supply` is the street furniture's (`supply_ring_m` 600 m, built to 900 m): further out it had to plan that furniture itself. Without these two, `contact_battle` loaded 1.1 s longer.

### Checkpoint: village fences
Accepted by the human on 2026-12-25, so `village_fences_enabled = true` is shipped; the switch and its test stay. Images (left without the layer, right with it): `.screenshots/compare/274f_village_z0.4.png`, `_z1.2`, `_z5`, and one per kind: `274f_village_pickets_z0.3.png`, `_hedge_z0.4`, `_wire_z0.4` (`suwalki_battle`, 26.0;29.9 / 26.35;29.72 / 25.2;30.3 / 41.76;29.19).

### Whole-map probe (headless, village fences on, a separate check that walks the lines)

| | contact_battle | suwalki_battle |
|---|---|---|
| lines: borders / schools / yard walls / house rows (pieces) | 564 / 84 / 66 / 4868 | 19 / 7 / 0 / 181 |
| length m | 70084 / 4507 / 123 / 58938 | 1553 / 280 / 0 / 2334 |
| on a carriageway, path, sidewalk, bay, car park, footprint, railway bed or water | 0 | 0 |
| in street furniture, a tree, a shed, a grave | 0 | 0 |
| two lines within 0.85 m for more than 3 m | 0 | 0 |
| borders without an opening of 4.7 m | 0 of 165 | 0 of 16 |
| panels, poles, stations: sum of the chunks / whole map / twice | 60151 / 60151 / 0 | 1953 / 1953 / 0 |
| poles / spans, shortest span | 798 / 663, 25.0 m | 307 / 228, 27.0 m |
| nearest lamp or street item / street tree | 3.24 / 3.25 m | 3.26 m / none near |
| sag | 0.50-1.50 m | 0.50-1.38 m |
| lowest wire over the ground / over a road | 7.1 / 7.1 m | 6.2 / 7.3 m |
| transformers: tower / kiosk, least distance | 213 / 199, 150.3 m | 130 / 0, 153.2 m |
| heating pipes (length, portals) | 5 (504 m, 2) | 0 |

With the village fences off the violations are 0 on both maps too.

### CPU plan time
Method: headless, one thread, all chunks, village fences on, road furniture planned before. Cold = empty caches, warm = second pass.

| | avg ms | worst ms | chunks over 20 ms | whole map s |
|---|---|---|---|---|
| contact_battle cold | 15.7 | 506 | 230 of 1290 | 20.3 |
| contact_battle warm | 3.2 | 60 | 56 | |
| suwalki_battle cold | 1.8 | 42 | 14 of 850 | 1.5 |
| suwalki_battle warm | 0.4 | 14 | 0 | |

**Why some chunks cost more than 20 ms:** a border, school or row of houses is made whole by the first chunk that touches it (worst: one border 348 ms, one row 228 ms) and only cut by the others. About 85 km of row lines are walked in steps of about 0.7 m, and a step costs about 35 us in GDScript (road segments 14, footprints 10). By stage, `contact_battle`: row fences 7.7 s, borders 4.5, rows 1.5, poles 1.1, schools 0.9, yards 0.2, pipes 0.1. Splitting the road segments into 8 m lists saved only 10 % and was dropped.

**Why on the CPU (CLAUDE.md):** where a line may run depends on paving looks, footprints, railway beds, water, parking rows, raised roads, neighbouring fences and street furniture; the GPU has none of these as data and cannot join houses to a row or find the higher of two fences. The output is one stretch per piece; panels, posts, sizes and draw are the GPU's. Wires need the ground at both poles (a small line mesh). Workers only.

### Frame suite (2026-12-25, RX 580, HIGH, village fences on)
**Recorded run** (`tools/perf.sh --suite --compare --record`, idle machine): **exit 3**. All averages are within the limit (`town` +0.37 ms); flagged is the worst single frame of `town` and `first_fight` (more than 20 % worse). Recorded under the human's rule for this series (over a budget: record, add an optimisation task, go on): TASK-318.

| view | avg ms | change | draws | change | worst frame ms | before |
|---|---|---|---|---|---|---|
| start | 9.67 | +0.02 | 562 | +5 | 10.0 | 9.8 |
| overview | 8.67 | +0.06 | 539 | +6 | 9.0 | 8.8 |
| mid | 12.68 | +0.06 | 741 | +7 | 13.3 | 13.2 |
| shore | 11.58 | -0.04 | 714 | +5 | 11.9 | 12.0 |
| in_forest | 12.97 | +0.09 | 655 | +16 | 13.9 | 15.0 |
| crop_field | 12.54 | -0.10 | 574 | +6 | 13.3 | 14.8 |
| village | 11.33 | -0.13 | 542 | +14 | 11.9 | 11.9 |
| first_fight | 12.98 | +0.08 | 670 | +6 | **23.7** | 15.6 |
| stress | 15.96 | +0.12 | 859 | +7 | 85.4 | 100.4 |
| town | 10.43 | +0.37 | 764 | +32 | **15.2** | 12.3 |

An earlier run the same day, on a slower machine state, was not recorded: exit 3, `town` +0.56 ms (limit 0.5).

| view | avg ms | against the recorded row | draws | change | hitch ms |
|---|---|---|---|---|---|
| start | 9.89 | +0.24 | 562 | +5 | 10.30 |
| overview | 8.87 | +0.26 | 538 | +5 | 9.26 |
| mid | 13.00 | +0.38 | 741 | +7 | 13.65 |
| shore | 11.95 | +0.33 | 714 | +5 | 12.31 |
| in_forest | 13.34 | +0.46 | 655 | +16 | 13.97 |
| crop_field | 13.00 | +0.36 | 574 | +6 | 13.72 |
| village | 11.82 | +0.36 | 542 | +14 | 13.71 |
| first_fight | 13.24 | +0.34 | 666 | +2 | 14.63 |
| stress | 16.19 | +0.35 | 853 | +1 | 87.39 |
| town | 10.62 | **+0.56** | 764 | +32 | 15.10 |

Every view is slower than its recorded row, also those without a fence. So the parent commit (0889aa50, a worktree) was measured the same day, alternating with this tree, twice each; and this tree three times each with `TOWN_FENCES_OFF=1` and without:

| view | recorded | parent today | this tree | layer off | layer on |
|---|---|---|---|---|---|
| town | 10.06 | 10.28 / 10.34 | 10.69 / 10.71 | 10.34 / 10.36 / 10.39 | 10.71 / 10.65 / 10.69 |
| village | 11.46 | 11.76 / 11.75 | 11.79 / 11.77 | 11.69 / 11.64 / 11.70 | 11.73 / 11.78 / 11.75 |
| first_fight | 12.90 | 13.21 / 13.59 | 13.70 / 13.31 | 13.26 / 13.51 / 13.26 | 13.42 / 13.86 / 13.67 |
| stress | 15.84 | 16.30 / 16.36 | 16.11 / 16.26 | 16.03 / 16.30 / 16.26 | 16.18 / 16.22 / 16.22 |

The machine is 0.25 ms (`town`) to 0.5 ms slower than when the row was recorded. The layer itself costs 0.32-0.39 ms in `town`, 0.1-0.3 ms in `first_fight` (runs differ by 0.4), up to 0.2 ms in `in_forest` and under 0.1 ms elsewhere. `first_fight` sits near the limit whatever is drawn: single runs reach +0.96 ms with the layer and +0.69 ms on the parent commit. An earlier run of this round had a hitch of 27 ms there; the six later runs with the layer stayed under 15 ms.

### Load (`LOAD_FULL=0`, as the game loads; "scene built" of the load timeline, alternating, nothing else running, village fences on, s)

| | off | on | mean |
|---|---|---|---|
| contact_battle | 23.09 / 23.04 / 23.04 | 23.17 / 23.33 / 23.26 | +0.20 |
| suwalki_battle | 18.68 / 18.98 / 18.74 | 18.82 / 18.86 / 18.87 | +0.05 |

Stages: `chunk_prebuild` contact 2928 / 2881 / 2892 off, 2996 / 3058 / 3045 ms on; `town_furniture` +50 ms (main thread). The chunks outside the start view follow after the first frame, as for every other layer.

### Images (left without the layer, right with it; `.screenshots/compare/274f_*.png`)
`contact_battle`: `industry_pipes_z0.5` and `industry_z1.5` (64.0;38.0), `pipes_portal_z0.6` (67.2;20.0, yaw -65), `cemetery_z1.0` (63.2;34.45), `school_z0.5` (63.8;22.75), `houses_z0.4` (62.64;40.54), `power_line_z0.5` (14.05;38.05, also a brick transformer tower and an allotment fence), `allotments_z0.5` (65.13;31.62), `yard_wall_z0.4` (61.21;23.55, yaw 180).

### Open criteria
- **Reference and shader twin**: chunk order, two makings and `GameState.rng` are proved by tests and the probe. The shader itself was not read back from the GPU: a test compares its constants and the instance table with the GDScript twin, and the images show the items on their lines.
- **Frame suite gate**: exit 3 in the recorded run too, on the worst single frame of `town` and `first_fight`; follow-up TASK-318.

### Limits
- Two streets that meet may put poles 2 m apart (one pair on the maps, no wire between them); no wires run across a junction from one street to the next.
- A school fence is a rectangle around the buildings, because the data has no school grounds; it keeps off mapped car parks.
- A cemetery wall opens where mapped or drawn graves lie on its line.
- Only 5 heating pipes find room in `contact_battle`, none in `suwalki_battle`. The hash salt of the pipes was picked so that one of them has portals; the share is still the table's 15 %.
- Yard walls are rare and short (gaps up to 8 m less the 3 m passage).
- Wire mesh is thin: beyond about 100 m mostly its posts show.
- LOW also keeps the low clinker wall (it is a wall), without the metal panels on it.
- The "before" images were rendered after the code, with `TOWN_FENCES_OFF=1`.
