# ADR 0047: Native (C++) navigation search

- **Status**: accepted (option chosen by the human 2026-12-23 as a trial; the trial met its target 2026-12-24)
- **Date**: 2026-12-24
- **Task**: TASK-298; follows ADR 0029 decisions 3 and 5

## Context

The continuous battle map searches a grid of 8 m cells (956 x 661 on Suwalki). In GDScript a 1250 m reachable area takes ~0.4 s and one of 4.5 km ~4-5 s, against targets of 20 ms for an area and 5 ms for a path.

## Decision

- The class `NativeNav` (GDExtension, `native/src/`) does the search of `NavGrid.reachable_area` and the smoothing of `NavGrid.find_path`. It is pure: it gets the cell costs once per grid and changes no game state, so architecture rule 1 (`src/core` is pure logic) still holds.
- **The GDScript code stays, as the reference and the fallback.** Both return identical results (order of settled cells, costs, search tree, outline, path points), compared by `tests/unit/test_nav_native.gd` on random maps, budgets and obstacles. A change to one is a change to both.
- Without the library (another platform, a missing file) `NavGrid` uses the GDScript search; Godot prints an error at startup, nothing else changes.
- godot-cpp is pinned (tag and commit in `tools/build_native.sh`) and fetched into a cache folder, not into the repository. **The built libraries are committed** (`addons/ef_native/bin`, about 3.4 MB for Linux and Windows x86_64), so nobody needs a compiler to run the game.
- C++ is for measured hot spots of pure logic only. Another native function needs a measurement and the same reference test.

## Consequences

- An area of 1250 m takes about 6 ms, a path inside a known area 0.6-2.4 ms, on Linux and Windows alike.
- A path to a goal kilometres away whose area is not known yet still costs the whole area (50-110 ms at a budget of 4.5 km). A* would be faster but break ties differently from the area's search tree, so path and area could disagree; not done.
- An engine upgrade may need a new godot-cpp tag and a rebuild. The binaries must be rebuilt and committed with every change of `native/src`; the comparison test fails only where the results differ, not on a stale but equal library.
- Float results match because both sides do the same single and double precision operations on x86_64; a build for another architecture must pass the comparison test first.

## Addition (TASK-292, 2027-01-01): rays and single paths

- Measured: with single vehicles (59 + 58 units) an AI turn took up to 5.2 s, of which the rays of moves and positions were about 3 s. `NativeSight` (`native/src/native_sight.cpp`) is a copy of `TacticalLineOfSight.blocker` and `TacticalMap.ground_m_at`; `NativeNav.search_path` is the area search ended at the goal. The slowest turn is now about 1.9 s, together with changes in GDScript.
- The same rules hold: the GDScript functions stay as reference and fallback, `tests/unit/test_sight_lines.gd` and `tests/unit/test_nav_native.gd` compare the exact numbers, a change to one is a change to both. Maps without a land-cover raster always use GDScript.
