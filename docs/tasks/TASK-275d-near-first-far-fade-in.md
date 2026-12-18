# TASK-275d: Terrain load time (4a/n) – near-first start rules for every chunk layer, deferred terrain macro and far shadow

- **Status**: ready
- **Layers**: presentation (`BattleController` loading, `ChunkManager`, `ChunkRings`, chunk layers' `loading_filter`, `TerrainMacro`, `FarSunShadow`, `LoadTimeline`)
- **Depends on**: TASK-275j (done) (soft: TASK-275k, TASK-275l, TASK-275b)
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; docs/GPU_SCATTER_PATTERNS.md §4-§5; TASK-275j Implementation notes §1, §3, §4; TASK-275b (road `loading_filter`, fade)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

Behind the loading screen every chunk layer builds only "start frustum ∩ the layer's draw reach + ~300 m margin", from one data row per layer. The rest of the rings, the terrain macro bakes and the far shadow build after the first frame. Layers that already fade in (foliage, GPU vegetation, roads via 275b) go near-first here; terrain and buildings keep their full prebuild until TASK-275n, roads get smaller chunks in TASK-275m.

## Context

TASK-275j measured on Windows (RX 580, 4-core i5-2500K, single runs, ±2 s):

- **The loading ring is 4040 m × 1.5.** Today every layer's prebuild covers practically the whole cut. Prebuild wall time ≈ (summed worker plan time) / 4.
- **Upper bound** (all layers except terrain off): −18.4 s at 47:45, −10.1 s town, −61.0 s Vilnius (base "scene built" 58.8 / 36.2 / 123 s). The foliage share shrinks after TASK-275k/275l, so the bound is re-measured (criterion 1).
- **Terrain macro** hits its 240-frame cap in some runs (+10–16 s): it must not block the loading screen.
- Mechanism today: `ChunkLayer.loading_filter` and `ChunkManager._waits_for_loading` (chunk_manager.gd ~479-487) apply while `ChunkManager.loading`; `ChunkRings` has `reach_m`, `build_factor` 1.5, `start_reach_m` per layer; `RoadRibbonField` (road_ribbon_field.gd:89-94) sets `loading_filter = in_start_view`. Build ring >= range / (1 - RESCAN_FRACTION) (GPU_SCATTER_PATTERNS §5) still holds *in play*; only the loading screen drops the factor.

Split of the original TASK-275d (human, 2026-12-18): this task (4a) = start rules, streaming, deferred stages, tooling. **TASK-275m** (4b) = road chunks of 8 units with a nearest-point radius. **TASK-275n** (4c) = fade and near-first for terrain and buildings, plus the stretch goal. Other siblings: TASK-275k/275l (GPU trees) run before; TASK-275g (vegetation masks), TASK-275i (cheaper road plan), TASK-275h (bridges per chunk) are separate.

## Decisions so far

Interview 2026-12-18 (human):
1. **Start view** = start frustum ∩ each layer's draw reach, plus a ~300 m margin (a first pan never shows empty ground). Same rule as the road layer: one data row per layer in `chunk_rings.tres` (`start_reach_m` / filter); no 1.5 build factor behind the loading screen.
2. Terrain and buildings keep their full prebuild here (TASK-275n); roads keep the 1 km rule until TASK-275m.
3. **Load gate:** >= 70 % of the bound for the layers this task limits, re-measured at task start (median of 3 `tools/load_time.sh` runs on the RX 580 / i5-2500K).
4. **Process lesson:** before implementing, skip the far part of those layers with a throwaway switch (not committed) and time the whole load.
5. Split in three (2026-12-18).

## Assumptions (human can change in review)

- **[ASSUMPTION]** The rest of every ring is built after the first frame with the spared-cores batches (as in play); the view ring is complete <= 10 s after the first frame (as 275b), at 60 FPS.
- **[ASSUMPTION]** Late chunks of layers that already fade (foliage, GPU vegetation, roads) keep their existing fade; no new shader variant or pipeline compile.
- **[ASSUMPTION]** Terrain macro bakes and the far sun shadow move after the "scene built" marker (`Gate.DEFERRABLE` stages shown after it); the 240-frame macro wait never blocks the loading screen.
- **[ASSUMPTION]** If the player pans or zooms early, the existing ChunkManager priority (nearest the camera target first) is enough; a test confirms it, no new code.
- **[ASSUMPTION]** `LOAD_FULL=1` makes screenshot / perf / readme tooling wait for the full prebuild so they stay deterministic. The menu battle backdrop is unaffected.
- **[ASSUMPTION]** "Every registered chunk layer" gets a rule row: terrain, terrain_near, buildings, buildings_far, foliage (what remains after 275k/275l), GPU vegetation layers with chunk rings, road_ribbons, road furniture. Terrain / buildings rows are explicit "full" until TASK-275n. The table is filled in Implementation notes.

## Acceptance criteria (testable)

Process:
- [ ] Before any change: with a throwaway switch (not committed) that skips the far part of the layers this task limits, `tools/load_time.sh` is run 3× per hex (47:45, town, Vilnius); medians and the re-measured bound are in Implementation notes. If the bound is < half of the 275j share for those layers, stop and ask the human.

Start rules (unit tests):
- [ ] Each registered chunk layer has an explicit start rule in `chunk_rings.tres` (`start_reach_m` row or an explicit "full"); a test fails for a layer missing from the table.
- [ ] For each limited layer, the set built before the first frame = chunks whose rectangle touches (start frustum ∩ `min(reach_m, start_reach_m)` + 300 m margin); chunks outside it are not built (test per layer on a fixture map).
- [ ] `build_factor` 1.5 is not applied while `ChunkManager.loading`; in play it is unchanged (test both).
- [ ] Layers marked "full" (terrain, buildings) build the same set as before this task.

Streaming:
- [ ] After the first frame the remaining chunks of every limited layer are built with the spared-cores batches; the view ring is complete <= 10 s after the first frame (test with a manual clock / frame count).
- [ ] Panning or zooming in the first 10 s: the unbuilt chunk nearest the camera target is queued before farther ones (test on `ChunkManager`).
- [ ] Chunks built after the first frame appear with their layer's existing fade; the frame suite counts +0 pipeline compiles.

Deferred stages and tooling:
- [ ] Terrain macro bakes and the far shadow start after the "scene built" marker; the loading screen closes while the macro is unfinished (test: the macro stage is `Gate.DEFERRABLE`).
- [ ] `LoadTimeline` prints the deferred stages after "scene built" in the `Load timeline:` line.
- [ ] `LOAD_FULL=1` makes `tools/screenshot.sh`, `tools/perf.sh` and `tools/readme_screenshot.sh` wait for the full prebuild (test: with the switch the first frame has every layer's whole ring built).

Load (measured, median of 3, RX 580 / i5-2500K, after 275k/275l):
- [ ] "Scene built" drops by >= 70 % of the re-measured bound for the limited layers at 47:45, town and Vilnius; numbers in Implementation notes.

Drawing:
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (views start, overview, mid, in_forest, village, town), the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [ ] The first-second hitch after the loading screen (frames > hitch_ms) is not worse than the last recorded row.

## Playtest (for the human)

1. Load 47:45, the town and Vilnius; read the `Load timeline:` line (scene built, deferred stages after it) and compare with Implementation notes.
2. In the first 10 s zoom out, tilt and pan to the edge of the start view: no empty ground, far trees / grass / roads fade in gently, no hitch.
3. After ~15 s the picture equals the old fully built scene.

## Player manual

None (load time only; far scenery fades in after the loading screen).

## Out of scope

- Road chunk size and nearest-point radius (TASK-275m); terrain and buildings near-first and their fade (TASK-275n).
- Making the plans cheaper (TASK-275k/275l, 275e, 275i); vegetation mask jobs (TASK-275g); bridges per chunk (TASK-275h).

## Implementation notes

_Filled in by the agent when done: bound re-measurement, per-layer start-rule table, load numbers, frame suite rows._
