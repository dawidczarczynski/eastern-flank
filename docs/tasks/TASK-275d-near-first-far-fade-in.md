# TASK-275d: Terrain load time (4a/n) – near-first start rules for every chunk layer, deferred terrain macro and far shadow

- **Status**: done (superseded by TASK-275m / TASK-275n)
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

**1. Upper bound re-measured (2026-12-18, after TASK-275k, commit 23e213e; stopped here – the bound is below half of the 275j share).**

Throwaway switch `LOAD_BOUND_SKIP=1` (not committed): while `ChunkManager.loading`, every chunk of the layers this task limits (`trees`, `forest`, `grid`, `marks`, `furniture`) is held back (stronger than "skip the far part": the near part is skipped too), and the far-shadow wait and the terrain macro wait run un-awaited after the loading screen. Terrain, buildings and roads unchanged (275n / 275m). `tools/load_time.sh`, RX 580 / i5-2500K, "scene built" (s), logs in `.screenshots/load_time/275d_bound`:

| hex | base (275k, median of 3) | switch runs | median | bound | 275j share of these layers (trees + scatter + macro) | half |
|---|---|---|---|---|---|---|
| 47:45 | 49.1 | 45.89 / 45.42 / 45.59 | 45.59 | **-3.5** | -10.7 - 0.5 = -11.2 | 5.6 |
| town | 30.4 | 27.59 / 27.67 / 30.42 | 27.67 | **-2.7** | -7.3 (275k re-measure) | 3.7 |
| Vilnius 64:17 | 95.8 | 91.79 / 91.51 / 90.91 | 91.51 | **-4.3** | -27.7 (275k: -31.6) | 13.9 |

Where the remaining load goes (bound runs, median run):
- The limited layers' summed worker plan time is now small: `trees` 3.4 / 2.7 / 5.9 s, `furniture` 1.7 / 1.4 / 3.7 s, `grid` 0.4-0.5 s, `forest` / `marks` < 0.1 s (275k_after logs) – about 1.4 / 1.1 / 2.5 s of prebuild wall on 4 cores. TASK-275k already took the foliage share the 275j bound was made of.
- The terrain macro wait (1.4 s, 85 frames) is the rest of the gain.
- **The far shadow does not move by skipping its wait:** `far_shadow` stays 1.45 / 1.21 / 1.88 s with the wait un-awaited, so the cost is the main-thread `FarSunShadow.start_for` itself. Deferring it would need start_for split over frames (or onto a worker), otherwise it is a 1.2-1.9 s freeze after the first frame. Even counted in full the bound would be ~-4.9 / -3.9 / -6.2 s.
- The prebuild is now terrain + buildings + roads: worker plan 13.3 + 9.3 + 15.8 s at 47:45, 9.6 + 5.4 + 3.2 s town, 17.1 + 42.3 + 79.1 s Vilnius (4 road chunks of 2.3 km: the long pole, prebuild wall 35 s). The near-first saving that is left lives in TASK-275m (road chunks) and TASK-275n (terrain and buildings near-first).

**2. Decision (human, 2026-12-18): folded into TASK-275m / TASK-275n.** No code was changed in this task. Its mechanism – the per-layer start-rule table, the start set (frustum ∩ reach + 300 m, no build factor while loading), streaming after the first frame, the deferred terrain macro wait, `LoadTimeline` deferred stages and `LOAD_FULL` tooling – moves to TASK-275m, where it lands together with the road chunks that carry the gain; TASK-275n applies it to terrain and buildings. The far-shadow deferral needs `FarSunShadow.start_for` split over frames (or onto a worker) and is left out (gain ~1.2-1.9 s).
