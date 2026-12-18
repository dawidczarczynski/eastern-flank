# TASK-275m: Terrain load time (4b/n) – road chunks of 8 units with a nearest-point start radius

- **Status**: ready
- **Layers**: presentation (`RoadRibbonField`, `ChunkRings`, road chunk grid; from TASK-275d: `ChunkManager`, chunk layers' `loading_filter`, `BattleController` loading, `TerrainMacro`, `LoadTimeline`, screenshot / perf / load-time tooling)
- **Depends on**: – (soft: TASK-275b, TASK-275i)
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; docs/GPU_SCATTER_PATTERNS.md §4-§5; TASK-275d (folded in: Decisions, Implementation notes §1); TASK-275b (road `loading_filter`, fade, ribbons per chunk); TASK-275j Implementation notes §1, §3
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

Vilnius no longer builds whole 2.3 km road chunks behind the loading screen: the start radius is measured to a chunk's nearest point and road chunks are 8 units (1.15 km) instead of 16. This task also lands the near-first mechanism folded in from TASK-275d: one start-rule row per chunk layer, streaming of the rest after the first frame, the deferred terrain macro wait and `LOAD_FULL` tooling (TASK-275n then applies it to terrain and buildings).

## Context

- `road_ribbons` layer off saves −18.1 s at Vilnius (−3.1 s at 47:45); the Vilnius start chunk alone is 77 s of worker time because the 1 km start radius (`start_reach_m`, TASK-275b) selects whole 16-unit chunks (`LatticeDrape` per near-lattice vertex under every road point).
- The chunk grid changes, so the frame suite and seam checks (chunk borders, junctions) apply.
- **Folded in from TASK-275d (human, 2026-12-18):** its own bound (trees / forest / grid / marks / furniture held back while loading, macro wait deferred) was only -3.5 / -2.7 / -4.3 s after TASK-275k, below its gate; the mechanism is still needed by this task and 275n, so it lands here without a separate gate. See TASK-275d Implementation notes §1 for the measured per-layer plan times.
- Design notes from the 275d study: `tools/screenshot.gd` disables the battle's processing, so plain screenshot runs (default start camera, no `SCREENSHOT_CAMERA` / `SCREENSHOT_FOCUS`, which already call `finish_chunks`) would lack far content – `screenshot.sh` defaults to `LOAD_FULL=1`, `load_time.sh` sets `LOAD_FULL=0`. In play, multi-second road chunks block the shared batches; trees / grid / furniture must not queue behind them (road layer at lower priority, or its own batch slot).
- The far sun shadow stays where it is (`FarSunShadow.start_for` is 1.2-1.9 s on the main thread; deferring it needs a split over frames – not in scope).
- Siblings: TASK-275d (4a, folded into this task), TASK-275n (4c, terrain / buildings), TASK-275i (cheaper road plan / drape, may further reduce the cost).

## Decisions so far (2026-12-18, human)

- Roads: nearest-point start radius + 8-unit chunks (1.15 km).
- Own load gate: >= 70 % of the `road_ribbons` layer-off bound at Vilnius (−18.1 s today), re-measured at task start.

## Acceptance criteria (testable)

- [ ] Before any change: with a throwaway switch (not committed) that skips `road_ribbons` far chunks, time Vilnius with `tools/load_time.sh` (median of 3); record the re-measured bound in Implementation notes. If it is < half of 18.1 s, stop and ask the human.
Near-first mechanism (from TASK-275d, no separate load gate):
- [ ] Each registered chunk layer has an explicit start rule in `chunk_rings.tres` (`start_reach_m` row or an explicit "full"); a test fails for a layer missing from the table. Terrain and buildings rows are "full" until TASK-275n; the table is in Implementation notes.
- [ ] For each limited layer, the set built before the first frame = chunks touching (start frustum ∩ `min(reach_m, start_reach_m)` + 300 m margin); chunks outside it are not built (test per layer on a fixture map). Layers marked "full" build the same set as before.
- [ ] `build_factor` 1.5 is not applied while `ChunkManager.loading`; in play it is unchanged (test both).
- [ ] After the first frame the remaining chunks of every limited layer are built with the spared-cores batches; the view ring of the non-road layers is complete <= 10 s after the first frame even while road chunks are still building (test with a manual clock / frame count).
- [ ] Panning or zooming early: the unbuilt chunk nearest the camera target is queued before farther ones (test on `ChunkManager`).
- [ ] The terrain macro wait no longer blocks the loading screen (macro stage `Gate.DEFERRABLE`, test); `LoadTimeline` prints the deferred stages after "scene built".
- [ ] `LOAD_FULL=1` makes `tools/screenshot.sh`, `tools/perf.sh` and `tools/readme_screenshot.sh` wait for the full prebuild (default on for them, off for `tools/load_time.sh`; test: with the switch the first frame has every layer's whole ring built).

Road chunks:
- [ ] Road chunk size is 8 units; a test checks the grid and that every road point belongs to exactly one chunk.
- [ ] The start radius is measured to the chunk's nearest point: a chunk whose nearest point is within `start_reach_m` (+ 300 m margin) and touches the start frustum is built before the first frame; one whose nearest point is farther is not (test on a fixture).
- [ ] The Vilnius start frustum selects <= 6 road chunks, each with worker plan time <= 25 s (measured, recorded).
- [ ] Seam test: the ribbon outline at an 8-unit chunk border and at a junction lying on a border equals the 16-unit result within 0.05 m; no gap, no doubled ribbon.
- [ ] Background road chunks and every late chunk of the limited layers fade in with their layer's existing fade (roads <= 1 s, 275b); +0 pipeline compiles.
- [ ] Load gate: Vilnius "scene built" drops by >= 70 % of the re-measured road bound (median of 3, RX 580 / i5-2500K); 47:45 and town not slower than before.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (views start, overview, mid, in_forest, village, town), recorded (`--record`, `docs/perf/history.csv` committed), rows in Implementation notes.

## Playtest (for the human)

1. Load 47:45, the town and Vilnius; read `Load timeline:` (scene built, deferred stages after it).
2. In the first 10 s zoom out, tilt and pan to the edge of the start view: no empty ground, far trees / grass / roads fade in gently, no hitch; after ~15 s the picture equals the old fully built scene.
3. Fly along roads crossing chunk borders and junctions (borders every ~1.15 km): no gaps, doubled or z-fighting ribbons, no popping.

## Player manual

None (load time only; far scenery fades in after the loading screen).

## Out of scope

- Far-shadow deferral; cheaper road plan / drape (TASK-275i); bridges per chunk (TASK-275h); terrain and buildings (TASK-275n).

## Implementation notes

_Filled in by the agent when done._
