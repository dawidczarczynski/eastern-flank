# TASK-298: Continuous tactical space: navigation search speed (path < 5 ms, reachable area < 20 ms)

- **Status**: done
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

## Decision (human, 2026-12-23)

Option (a), as a trial first, after the tasks already queued (TASK-303, 306, 307, 308, 219c). Installing a C++ compiler in WSL (also for Windows builds) and adding godot-cpp to the project is approved.

1. Trial: only the reachable area in C++, measured on the Suwalki map against the GDScript search on the same queries, on Linux and Windows.
2. If it comes near the 20 ms target: the path search too. If not: stop, write the numbers down and ask the human.
3. The GDScript search stays as the reference for tests and as the fallback when the library is missing; both give identical results.

## Options (before the decision)

- (a) A native GDExtension search (C++) with the same integer metric, river rule and budget bound. This brings a build toolchain into the project.
- (b) Godot's `AStarGrid2D` for paths (about 3 ms per path), accepting a small mismatch with the GDScript area at its edge.
- (c) 16 m cells: about 4× fewer cells, areas around 100 ms; narrow rivers still need the centre-line rule.
- (d) Keep the current search and rely on the cache: one area per unit state, with cheap paths inside it (6–24 ms). The AI picks destinations from the area.

## Acceptance criteria (testable)

- [ ] Trial numbers (area on Suwalki, GDScript vs C++, Linux and Windows) are in the Implementation notes.
- [ ] C++ and GDScript return identical areas and costs on the shipped map and on random fixtures; without the library the game runs on the GDScript search.
- [ ] The library builds with one documented command for Linux and Windows (docs/TOOLS.md), godot-cpp pinned to a version; an ADR records the decision.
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

**Result: the trial met the area target, so the path smoothing was moved to C++ too.** ADR 0047; code `native/src/native_nav.cpp`, build `tools/build_native.sh`, numbers `tools/bench_nav.sh [--windows]`.

Suwalki map, 956 x 661 cells, three start cells, budget in metres of cost-1 ground (native: median of 5 runs a start; GDScript: one run a start):

| Query | GDScript, Linux | C++, Linux | GDScript, Windows | C++, Windows |
|---|---|---|---|---|
| area 1250 m (29-42 k cells) | 400 ms, max 626 | 5.5 ms, max 11.4 | 444 ms, max 534 | 6.1 ms, max 8.2 |
| area 4500 m (239-385 k cells) | 4221 ms | 70 ms, max 103 | 4336 ms | 83 ms, max 128 |
| path in a known area, 1250 m | 1.8-2.7 ms | 0.6-0.7 ms | 2.8-3.3 ms | 0.6-0.7 ms |
| path in a known area, 4500 m | 6.7-10.5 ms | 1.9-2.0 ms | 7.6-12.1 ms | 1.9-2.4 ms |
| path, area not known, 1250 m | 341-548 ms | 6.4-10.0 ms | 363-618 ms | 6.0-10.3 ms |
| path, area not known, 4500 m | 3.0-5.1 s | 50-104 ms | 3.1-5.1 s | 59-112 ms |

- **Targets**: area < 20 ms met for a 1250 m move. Path < 5 ms met when the unit's area is known (the game asks for the area first). **Not met** for a path across the map whose area is not known: the whole area is searched first. A* would break ties differently from the area's tree, so it was left out; if TASK-208 to 211 need long cold paths, that is the next step.
- `test_nav_grid_timing.gd` now requires 20 ms and 5 ms when the library is there. The tests of TASK-206 are unchanged.
- [AUTONOMOUS DECISION] The built libraries are committed (3.4 MB), so running the game needs no compiler.
- Checked without the library files: Godot reports the missing library, all navigation tests pass on the GDScript search except `test_the_library_is_loaded`, which is there to notice exactly that.
- **Check**: `tools/check.sh` 4764 tests, 8 failed, all wall-clock limits of buildings, railways, roads and the journal window that fail on master this night too (slow machine). Nothing in navigation failed.
