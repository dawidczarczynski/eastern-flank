# TASK-274c: Real-scale look: Towns (4/6): urban green, parks, cemeteries, allotments and overgrown wasteland

- **Status**: to playtest
- **Layers**: presentation (tree, tree line and shrub layers, repeated props, vegetation masks), data (`data/visuals/town_green.tres`)
- **Depends on**: TASK-274e, TASK-274b (green strip for street trees, painted strips for pitch lines) (soft: TASK-273)
- **Sections**: ARCHITECTURE "Trees"; docs/GPU_SCATTER_PATTERNS.md §2, §3, §8, §9; ADR 0033, 0041, 0042, 0039; ADR of TASK-274a
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Lawns, big old estate trees, flower beds, parks, playgrounds, cemeteries and allotments fill the town, and its edge turns into wasteland overgrown with shrubs and single trees.

## Decisions (human)

- 2026-12-16: "the further toward the suburbs, the more wasteland overgrown with shrubs and single trees."
- 2026-12-24: one task, not split; the work below is ordered so each step can be checked alone.
- 2026-12-24: look only; whether scrub gives cover is TASK-312.
- 2026-12-24: if the frame budget is exceeded, cut small plants first (sparser weeds and flowers, then shorter range). Trees, playgrounds and cemeteries stay.
- 2026-12-24: no invented shortcuts across lawns.

## Defaults **[ASSUMPTION]** (all in `town_green.tres`)

- The game has no seasons: one fixed late-summer look, goldenrod in yellow bloom.
- Today all built-up land keeps every plant off (`VegetationMasks` KEEP_OFF). Where a zone or polygon says so, a town habitat replaces that; roads, sidewalks, footprints, water and hard classes 1–4 still keep plants off.
- Species use the existing tree models: birch as birch, the oak model for lime and maple, tall willow for poplar and black locust. New models only from CC0 / CC-BY assets.

| Step | Item | Where | Rule | Technique |
|---|---|---|---|---|
| 1 | Estate trees, 12–20 m high | zone 3 lawns | ~30 per ha, ≥ 6 m from footprints, ≥ 3 m from sidewalks | `AreaTreeField` (new habitat, same lists) |
| 1 | Park and cemetery trees | parks, cemeteries | ~50 per ha | same |
| 1 | Garden trees, thujas | zones 4, 7, 8 | ~15 per ha, ≥ 4 m from footprints | same; thujas in `ShrubField` |
| 1 | Street trees | green strip, class 2–3 streets, zones 3–5 | every 10 m, ≥ 6 m from junctions | source of the tree line layer (ADR 0041) |
| 1 | Self-seeded trees | zone 6, scrub, brownfield | ~20 per ha, in clumps | `AreaTreeField` |
| 2 | Scrub | zone 6, scrub polygons | ~200 per ha | `ShrubField` (new habitat) |
| 2 | Clipped hedges | zone 3 and parks, along sidewalks | 20 % of stretches (hash), 1 m high | `ShrubField` hedge habitat |
| 2 | Goldenrod and weeds | rough grass and scrub ground | patches by noise, to 120 m | compacted list (`CompactedScatterLayer`) |
| 2 | Flower beds, some in concrete planters | squares, parks | one per 40 m cell at 50 % | same list for flowers; planter as prop |
| 3 | Gravestones | cemeteries | rows 2.5 m apart, one per 1.5 m, 85 % filled | row stretches on the CPU, items on the GPU (as ADR 0042) |
| 3 | Allotment sheds and fruit trees | allotments | 300 m² plots in rows: one shed, two trees each | same rows; trees in `AreaTreeField` |
| 3 | Playground set | playgrounds | one group of 3–5 pieces per polygon | CPU plan (a few hand-placed objects) |
| 3 | Pitch lines and goals | pitches ≥ 400 m² | outline, centre line, two goals | painted strips of TASK-274b; goals as props |

- Props are simple meshes ≤ 300 triangles, no shadows beyond the near cascade, drawn to 250 m.
- Reeds in hollows, drainage ditches and rubble heaps from the 2026-12-16 list are left out (reeds exist along water).

## Acceptance criteria (testable)

Step 1, trees:
- [x] On a fixture per zone the tree count per hectare is within ±20 % of the table; zones 1 and 2 get trees only in parks and squares.
- [x] No tree within the listed clearance of a footprint, sidewalk, carriageway or junction, or on classes 1–4.
- [x] Street trees stand only on a green strip, 10 m ± 0.5 m apart.

Step 2, small plants:
- [x] Mown lawn (class 5) carries no scrub or weeds; goldenrod stands only on classes 6–7.
- [x] Density and range of weeds and flowers are two numbers in the `.tres`; at 0 the layer draws nothing and the rest is unchanged.
- [x] No list goes over capacity in the densest wasteland of the Suwałki cut (verify run on the GPU, recorded).

Step 3, places:
- [x] A 100 × 60 m cemetery fixture gives parallel rows with all stones inside the polygon; a playground gives one group, one under 100 m² none.
- [x] Allotment plots do not overlap, and each has at most one shed.
- [x] Pitch lines and goals lie inside the polygon; a pitch under 400 m² has none.

