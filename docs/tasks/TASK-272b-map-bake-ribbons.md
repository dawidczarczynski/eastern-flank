# TASK-272b: Map bake at import (2/3) – road, river and rail ribbons, water surfaces, bridges and terrain drape baked

- **Status**: done (dropped: map bake withdrawn 2026-12-17, ADR 0044)
- **Layers**: tooling (importer bake), presentation (loading baked meshes)
- **Depends on**: TASK-272a (soft: TASK-266, TASK-270)
- **Sections**: ARCHITECTURE "Terrain rendering", "Chunked world"; ADR from TASK-272a; Implementation notes of TASK-266
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The ribbons – the largest load cost today (148 s on the Suwałki town cut) – are read from baked data, so a town battle loads in seconds.

## Context

- `FeatureRibbons.add_to` builds road / river / rail ribbons, water surfaces and bridges at every battle load; TASK-266 cut part of the cost, TASK-270 removes footway / service ribbons in towns. Both stay: they also speed up the bake.
- Format, versioning and rebake rules come from TASK-272a's ADR. Sibling: TASK-272c (buildings).

## Decisions so far

- 2026-12-16, human: ribbons first – the biggest gain.

## Open questions (for /refine-task)

1. Which pieces are baked: ribbons, junctions, bridges, water surfaces, the drape onto the visual terrain, the near-terrain flattening under roads.
2. Load target in seconds for the Suwałki battle and the town cut.
3. What stays runtime in the ribbon path (road furniture is GPU-placed, ADR 0042 – stays).
4. How chunk borders are handled (ribbons crossing chunks).

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

None.

## Out of scope

- Buildings (TASK-272c).

## Implementation notes

**Withdrawn 2026-12-17 (human):** the map bake is not done – TASK-272a / ADR 0044 measured ~14.3 GB for the campaign area (paid Git LFS, ~2 h full rebake) for only −5 s on the Suwałki battle and −21 s on the town cut. Load-time savings come from the runtime build instead (TASK-275a). Kept as `idea` only as history; do not implement this spec.

_Idea only._

### Closed 2026-12-22 (human): dropped

The map bake was withdrawn on 2026-12-17 (ADR 0044: not worth it). The runtime load was cut instead in the TASK-275 series (275a–275q, 275f) and TASK-278. Nothing implemented.
