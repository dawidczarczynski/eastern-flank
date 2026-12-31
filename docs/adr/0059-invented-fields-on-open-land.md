# ADR 0059: Fields and the green between them are generated where the map has none

- **Status**: accepted (2026-12-31, look accepted stage by stage by the human)
- **Date**: 2026-12-31
- **Task**: TASK-350. Adds to ADR 0032 (real field borders) and ADR 0041 (GPU tree lines).

## Context

A battle cut from the operational map has no mapped field borders. Its open land was one even, bland surface, worst from 700 m to 3.5 km up, where most of a battle is watched. Real farmland there is a patchwork of narrow strips with uneven green between them.

## Decision

1. **Open land without mapped borders is filled with generated fields**: narrow strips as around Suwalki, and some big blocks. The same map always gives the same fields. They are look only; no game rule reads them.
2. **Mapped borders win.** Maps with OSM parcels keep them and their look data (`real_parcels.tres`); the generated land has its own (`open_land_parcels.tres`).
3. **The green along a border changes every 45 to 170 m**: old trees, a mixed belt, a thicket, bushes or bare grass, by shares in the look data. One even row of trees per border read as poplar avenues.
4. **Farmhouses get an orchard and a wind break** by rule, outside towns and clear of every building.
5. **The structure inside a field belongs to the full look only** (ULTRA, ADR 0056); it is not carried to the old HIGH.

## Rejected

- **Machine tracks as the main detail**: not visible from the height the land is judged at.
- **Planning trees one by one on the CPU**: the lines are cut on the workers and planted on the GPU as before (ADR 0041).

## Consequences

- Field shapes on operational hexes are plausible, not true to the place.
- Loading does more work on the CPU; TASK-350 records the times.