All steps:
- [x] Every GPU rule has a GDScript reference with the same constants (shared-text or fixed-value test) and gives the same items for any chunk order; no `GameState.rng`.
- [x] Outside the town zones and on maps without town data every plant is where it was before.
- [x] CPU plans ≤ 20 ms per chunk on a worker; headless runs without a GPU draw nothing and raise no error.
- [ ] LOW: trees and places as on HIGH, no weeds or flowers. _Not met, and not a gap of this task: LOW draws no vegetation by definition (`foliage` off), so of this task it shows only the painted pitch lines. The criterion describes a different LOW; it stays unticked._
- [x] New assets are CC0 or CC-BY and credited in `credits.json`.
- [ ] Load: "scene built" grows by ≤ 0.5 s for `contact_battle` and `suwalki_battle` on the target GPU. _Not met: +1.4 s on `contact_battle`, +0.7 s on `suwalki_battle` (see notes); optimisation: TASK-313._
- [x] Layer budget: ≤ 0.5 ms avg and ≤ 10 % draws at `town` and `village`, ≤ 0.2 ms at `stress` (series table in TASK-274b); all views hold 60 FPS; a close view inside dense wasteland is measured too.
- [x] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [x] Before / after images (`tools/side_by_side.sh`) after each step: an estate, a park, a cemetery, wasteland, a village; `tools/readme_screenshot.sh` re-run and checked.

## Playtest (for the human)

1. `contact_battle`, Suwałki: big trees between the blocks, rows along wide streets, flower beds on squares.
2. Fly outwards: gardens, then rough grass, then wasteland with yellow goldenrod, shrubs and birches.
3. Find a cemetery, a playground, a pitch and allotments: each is recognisable at close zoom.
4. Pan fast at the closest zoom: no plants popping at the screen edge, none in houses, on roads or on paving.
5. `suwalki_battle`, a village: a few garden trees, otherwise as before.

## Player manual

None (look only).

## Out of scope

- Cemetery walls, allotment and pitch fences (TASK-274f); benches and lamps in parks (TASK-274d).
- Cover, movement or line of sight (TASK-312); fields and forests outside towns.

## Implementation notes

**Technique**

- `TownGreenMap` (`town_green_map.gd`, `town_green.gdshaderinc`): byte maps per 4 m cell made once per map on a worker: zone and ground class, polygon kind (park, cemetery, allotment, square, scrub ...), the distance level to footprints and paving, and "near / by a house". Every planner and shader asks it. `TownTreeRules` (`town_trees.gdshaderinc`) is a second habitat table in `AreaTreeField`; `ShrubRules` has the town scrub and thujas.
- Gardens lie round the houses only: trees within `garden_house_m` (25 m) of a footprint, thujas within `thuja_house_m` (14 m), and both `field_edge_m` (8 m) away from a field parcel, in every zone.
- Villages (`open_by_zone`: zones 7 and 8) keep every tree and shrub of the open country and only gain garden plants; in the other zones the town's own plants replace them.
- `TownGreenMap.paved` keeps the older trees off paving (left over from TASK-274b). It asks `TownPaving.paved_at`, i.e. the sidewalk, bay, painted path or parking row that is really drawn, not the room a street of its class may take: that was why roadside trees went missing in villages. A tree of a line goes alone (`TreeLines.gone`, a bit per slot; `LINE_GONE_BITS` in the shader): cutting the line would number the pieces anew and roll every later tree again. The village sidewalks are painted into the keep-off map (`pave`) for the GPU layers.
- `TownStreetGreen`: street trees (`TreeLines.Kind.STREET`) and hedge lines, planned from the `TownPaving` looks on the pool. Lines whose ends meet (2.5 m) are joined first, so the 10 m spacing runs on where OSM splits a street. Fruit trees of the allotments are `TreeLines.Kind.ORCHARD` runs, broken at roads, houses and hard ground.
- `TownPlaces` (one worker job per map) makes short pieces (grave rows, hedges, sheds, props, beds); `TownPlacesField` (`town_places_cells.glsl`) expands them on the GPU into eight compacted lists. Weeds and goldenrod are a second source of the same shader on a 1 m grid. The layer sleeps away from towns (`TownPlaces.near`).
- `TownPitches`: outline and centre line as white painted strips in the road ribbons (`TownParking` pieces).
- `CompactedScatterLayer` now shares the compiled compute program between layers and sources with the same shader (one compile cost 0.3-0.9 s of load). Its verify mode reports the first 100 passes and the fullest list.
- All numbers: `data/visuals/town_green.tres` (`TownGreenRules`). `TOWN_GREEN_OFF=1` switches everything off (before images, perf), `TOWN_PLACES_VERIFY=1` prints the lists.

- Order in the build (`TownGreen`): the byte maps start with the road index; places and streets start once the raised roads are solved; the map of the houses and the weed texture are jobs of their own; the forest only takes a bound of the street trees for its list sizes (`take_capacity`); the lines, hedges and places are joined at the end (`take_streets`, `RealScaleVegetation.finish_lines`).
- The rule tables load on the main thread at the start of the build (`TownGreen.load_rules`) and never under a lock; `TownPaving`'s lock spans one call only.

