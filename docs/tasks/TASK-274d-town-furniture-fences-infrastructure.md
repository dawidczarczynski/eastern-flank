# TASK-274d: Towns (4/4) – street furniture, urban fences and town infrastructure

- **Status**: idea
- **Layers**: tooling (importer / bake), presentation (GPU-placed furniture like ADR 0042, a few meshes), data (`.tres` rules)
- **Depends on**: TASK-274a (soft: TASK-274b, TASK-218a, TASK-273)
- **Sections**: ADR 0042 (GPU road furniture); docs/GPU_SCATTER_PATTERNS.md; ADR 0039; Implementation notes of TASK-218a
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Towns get the small things that make them recognisable – lamps, benches, bus shelters, carpet-beating frames, bin shelters – the fences towns really have, and visible infrastructure like overground heating pipes and transformer towers.

## Context

- Human, 2026-12-16 asked the agent to add characteristic town features to the list; this task holds the furniture / fence / infrastructure part.
- Road furniture by road class from rules already exists on the GPU (TASK-218a, ADR 0042) – the precedent for placement.
- TASK-198's village fences were reverted; town fences follow the zone (TASK-274a), not plots.
- Siblings: TASK-274a, TASK-274b, TASK-274c.

## Decisions so far

Agent's list of 2026-12-16, accepted as the starting point:
- Furniture: street lamps, benches, bins, bus shelters, bike racks, bollards, railings at crossings; at blocks carpet-beating frames ("trzepak") and bin shelters; recycling containers; advertising columns.
- Urban fences by zone: blocks mostly unfenced; schools / kindergartens metal panel fences; tenement yards with walls and passage gates; houses clinker-brick low wall with panels or panel fences; industry the precast concrete-panel fence.
- Infrastructure: overground district-heating pipes on supports, brick transformer towers, power poles with lines at the outskirts, heating-plant chimney.

## Open questions (for /refine-task)

1. Which items are GPU-placed along streets / in zones and which are hand-placed meshes from OSM points (`highway=street_lamp`, `amenity=bench|waste_basket`, `highway=bus_stop`, `power=pole|line|tower`)?
2. Heating pipes: OSM `man_made=pipeline` + `substance=hot_water` coverage in Suwałki, or rules?
3. Fence placement without plots: along zone / landuse borders (school grounds `amenity=school`, industrial `landuse=industrial`) – rules?
4. LOD: which items only near the camera; frame budget.
5. Any rule effect (fences as obstacles for vehicles)? GDD change needed?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

None, unless fences become obstacles.

## Out of scope

- Village plot fences (withdrawn TASK-198); building signs (TASK-273).

## Implementation notes

_Idea only._
