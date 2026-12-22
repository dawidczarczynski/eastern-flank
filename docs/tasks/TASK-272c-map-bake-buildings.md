# TASK-272c: Map bake at import (3/3) – building masses, ground under buildings, masks and style picks baked

- **Status**: done (dropped: map bake withdrawn 2026-12-17, ADR 0044)
- **Layers**: tooling (importer bake), presentation (`src/presentation/buildings/`, loading baked meshes)
- **Depends on**: TASK-272a, TASK-272b
- **Sections**: ADR 0043; ADR from TASK-272a; Implementation notes of TASK-195a, TASK-196a, TASK-196b
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

Buildings, the ground they sit on and their style come out of the import, so the chunk prebuild no longer plans building meshes.

## Context

- Today `BuildingMeshes` plans LOD0 / LOD1 on workers per chunk (LOD1 ~0.6 ms a building, ground fit; chunk prebuild 9.2 s on the town cut), `BuildingStyle.pick` hashes the OSM id into era / wall / roof / colours, `BuildingFacadeLayout` puts facade roles into CUSTOM1, `BuildingSet.make` indexes streets (~0.3 s).
- Style picks are deterministic (hash of the OSM id), so they can be baked into vertex data; a `.tres` tweak then means a rebake (TASK-272a covers incremental rebake and the dev preview).
- Siblings: TASK-272a, TASK-272b. TASK-273 adds new categories and features on this path.

## Decisions so far

- 2026-12-16, human: bake everything possible, style picks included (not left to runtime hashing).

## Open questions (for /refine-task)

1. Which LODs are baked (LOD0 near-only detail may be too big for the whole area?), far silhouettes, far-shadow roof image.
2. Building masks for vegetation / scatter and the flattened ground: baked textures or meshes per chunk.
3. What the facade shader still computes from baked attributes (window grammar stays in the shader?) vs. what goes into vertex data.
4. Size of the baked building data for the whole campaign area.

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

None.

## Out of scope

- New building categories and features (TASK-273); landmark templates (TASK-197).

## Implementation notes

**Withdrawn 2026-12-17 (human):** the map bake is not done – TASK-272a / ADR 0044 measured ~14.3 GB for the campaign area (paid Git LFS, ~2 h full rebake) for only −5 s on the Suwałki battle and −21 s on the town cut. Load-time savings come from the runtime build instead (TASK-275a). Kept as `idea` only as history; do not implement this spec.

_Idea only._

### Closed 2026-12-22 (human): dropped

The map bake was withdrawn on 2026-12-17 (ADR 0044: not worth it). The runtime load was cut instead in the TASK-275 series (275a–275q, 275f) and TASK-278. Nothing implemented.
