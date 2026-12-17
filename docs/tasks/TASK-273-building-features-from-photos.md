# TASK-273: Building features from reference photos – categories, shops and commercial ground floors

- **Status**: idea
- **Layers**: tooling (importer, photo catalogue, feature extraction), core data (`.tres` distributions), presentation (facade grammar)
- **Depends on**: – (soft: TASK-197, TASK-196b)
- **Sections**: ADR 0043; ADR 0039 (open licence assets); Implementation notes of TASK-196a, TASK-196b
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Towns read as real Polish / Lithuanian towns, not as rows of identical Soviet blocks: shops, signs, shop windows and distinct building kinds, with features derived from real photos of each category.

## Context

- Human, 2026-12-16: "cities look like Soviet behemoths, nothing stands out, there are no shops". Idea: collect a few dozen photos per building category and extract a feature list applied to buildings of that category.
- Today: only 7 style types (`data/buildings/building_styles.tres`: house, farm, barn, apartments, industrial, silo, shed); `commercial` / `retail` / `supermarket` fall into `industrial`, `hotel` / `dormitory` into `apartments`. The importer (`tools/import_map_buildings.py`) reads `building=*` and `man_made` only – `shop=*` / `amenity=*` (often a node inside the building) are lost. No commercial ground floor in `BuildingFacadeLayout`.
- Variation is deterministic from the OSM id hash (`BuildingStyle.pick`) (TASK-272c bake withdrawn 2026-12-17: picks stay runtime).
- Overlap: TASK-197 (landmark templates: church, silo, station, kiosk, petrol station) – this task is about ordinary buildings of each category.

## Decisions so far

- 2026-12-16, human: in scope – (1) new categories + import of `shop` / `amenity`, (2) photo catalogue + feature extraction into distributions, (3) commercial ground floor in the facade grammar (shop windows, sign band, awnings), (4) signs with names / logos.
- 2026-12-16: a fixed feature schema comes before collecting photos; features must be ones the generator can draw.
- 2026-12-16: photos are reference material (Mapillary / Wikimedia Commons, CC-BY / CC-BY-SA, ideally the Suwałki region), kept with links and licences in `docs/design/buildings/<category>/`, not game assets.
- 2026-12-16: an OSM tag (e.g. `shop=bakery`) wins over the hashed pick; picks are deterministic (baking withdrawn 2026-12-17, ADR 0044).
- Placed next to TASK-197 (originally after the TASK-272 bake, withdrawn 2026-12-17).

## Open questions (for /refine-task)

1. Split: suggested 273a categories + `shop` / `amenity` import, 273b photo catalogue + extraction + distributions, 273c commercial ground floor + signs – or another order?
2. Category list (~12–15): tenement in the centre, large-panel block, block with shops on the ground floor, retail pavilion, supermarket, detached house, school, office / town hall, petrol station, garages, …; which rules (tags + context: town centre, main street) assign them.
3. Feature schema: which fields (ground floor shopfront share, sign band, awning, sign colours, balconies / loggias type and rhythm, insulation colour bands, cornices, facade palette, roof shape / material) and their value ranges.
4. Photos per category (a few dozen?), sources and licence checks; how a photo's location / category is verified.
5. Extraction: vision agent per photo into JSON, how aggregation into `.tres` distributions works, how a human reviews it.
6. Signs: generic texts / pictograms only (no real brands – no imitation of real organisations); text from the OSM `name` of a shop allowed? Language per country (PL / LT).
7. Close-up vs far: which features are LOD0-only (signs, awnings) and the frame budget in a dense town.
8. Mapping `shop` nodes to their building (node inside the footprint; several shops in one building → ground floor units).

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

None.

## Out of scope

- Landmark templates (TASK-197); interiors; real brand logos.

## Implementation notes

_Idea only._
