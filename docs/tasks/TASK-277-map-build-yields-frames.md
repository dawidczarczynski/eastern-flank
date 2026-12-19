# TASK-277: Loading screen: the map build yields a frame after each stage (no 30 s window freeze)

- **Status**: to playtest
- **Layers**: presentation (`MapView.build`, `BattleController`)
- **Depends on**: – (soft: TASK-276)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: perf-scale

## Goal

The battle's map build (`map_build`, ~33 s at 47:45) is one synchronous call, so the window draws no frame for its whole length: the loading screen, its progress bar and the terrain viewer's load log (TASK-276) freeze, and Windows may mark the window "Not responding". The build should hand a frame back after each of its stages.

## Decisions (human, 2026-12-19)

- Yield only between the stages of `MapView.build`; splitting the long stages themselves (ribbons, parcels_apply, tree_lines, forest: 3–5 s each) belongs to TASK-275e.

## Acceptance criteria (testable)

- [x] With a pause signal set, `MapView.build` awaits it after each top-level stage (>= 15 pauses) and finishes once they have passed; without one (tests, tools, arena) it never suspends and returns built (test).
- [x] `MapView._process` does nothing while a build is suspended (no chunk plans, fades or vegetation on a half-built map).
- [x] `BattleController` sets the pause to `RenderingServer.frame_post_draw` for its build and clears it afterwards.
- [x] Load time at 47:45 (`tools/load_time.sh`, median of 3) is not worse than +2 % of 41.1 s.
- [x] `tools/check.sh` passes.

## Playtest (for the human)

1. Terrain viewer → 47:45 and Vilnius: the load log now updates during the map build, at least once per stage (still in steps of up to 3–5 s on the long stages).
2. Start a battle: the window stays responsive while it loads (no "Not responding").

## Player manual

None.

## Out of scope

- Splitting the long stages (TASK-275e); moving the build off the main thread.

## Implementation notes

- `MapView.build` awaits `_pause()` after each of its 20 top-level stages. `_pause` awaits `build_pause` (a Signal) only when one is set **and** >= `build_pause_usec` (250 ms) has passed since the last frame, so short stages cost no frame. Unset (tests, tools, the arena), the function never suspends and returns built as before: the 46 callers are unchanged.
- `MapView._process` returns at once while `_in_build` (`is_building()`), so no chunk plans, fades or vegetation run on a half-built map.
- `BattleController` sets `build_pause = RenderingServer.frame_post_draw` and turns `viewport.disable_3d` on during the build, because the opaque loading screen hides the world anyway; with 3D drawing on, the extra frames cost +0.6-1.0 s.
- Tests: `tests/unit/test_map_view_build_pause.gd` (no pause = synchronous; a pause after each stage until done with `_process` a no-op meanwhile; short stages skip the pause).
- Load time, `tools/load_time.sh --hexes=47:45`, 3 runs, RX 580 / i5-2500K:

| | runs | median | map_build |
|---|---|---|---|
| before (TASK-275n) | 41.32 / 41.12 / 40.98 s | 41.12 s | 31.7-32.1 s |
| every stage yields, 3D drawn | 41.61 / 42.61 / 42.02 s | 42.02 s (+2.2 %) | 32.2-33.3 s |
| 250 ms throttle | 41.16 / 42.15 / 41.95 s | 41.95 s | 31.8-32.8 s |
| throttle + no 3D during the build (final) | 41.60 / 41.88 / 41.57 s | **41.60 s (+1.2 %)** | 32.1-32.6 s |

- The long stages (ribbon_clearance 4.8 s, ribbons/sites 3.2 s, parcels_apply 5.0 s, tree_lines 4.2 s, forest 3.4 s, terrain_coarse 3.1 s) still block in one piece. Splitting them is TASK-275e.
