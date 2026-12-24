# TASK-274f: Real-scale look: Towns (6/6): fences and walls, heating pipes, transformers, power lines

- **Status**: blocked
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

- [ ] Village fences alone are built first. Before / after images (`tools/side_by_side.sh`) of one village at zoom 0.4, 1.2 and 5 go to the human; work on the other items' polish and on more villages waits for the answer. In an unattended run: build the rest with `village_fences_enabled = false`, attach the images and leave the decision open.
- [ ] `village_fences_enabled` in the `.tres` switches off only the village fences; everything else is then unchanged (test).

## Acceptance criteria (testable)

- [ ] Each table row gives the stated kind, height, offset and share on a fixture (shares ± 10 percentage points over 200 rows); changing the `.tres` changes the plan.
- [ ] A row of houses has one kind and height; a gap over 40 m starts a new row; each house has one gate gap.
- [ ] No fence, wall, pipe or pole crosses a carriageway, sidewalk, cycle path, footprint, railway bed or water; pipe portals over side roads and wires are the only things above a road.
- [ ] A border shared by two polygons gets one fence (the higher one), not two.
- [ ] A school next to a road has its fence cut back to the road edge; one with no room gets none.
- [ ] Wires hang between consecutive poles only, sag 0.5–1.5 m and stay ≥ 5 m above every road.
- [ ] Poles stand ≥ 3 m from lamps, street trees and bus shelters.
- [ ] Reference and shader twin give the same items; any chunk order and two runs give the same result; no `GameState.rng`.
- [ ] Maps without town data are unchanged; hex terrain, cover, movement and line of sight are unchanged.
- [ ] The chunk plan stays ≤ 20 ms on a worker for the densest Suwałki town chunk, or the reason is in the notes.
- [ ] LOW draws walls, concrete panels and poles only.
- [ ] New assets are CC0 or CC-BY and credited in `credits.json`.
- [ ] Load: "scene built" grows by ≤ 0.3 s for `contact_battle` and `suwalki_battle` on the target GPU.
- [ ] Layer budget: ≤ 0.5 ms avg and ≤ 10 % draws at `town` and `village`, ≤ 0.2 ms at `stress` (series table in TASK-274b); all views hold 60 FPS.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [ ] Before / after images also of an industrial area, a cemetery and a house district; `tools/readme_screenshot.sh` re-run and checked.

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

_Filled in by the agent when done._
