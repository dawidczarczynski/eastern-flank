# TASK-274b: Towns (2/4) – paving: sidewalks of several kinds, kerbs, cycle paths, parking lots, squares and pedestrian areas

- **Status**: idea
- **Layers**: tooling (importer / bake), presentation (`RoadRibbons`, `road.gdshader`, ground classes of TASK-274a), data (`data/visuals/*.tres` rules)
- **Depends on**: TASK-274a (soft: TASK-270, TASK-218a, TASK-202)
- **Sections**: ARCHITECTURE "Terrain rendering"; Implementation notes of TASK-202, TASK-218a, TASK-266
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Town streets have sidewalks with kerbs, cycle paths, parking bays and lots, and paved squares, in the surfaces real Polish / Lithuanian towns use, so built-up areas no longer look like roads through mud.

## Context

- Human, 2026-12-16: "sidewalks of different types – paving blocks, concrete slabs, asphalt. Cycle paths."
- TASK-271 (rule-based sidewalks, idea of 2026-12-15) is merged into this task (human, 2026-12-16); its decisions are kept below.
- OSM footways are class 6 (path / footway / cycleway, TASK-202) and draw as thin earth paths – half of the road geometry in the Vilnius cut (1 426 of 2 694 km). TASK-270 stops drawing footway / service ribbons in built-up areas; the rule sidewalks replace them.
- Siblings: TASK-274a (zones), TASK-274c, TASK-274d.

## Decisions so far

From TASK-271 (agent's proposal, recorded by the human 2026-12-15; /refine-task confirms the numbers):
- Sidewalks from rules, not from the OSM footway net. Classes 2–4 (primary, secondary / tertiary, residential) through built-up areas; not on rural roads, motorways / trunk or service roads.
- Width and sides by road class and settlement size: town both sides, residential ~2 m, primary ~3 m; large village one side ~1.5 m; small village none.
- Kerb ~12 cm with a concrete edge; optional green strip between carriageway and sidewalk on wide town streets.
- Drawing: extra cross-section lanes of the existing road ribbon (same mesh and material, no new draw call); the shader paints kerb and paving by the across distance. Sidewalks break at junctions; zebra crossings come from TASK-218a.

Added 2026-12-16:
- Surface kinds by zone (TASK-274a): concrete slabs 50×50 (socialist-era estates, cracked), concrete pavers grey / graphite (new), granite setts (old town, market square), asphalt (outskirts). Kerbs concrete or granite, lowered at driveways.
- Cycle paths: red asphalt or red pavers, separated from the carriageway by a green strip; OSM `cycleway` where present.
- Parking: estate lots between blocks (asphalt or grass-grid slabs, `amenity=parking`), big lots at supermarkets with markings and lamps, parking bays along streets; garage rows (`building=garages`, `landuse=garages`).
- Squares and pedestrian areas from `place=square`, `highway=pedestrian` areas, with OSM `surface` where tagged.
- ~~Baked at import (TASK-272a principle).~~ Mesh bake withdrawn 2026-12-17 (ADR 0044): semantic data from the importer, geometry built cheaply at runtime.

## Open questions (for /refine-task)

1. Built-up test and where a sidewalk starts / ends along a street entering a town (shared with TASK-270 / TASK-274a zones).
2. Exact widths per class and zone; green strip rule (from which street width, trees on it – TASK-274c?).
3. Which side for one-sided sidewalks (more buildings, settlement centre, hash).
4. Kerb as real geometry (12 cm step) or painted (normal / AO); cost against the drape.
5. Paving textures from open assets (ADR 0039): which sources, and the rule kind → zone.
6. Cycle paths: only OSM `cycleway` (and `cycleway=*` on roads) or also rule-derived along main streets?
7. Parking lots: drawn markings, parked cars as props (conflict with units?), lamps from TASK-274d.
8. Junction shape: follow the TASK-202 junction patches with a rounded corner, or stop square.
9. Bridges in towns: sidewalk on the deck?
10. OSM `sidewalk=both|left|right|no` overrides (optional; the human prefers rules).
11. Frame and load / bake budget: extra vertices per section, `suwalki_town` views.
12. Does infantry movement or cover care about sidewalks / parking? (Probably not; GDD change needed?)

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

Probably a line in "Roads and rivers": town streets have sidewalks and cycle paths.

## Out of scope

- Dropping OSM footway / service ribbons (TASK-270); ribbon build time (TASK-266).

## Implementation notes

_Idea only._
