# TASK-319: Far facades: cost at `town` within 0.3 ms

- **Status**: merged – withdrawn 2026-12-28: about the facades of the old HIGH, which go with TASK-344 (ADR 0056); its lead moved to TASK-343
- **Layers**: presentation (`building_body.gdshaderinc`, `BuildingMeshes`)
- **Depends on**: – (soft: TASK-316, TASK-317b)
- **Sections**: Implementation notes of TASK-316 ("Frame suite")
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Windows and doors seen from afar cost at most 0.3 ms a frame in a town, which leaves room for the graphics work of TASK-317.

## Context

- Human, 2026-12-24: going over a budget does not stop the series; the optimisation becomes its own task.
- Measured in TASK-316 on the RX 580: +0.5 ms avg at `town` (parent commit 10.61, with the task 11.12; recorded run 10.88). `village` about +0.2. The frame suite gate itself passes.
- Without any facade shading `town` still takes 11.03 ms, so most of the cost is not the window shading. Best lead: the extra vertex attribute (CUSTOM1) at LOD1, 10.79 ms when the vertex shader does not read it. Single runs differ by about 0.1 ms.
- Tried without gain: reading CUSTOM1 only for drawn buildings outside the shadow passes; half floats.

## Open questions (for /refine-task)

1. Can the facade data be packed into attributes LOD1 already has?
2. Is it worth doing before TASK-317, which may change the building materials anyway?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

None.

## Out of scope

- The look and the distances of windows and doors.

## Implementation notes

Withdrawn 2026-12-28 before any work, see ADR 0056.
