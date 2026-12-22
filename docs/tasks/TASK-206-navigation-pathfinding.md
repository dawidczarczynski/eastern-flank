# TASK-206: Continuous tactical space (2/9): navigation grid, pathfinding, reachable area

- **Status**: done
- **Layers**: core
- **Depends on**: TASK-205
- **Sections**: ADR 0029 (decisions 3, 5)
- **Model**: opus
- **Topic**: Continuous tactical space
- **Tags**: continuous-space

## Goal

Smooth movement tracks and the area a unit can reach, without hexes.

## Acceptance criteria (testable)

- [ ] `NavGrid` (pure): hidden fine grid (cell size from a data resource, default 8 m) derived from `TacticalMap`; step cost from terrain, road (cheaper along it) and river (extra cost, bridge = road); impassable terrain closed.
- [ ] `find_path(from, to, budget, obstacles) -> {path, cost}`: A*, then smoothed (string pulling, never through impassable cells); deterministic (ties broken by a fixed order); the same inputs give the same path in two runs (test).
- [ ] `reachable_area(from, budget, obstacles) -> {cells, boundary polygon}`: the isochrone the view draws; a point is reachable exactly when `find_path` to it fits the budget (test).
- [ ] Obstacles are circles (other units, footprint radius from `UnitDefinition`, TASK-208 sets the data): a path never passes through one; a destination inside one is rejected.
- [ ] Cost is integer (fixed-point per metre); budget = metres of path times terrain cost.
- [ ] Performance: a path across a 4 km map < 5 ms, a reachable area < 20 ms on the CI machine (a test with a loose bound); results cached per (map version, unit state) where the AI repeats queries.

## Playtest (for the human)

None (core only).

## Player manual

none

## Out of scope

- Commands, the view, stepped execution (TASK-208).

## Implementation notes

- New pure core types (nothing in the battle uses them yet, ADR 0029 decision 7):
  - `src/core/nav_grid.gd` `NavGrid`: `build(map: TacticalMap, settings = null)`, `cost_of(metres, terrain_cost)`, `COST_PER_M` (= 100 cost units per metre of cost-1 ground), `cell_size_m`, `origin_m`, `width`, `height`, `cell_count()`, `cell_of(p)` (-1 outside), `cell_centre(i)`, `is_open(i)`, `cell_cost(i)`, `is_road(i)`, `is_river(i)`, `find_path(from, to, budget, obstacles := PackedVector3Array()) -> {"path": PackedVector2Array, "cost": int}` (empty path / -1 when unreachable), `reachable_area(from, budget, obstacles) -> NavArea`.
  - `src/core/nav_area.gd` `NavArea`: `cells` (settled order, cheapest first), `costs`, `boundary: Array[PackedVector2Array]` (closed loops of cell corners in metres, clockwise on the map with y south, collinear points removed, corner-touching regions in separate loops; even-odd over all loops = the area), `contains(p)`, `cost_at(p)`, `cost_of_cell(i)`, `chain_to(i)`; arrays cropped to the block of cells the budget can reach.
  - `src/core/data/navigation_settings.gd` `NavigationSettings` + `data/terrain/navigation.tres`: `cell_size_m` = 8, `river_crossing_m` = 250.
  - `TacticalMap.link_strips(road)`: the road / river link strips TacticalMap.road_at / river_at use, so the grid rasterises exactly the same strips.
