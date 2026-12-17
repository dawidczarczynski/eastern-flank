# TASK-274a: Towns (1/4) – town zones and ground classes: every metre between buildings is paved or green, never mud

- **Status**: idea
- **Layers**: tooling (importer: OSM area polygons, zone bake), core data (zone / ground class rules in `.tres`), presentation (ground drawing)
- **Depends on**: – (soft: TASK-273, TASK-215b)
- **Sections**: ARCHITECTURE "Terrain rendering", "Chunked world"; ADR 0043; ADR from TASK-272a; `tools/import_map.py` land-cover table
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

A town reads as a town: the ground around buildings is laid out (paving, lawns, parking, squares), and the look changes from the centre outwards – old town, inner city, block estates, houses, outskirts, wasteland.

## Context

- Human, 2026-12-16: "towns must be done differently. A town should have its own features – sidewalks, parking lots, green areas – flower beds, squares … Around buildings in a town the ground is strictly laid out; now it looks as if the town was built in mud. The further toward the suburbs, the more wasteland overgrown with shrubs and single trees."
- TASK-198 (village-style plots, fences, yards) was implemented, reverted ("looks simply bad") and is withdrawn; this task series replaces it.
- Today the importer reads `landuse` / `natural` only into coarse land-cover classes (`tools/import_map.py`: grass, brownfield, scrub, cemetery …); no parking, park, playground, pitch, allotment or square polygons reach the battle visuals; road `surface` is read (`import_map_roads.py`).
- Principle (2026-12-16): bake everything possible at import (TASK-272a) – zones and ground classes are baked data, not runtime planning. **Revised 2026-12-17:** the mesh bake is withdrawn (ADR 0044: ~14 GB for −5 / −21 s); semantic data from the importer stays, geometry is built at runtime and must stay cheap (TASK-275a).
- Siblings: TASK-274b (paving), TASK-274c (green and wasteland), TASK-274d (furniture, fences, infrastructure) all draw on the zones of this task.

## Decisions so far

- 2026-12-16, human: TASK-198 is replaced by new tasks; split into zones (this task) + paving + green / wasteland + furniture / fences / infrastructure.
- 2026-12-16: where OSM has a polygon (parking, park, playground, pitch, cemetery, allotments, garages, square, pedestrian area, scrub, brownfield, grass) it is used; everywhere else a zone derived from building density and distance to the centre fills the ground.
- 2026-12-16: zone gradient (agent's list, accepted as the starting point): old town / market square → inner city with tenements → block estates → detached houses → outskirts (industry, garages, allotments) → wasteland. Outwards: less hard surface, mown grass → unmown → scrub, more fences.
- 2026-12-16: no ground between town buildings stays bare earth – it always gets a paving or green class.

## Open questions (for /refine-task)

1. Zone inputs: building density, building categories (TASK-273), `place=*` centre point, OSM `landuse=residential|retail|commercial|industrial`; how are zones computed and stored (raster per chunk vs polygons)?
2. Ground classes list and their textures (ADR 0039 open assets): concrete slabs, pavers, granite setts, asphalt, mown lawn, rough grass, gravel, bare trodden path, scrub ground.
3. How the ground is drawn: terrain material layer from a baked class map (resolution?) vs. ground meshes; blending with the terrain macro texture (TASK-235).
4. Villages: do they get a lighter version of the same model (yards, gardens) or nothing for now?
5. Desire paths (trodden shortcuts across lawns) – rule or skip?
6. Perf: frame budget at `suwalki_town` views; bake size per chunk.
7. Does any zone matter to game rules (cover, movement, LOS)? Probably not – GDD change needed?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

Probably none (look only).

## Out of scope

- Village plots with fences (withdrawn TASK-198); building facades (TASK-273).

## Implementation notes

_Idea only._