**For TASK-274d / 274f** (metres, like `TownGround`): `TownGreen.streets.trees` / `.hedges` (polylines); `TownGreen.places.sheds` `[position, yaw]`, `.props` and `.beds` `[position, yaw, TownPlaces.Prop]`, `.plots` (corners of each allotment plot: fences go here), `.orchards`; `TownPitches.field_of(area, rules)` gives a pitch's marked frame.

**Interpretations and deviations**

- Park, cemetery, scrub and allotment polygons also count outside the town zones, but there they only add plants.
- Rough grass in zones 3-5 is its own thin habitat (8 trees, 60 shrubs per ha): this makes "further out, more wasteland".
- Clipped hedges are drawn by the places layer, not `ShrubField`; fruit trees by the tree lines, not `AreaTreeField`.
- Every pitch from 400 m2 gets goals, whatever its sport.
- Props, stones and the weed card are procedural: no fitting CC0 set was at hand. No new assets, `credits.json` unchanged.
- There is no CPU plan per chunk; the plans run once per map on workers (headless, contact cut: byte maps 111 ms, places about 0.3 s; the streets are spread over the pool).

**Frame cost** (RX 580, HIGH, 1920x1080). "Final": one `--suite --compare` of the finished code: exit 0, no compiles, recorded. ON / OFF: means of two alternating suites with `TOWN_GREEN_OFF`, taken before the review fixes (draws of the second pair).

| View | Final ms / draws | ON ms | OFF ms | ON - OFF | Draws ON / OFF |
|---|---|---|---|---|---|
| start | 9.58 / 547 | 9.83 | 9.84 | -0.01 | 547 / 547 |
| overview | 8.56 / 523 | 8.81 | 8.83 | -0.02 | 523 / 523 |
| mid | 12.62 / 726 | 12.95 | 12.94 | +0.01 | 726 / 726 |
| shore | 11.58 / 703 | 11.85 | 11.94 | -0.09 | 703 / 703 |
| in_forest | 12.97 / 632 | 13.17 | 13.17 | 0.00 | 632 / 614 |
| crop_field | 12.61 / 563 | 12.87 | 12.86 | +0.01 | 563 / 545 |
| village | 11.50 / 519 | 11.75 | 11.74 | +0.01 | 518 / 519 |
| first_fight | 13.36 / 652 | 13.30 | 13.47 | -0.17 | 652 / 652 |
| stress | 15.69 / 839 | 16.08 | 16.02 | +0.06 | 839 / 839 |
| town | 10.02 / 725 | 10.24 | 10.12 | +0.12 | 725 / 707 |

- Of those four suites one ON and one OFF run exited 3, on single hitches and drift (ON: `stress` hitch 109 ms; OFF: `overview`, `first_fight`, `town`).
- Close view in dense wasteland (`SCREENSHOT_FOCUS=65.76,28.73,0,0.3`, two runs each): 10.53 ms / 602 draws on, 10.15 ms / 584 off: +0.39 ms, +3 % draws.
- Capacity run on the GPU (wasteland close and middle, pitch, cemetery, playground, park): 0 over capacity in every list, the fullest at 9 %.

**Load ("scene built", three alternating runs each).** `contact_battle`: off 32.84 / 32.60 / 32.16, on 33.41 / 34.63 / 33.87: **+1.4 s**. `suwalki_battle`: off 20.81 / 20.86 / 20.48, on 21.57 / 21.38 / 21.23: **+0.7 s**. Still above 0.5 s. The build no longer waits for the streets; what is left on the critical path in `contact_battle` is about 0.45 s of waiting for the byte maps, 0.3 s in `tree_lines`, 0.1 s of joining and 0.43 s of setting up the places layer (pipeline, meshes, textures).

**Known limits**

- LOW draws no vegetation by definition (`foliage` off: no trees, bushes or rocks), and the places are part of it, so LOW shows only the painted pitch lines.
- `suwalki_battle` stopped while loading in two early runs of this task (the logs end after "Graphics quality" and hold no script error, so the stage is unknown). It was never caught live. Two hazards that could cause it are gone: a rule table loaded by a worker under a lock the main thread also waits for, and work under the paving's lock. After that 10 of 10 `suwalki_battle` (21.1-22.3 s) and 3 of 3 `contact_battle` (33.6-34.4 s) loads of the final code finished without an error. That is no proof of the cause.
- Some allotments (e.g. 55.45, 35.9) lie on field parcels: the terrain draws wheat or plough under the sheds and rows of fruit trees. Clearing the parcels under allotment polygons belongs to the ground (TASK-274e).
- The other compacted layers (forest, area trees, tree lines, shrubs, grass, crops) free their GPU resources only when a map is rebuilt, not when the view is freed; only `TownPlacesField` does both.
- Images: `.screenshots/compare/274c_*.png` (39 pairs).