- Cells: 8-connected, no corner cutting past a closed cell; a cell takes the cost of the hex containing its centre (per-row hexagon scanline, `hex_at` only within 1 cm of an edge, so it agrees with `move_cost_at` everywhere); outer ring and off-map cells closed. Road cell (centre within the road strip) = `road_move_cost`. River cell = centre within the river strip, plus every cell the link's centre line passes through (a 4-connected barrier even when the river is narrower than a cell); a road cell over a river is a bridge (no river flag). Step cost = round(8 m x 100) = 800 (straight) or ceil(8 m x sqrt 2 x 100) = 1132 (diagonal; see Review fixes) times the entered cell's cost, plus `river_crossing_m` x 100 when stepping from a non-river into a river cell (one crossing; the per-metre rule would make an 8 m river cost almost nothing, the default matches the hex rule river_extra_cost = 1 movement point = one 250 m hex of plains).
- Search: one Dijkstra bounded by the budget (binary heap, fixed neighbour order E, W, S, N, SE, SW, NE, NW, strictly-lower relaxation so the first discovery wins). `reachable_area` runs it and keeps the search tree; `find_path` always walks the tree of the (cached) area of the same (from, budget, obstacles), so "reachable exactly when find_path fits the budget" holds by construction, and the result never depends on what was cached before (a cache miss recomputes the same tree). Paths are then smoothed by string pulling (gallop + bisect per anchor; a shortcut is taken only if every cell it touches is open – exact Amanatides-Woo walk, both side cells at an exact corner – it keeps clear of every circle, and its own cost, metres per cell times cost plus crossings, is not above the grid cost it replaces plus one unit per step for the diagonal rounding). `cost` is the grid cost (what the budget pays); walking the smoothed path never costs more.
- Obstacles: `PackedVector3Array` of (x, y, radius) metres; every cell overlapping a circle is closed for the query (the start cell excepted), a destination inside a circle is rejected (`NavArea.contains` checks the circles too). Consequence: clearance is up to one cell (8 m) more than the radius; TASK-208 should pass radii already grown by the mover's own footprint (Minkowski sum) and the minimum spacing.
- Cache per grid (one grid = one map version): 8 areas and 64 paths, oldest dropped first, keyed by (from, [to,] budget, obstacles). Areas are shared objects (read-only); paths are returned as copies.
- Measured on the Suwalki battle map (7.6 x 5.3 km, 956 x 661 = 632k cells; load average ~2–6 from other sessions on the 4-core machine):
  - build: 310–560 ms (once per map).
  - reachable area of a 1250 m budget (5 MP unit on cost-1 ground): ~410–500 ms search for 42k cells (~10 us per settled cell) + 15–50 ms outline.
  - path inside a cached area: 2.3 km 6–8 ms, 4.5 km ~15–24 ms (smoothing dominates); a cold 4.5 km path (budget 7 km, floods most of the map) 5.4–9.8 s.
  - **Not met: the 5 ms path / 20 ms area targets.** GDScript costs ~10 us per settled cell; an exact 8 m isochrone of a 1250 m move is ~42k cells. A first GDScript A* (octile heuristic) was no better for long paths: the heuristic is weak where forest / hills (cost 2) lie on the line, so a 4.5 km path settled most of the map (4.9–7 s). Godot's AStarGrid2D (C++) found such paths in ~3 ms in a bench, but its float32 costs (1 / sqrt 2 times the weight) cannot match an integer metric exactly and it has no per-step river cost and no budget-bounded flood, so the area and the path would disagree near the edge. Options for the human / TASK-208–209: (a) a native (GDExtension) search, (b) AStarGrid2D for paths and accept a small mismatch at the isochrone edge, (c) 16 m cells (about 4x fewer cells, ~100 ms areas), (d) keep this and rely on the cache (one area per unit state; paths inside it are cheap). The AI (TASK-209) should query areas once per unit and pick destinations from them.
- Tests: `tests/unit/test_nav_grid.gd` (14: cell size from data; cells agree with `move_cost_at` / `passable_at`; off-map closed; road / river cells follow the strips; a road through forest is cheaper; one river crossing costs exactly `river_crossing_m`, a bridge nothing; straight / diagonal paths are two points and cost cells x 800 / 1131 x terrain; paths go around impassable ground; same inputs, same path from two separately built grids; the budget is exact; paths keep clear of circles and a destination inside one is rejected; area membership and cost agree with `find_path` on points on both sides of the boundary; the boundary encloses exactly the reached cells; caching), `tests/unit/test_nav_grid_timing.gd` (2, in `tests/timing_tests.txt`: Suwalki build < 2 s, 1250 m area < 2 s and a path in it < 50 ms – loose bounds), one `link_strips` check in `tests/unit/test_tactical_map.gd`.

[NIGHT DECISION] 2026-12-22: the speed criterion (path < 5 ms, area < 20 ms) is not met (numbers above). Everything else is done and tested, so the task is closed and the speed work is split into TASK-298 (status idea: the human picks native search, `AStarGrid2D`, 16 m cells or cache-only). TASK-208 can build on the current API, which stays the same under any of those options. tools/check.sh: 4265 tests; the only failures were 13 wall-clock budget tests in unrelated code (building_*, water_*, operational_*, road_ribbons, unit_model_contract, staff_map_journal_window) under load 8 from parallel sessions. The same set failed on the unrelated task-280b branch.

Review fixes (2026-12-22): (1) `NavArea` no longer holds the grid: it stores `grid_width`, `grid_height`, `cell_size_m` and `origin_m`, so a grid that caches areas is freed (a weakref test). (2) A destination in the start cell is reached only by the straight segment from `from`. If that segment crosses a circle, there is no path (test). The area is shared by every point of the cell, so `NavArea.contains` cannot tell; this narrow exception (within one 8 m cell) is documented on `NavArea`. (3) The `+(j - i)` shortcut slack is dropped. Instead the diagonal step is rounded up (ceil: 1132 instead of 1131 units for 8 m cells), so straight diagonals still smooth to two points. A test checks that walking a smoothed path between grid points never costs more than `cost`, apart from rounding each segment to whole units. The legs from an off-centre `from` / to an off-centre `to` are not compared and can add up to about one cell; this is documented on `NavGrid`. (4) The unused `_inside_any` is removed (`_clear_of` is the shared segment-vs-circles test). (5) The area cache is keyed by `cell_of(from)`, with a test. `find_path`'s cache keeps the exact points. (6) `_segment_cost` skips a cell the segment only touches when it starts exactly on that cell's edge and leaves it. Before, such a start was rejected when the touched cell was closed (test). `test_nav_grid` now has 21 tests.
