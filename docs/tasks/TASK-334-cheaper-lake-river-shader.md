# TASK-334: Cheaper lakes: reeds and water shader

- **Status**: done
- **Layers**: presentation
- **Depends on**: – (soft: TASK-317g)
- **Sections**: ARCHITECTURE "Graphics quality", "Terrain rendering"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The ULTRA water of lakes and rivers looks the same and costs less at the lake views.

## Context

TASK-317g: water and reeds cost 0.6 ms in `scene_lake_200` on ULTRA; on HIGH they would cost 0.5 ms at `scene_lake_main` and `_200` and 0.2 ms at `_700`, too much together with mood and ground. The cost to cut is in the mirror and shore lookups. Since ADR 0056 ULTRA's look becomes HIGH; the lake views stand at 19 to 20.5 ms (target 16.6, minimum 22.2).

## Decisions so far

- Target: -0.4 ms at the lake views (target, not measured).

## Decisions (2027-01-01, made in the autonomous run)

1. Measured at `scene_lake_200` (20.9 ms): the water surface and its mirror cost 0.2 ms at most, the reeds 2.7 ms (near band 1.9, far band 0.7). The work goes to the reeds.
2. The reeds stand where they stood. Only the ripples, which move with time, may differ between two pictures.

## Acceptance criteria (testable)

1. `scene_lake_main`, `_200` and `_700` are at least 0.4 ms faster on ULTRA.
2. No view gets more than 10 % more draws.
3. Every reed keeps its place, size and colour.

## Player manual

none

## Out of scope

- Mirroring houses, bridges or jetties.

## Implementation notes

**Done 2027-01-01.**

- The reeds' cost is vertex work: every vertex of every grid cell works out whether its cell holds a reed, and most cells of a chunk lie away from the narrow belt. `GpuGrassField.LAKE_REED_CHUNK` went from 36 to 18 m and `REED_CHUNK` from 144 to 72 m, so chunks without reed water leave out most of them. Cells are numbered over the whole map, so no reed moves.
- A quarter of the old size saves 2.0 ms instead of 1.35 at `scene_lake_200`, but with 21 % more draws: over the limit.
- `scene_water.gdshaderinc`: the mirrored tree line reads the shore fields only where a tree stands, and stops when nothing farther can change it. Same result, no gain measured in the suite's views.
- `tools/perf_profile.gd`: cases "near reeds", "far reeds" and "water mirror".

ULTRA suite, average ms against TASK-342, draws up by 6 % at most:

| View | Before | After |
|---|---|---|
| scene_lake_200 | 21.07 | 19.61 |
| scene_lake_main | 20.78 | 19.92 |
| scene_lake_700 | 19.75 | 19.33 |
| shore | 15.83 | 14.49 |
| mid | 18.52 | 17.22 |
| start | 14.84 | 13.71 |

- The compare run flagged one frame at `rural_1500` (18.2 ms, before 14.8; the average fell by 0.34). Repeated in turns: the commit before this task has it too (15.0 and 18.7 ms in two runs), so it is scatter.
