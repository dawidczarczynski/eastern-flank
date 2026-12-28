# TASK-270: Town road cuts – no ribbons for service roads in built-up areas, bridges only from data

- **Status**: idea
- **Layers**: presentation (`RoadRibbons`, `RoadJunctions`, `WaterBridges`, `FeatureRibbonPlanner`), maybe the importer
- **Depends on**: – (soft: TASK-274a for the built-up area)
- **Sections**: ARCHITECTURE "Terrain rendering", "Chunked world"; Implementation notes of TASK-202, TASK-223e, TASK-266
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

A battle or terrain view over a town or city loads in reasonable time: the road ribbons build only the roads that read as roads, and bridges come from the map data instead of being guessed at every load.

## Context

On 2026-12-15 the human clicked Vilnius in the terrain viewer (theatre hex 64:17) and the load never finished (> 50 min). The measurement is in the Implementation notes of TASK-266. Two quadratic hot spots are already fixed (commit 9dff13a: `RoadGeometry.run_polyline`, `WaterBridges._road_sites` via `WaterNetwork.segments_in`). The ribbon mesh of the cut still has 12.1 M points (`RoadRibbons.mesh` 72–86 s) and the drape did not finish in 8 min.

Road classes in the Vilnius cut (Suwalki battle 47:45 in brackets):

| Class | Runs | km |
|---|---|---|
| 1–3 trunk / primary / secondary | 2 037 | 223 (144) |
| 4 residential | 1 897 | 317 (139) |
| 5 service / track | 11 791 | 728 (594) |
| 6 path / footway / cycleway | 19 915 | 1 426 (562) |

The human (2026-12-15): many problems come from following OSM too strictly, e.g. roads; "we can make many compromises, we don't need metre accuracy". Footways should be drawn, but not from the OSM net: rule-based sidewalks are part of TASK-274b (TASK-271 merged into it, 2026-12-16).

Bridges today: the OSM `bridge=*` crossings come from the import (TASK-223b, `WaterNetwork.crossings`). `WaterBridges._road_sites` also adds a bridge at every drawn road centre line crossing a reach at load time (TASK-223e). It reads the lines from `FeatureRibbonPlanner.clearance_index`, possibly the old hex ribbon lines rather than the real roads (not verified). Where OSM has no bridge, the real thing is usually a culvert.

TASK-266 keeps the structural work: per-chunk ribbons, coarser steps far away, drape in the vertex shader, baking at import.

## Decisions so far

- 2026-12-15: separate task from TASK-266, placed before it.
- 2026-12-15: the road data stays in the map. Only drawing changes, so movement along roads (TASK-133) is unaffected.
- 2026-12-15: accuracy may be traded for load time (memory: OSM fidelity compromises).
- 2026-12-24 (human): dropping the footway ribbons (class 6) in towns moved to TASK-274b. This task keeps service roads (class 5) and bridges; "built-up" can use the zones of TASK-274a.

## Open questions (for /refine-task)

1. What counts as "built-up" for the cut: the town zones of TASK-274a (TASK-198 is withdrawn), building density per chunk, the land-cover urban class, or the operational hex type?
2. Class 5 in towns: drop all service / track ribbons, or keep `service` roads above some length or that connect to a class 1–4 road?
3. Class 5 and 6 outside built-up areas: unchanged, or also thinned (field tracks are visible on fields; forest paths less so)?
4. Footways and paths in parks and forests outside built-up areas: cheap ground-texture path, a thin ribbon as today, or dropped?
5. Bridges: drop `_road_sites` entirely (only OSM bridges), or move it to the importer? What happens to a drawn road crossing a reach with no OSM bridge: import OSM culverts (`tunnel=culvert`) and keep the ground dry under the road?
6. Does `_road_sites` read the hex ribbon lines or the real roads? If the hex lines, it is a bug either way.
7. Load budget for the Vilnius cut and the Suwalki battle after this task (before: Vilnius did not finish; Suwalki ~70 s in the screenshot tool, see TASK-266).
8. Do the plant keep-off masks (`FeatureRibbonPlanner`) still clear dropped footways, so that grass and trees do not grow along them?
9. Road furniture (TASK-218a) and avenue trees placed along dropped classes: drop them too?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

Probably a line in "Roads and rivers": in towns, service roads are no longer drawn as separate roads.

## Out of scope

- Rule-based sidewalks and the footway ribbons in towns (TASK-274b).
- Per-chunk ribbons, shader drape, baking at import (TASK-266).
- Movement rules on roads (TASK-133).

## Implementation notes

_Idea only._
