# TASK-298: Continuous tactical space: navigation search speed (path < 5 ms, reachable area < 20 ms)

- **Status**: idea
- **Layers**: core
- **Depends on**: TASK-206
- **Sections**: ADR 0029 (decisions 3, 5); TASK-206 Implementation notes (measurements)
- **Model**: opus
- **Topic**: Continuous tactical space
- **Tags**: continuous-space, performance

## Goal

Split from TASK-206 ([NIGHT DECISION] 2026-12-22): `NavGrid` works and is tested, but the GDScript Dijkstra
over 8 m cells takes ~10 µs per settled cell. On Suwałki (956 × 661 cells) a 1250 m reachable area takes
~0.4–0.5 s and a cold 4.5 km path takes 5–10 s, against the TASK-206 targets of 20 ms and 5 ms. This task
reaches the targets, or the human lowers them.

## Options (human picks before refinement)

- (a) A native GDExtension search (C++) with the same integer metric, river rule and budget bound. This brings a build toolchain into the project.
- (b) Godot's `AStarGrid2D` for paths (about 3 ms per path), accepting a small mismatch with the GDScript area at its edge.
- (c) 16 m cells: about 4× fewer cells, areas around 100 ms; narrow rivers still need the centre-line rule.
- (d) Keep the current search and rely on the cache: one area per unit state, with cheap paths inside it (6–24 ms). The AI picks destinations from the area.

## Acceptance criteria (testable)

- [ ] The chosen option meets the agreed targets on the Suwałki map, checked by `tests/unit/test_nav_grid_timing.gd` with its bounds tightened.
- [ ] "Reachable exactly when `find_path` fits the budget" still holds (the TASK-206 test is unchanged).
- [ ] Results stay deterministic and integer-cost.

## Playtest (for the human)

None (core only).

## Player manual

none

## Out of scope

- Commands and the view (TASK-208, TASK-210, TASK-211).

## Implementation notes

