# TASK-274c: Real-scale look: Towns (4/6): urban green, parks, cemeteries, allotments and overgrown wasteland

- **Status**: blocked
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
- [ ] On a fixture per zone the tree count per hectare is within ±20 % of the table; zones 1 and 2 get trees only in parks and squares.
- [ ] No tree within the listed clearance of a footprint, sidewalk, carriageway or junction, or on classes 1–4.
- [ ] Street trees stand only on a green strip, 10 m ± 0.5 m apart.

Step 2, small plants:
- [ ] Mown lawn (class 5) carries no scrub or weeds; goldenrod stands only on classes 6–7.
- [ ] Density and range of weeds and flowers are two numbers in the `.tres`; at 0 the layer draws nothing and the rest is unchanged.
- [ ] No list goes over capacity in the densest wasteland of the Suwałki cut (verify run on the GPU, recorded).

Step 3, places:
- [ ] A 100 × 60 m cemetery fixture gives parallel rows with all stones inside the polygon; a playground gives one group, one under 100 m² none.
- [ ] Allotment plots do not overlap, and each has at most one shed.
- [ ] Pitch lines and goals lie inside the polygon; a pitch under 400 m² has none.

All steps:
- [ ] Every GPU rule has a GDScript reference with the same constants (shared-text or fixed-value test) and gives the same items for any chunk order; no `GameState.rng`.
- [ ] Outside the town zones and on maps without town data every plant is where it was before.
- [ ] CPU plans ≤ 20 ms per chunk on a worker; headless runs without a GPU draw nothing and raise no error.
- [ ] LOW: trees and places as on HIGH, no weeds or flowers.
- [ ] New assets are CC0 or CC-BY and credited in `credits.json`.
- [ ] Load: "scene built" grows by ≤ 0.5 s for `contact_battle` and `suwalki_battle` on the target GPU.
- [ ] Layer budget: ≤ 0.5 ms avg and ≤ 10 % draws at `town` and `village`, ≤ 0.2 ms at `stress` (series table in TASK-274b); all views hold 60 FPS; a close view inside dense wasteland is measured too.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [ ] Before / after images (`tools/side_by_side.sh`) after each step: an estate, a park, a cemetery, wasteland, a village; `tools/readme_screenshot.sh` re-run and checked.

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

_Filled in by the agent when done._
