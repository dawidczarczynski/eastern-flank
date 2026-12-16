# TASK-274c: Towns (3/4) – urban green and wasteland: lawns, estate trees, flower beds, squares, parks, playgrounds, cemeteries, allotments, overgrown outskirts

- **Status**: idea
- **Layers**: tooling (importer / bake: OSM polygons), presentation (GPU scatter for shrubs / weeds, trees via the existing tree layers, ground classes of TASK-274a), data (`.tres` rules)
- **Depends on**: TASK-274a (soft: TASK-199b, TASK-272a)
- **Sections**: ARCHITECTURE "Trees", "Terrain rendering"; docs/GPU_SCATTER_PATTERNS.md; ADR 0039
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Green space in towns looks tended and typical – lawns, big old estate trees, flower beds, parks and playgrounds – and the outskirts turn into wasteland overgrown with shrubs and single trees.

## Context

- Human, 2026-12-16: "green areas – flower beds, squares … the further toward the suburbs, the more wasteland overgrown with shrubs and single trees."
- Trees already come from OSM + rules (TASK-199b: solitary trees, tree lines, copses, orchards); repeated vegetation must be GPU-placed (CLAUDE.md performance budget, docs/GPU_SCATTER_PATTERNS.md).
- Siblings: TASK-274a (zones decide where), TASK-274b (paving), TASK-274d.

## Decisions so far

Agent's list of 2026-12-16, accepted as the starting point:
- Lawns between blocks (mown), with trodden shortcuts; big old trees on 1960s–80s estates (lime, maple, poplar, birch); street tree rows; flower beds (round, in concrete planters); clipped hedges; thujas in house gardens.
- Squares and parks with paths (`leisure=park`, `landuse=grass`); playgrounds and pitches – asphalt estate pitches, artificial-turf "Orlik" pitches (`leisure=playground|pitch`).
- Cemetery: dense gravestones under old trees, a wall (`landuse=cemetery`).
- Allotment gardens at the outskirts: small plots, sheds, wire fences, fruit trees (`landuse=allotments`).
- Wasteland: self-seeded birch, willow, poplar, black locust; goldenrod (yellow in late summer); reeds in hollows; drainage ditches; rubble heaps; trodden paths (`landuse=brownfield`, `natural=scrub`, elsewhere by zone).

## Open questions (for /refine-task)

1. Which items are meshes / props (playground equipment, gravestones, allotment sheds) vs. GPU scatter (weeds, shrubs, flowers) vs. ground texture only.
2. Season: goldenrod and flower beds by season (the game's season / time of year?).
3. Estate tree rules: density, species by era of the blocks (TASK-273 categories), clearance from buildings.
4. Open asset sources for shrubs, weeds, flowers, gravestones (ADR 0039).
5. Frame budget in a dense town; capacity of the scatter rings.
6. Does wasteland scrub give cover / block LOS like forest? (GDD change needed?)

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

Possibly a line if scrub or parks affect cover.

## Out of scope

- Field and forest vegetation outside towns; paving (TASK-274b).

## Implementation notes

_Idea only._
