# TASK-275i: Terrain load time – a cheaper road ribbon plan and drape per km

- **Status**: ready
- **Layers**: presentation (`RoadRibbonChunks`, `RoadRibbons`, `RoadJunctions`, `LatticeDrape`, `RoadRibbonField`)
- **Depends on**: TASK-275b (done); soft: TASK-275h, TASK-275m (done; their numbers are the base)
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering" (bullet "Roads and rivers"); Implementation notes of TASK-275b, TASK-275h (ring times)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The far road chunks stream in faster after the first frame (the road view ring), so roads are not missing or popping in while the player pans. The road mesh stays bit-identical.

## Context

- Since TASK-275b the start view's road chunks are built behind the loading screen (done at 0 ms after the first frame); the rest of the ring plans on one worker thread. After TASK-275h (RX 580, i5-2500K, medians): ring done 81.0 s (47:45), 46.6 s (town), 179.1 s (Vilnius; 2 of 3 runs hit the 180 s cap of the ring wait).
- Cost per km of road (TASK-275b, headless Linux): ~35 ms/km = plan ~23 ms/km (junctions around the cell 6.5 s, strips 12.0 s of which interval ownership 2.9 s, junction patches 6.2 s, end-node table 0.8 s on 1 424 km) + exact drape ~11 ms/km (`TerrainSurface.ground_height` ~25 us per near-lattice vertex under a road). Windows ~1.3x. Vilnius has ~2 660 km.
- Ideas to measure first: fewer temporary arrays / dictionaries per junction patch and verge band; strip section data computed once per run when a run crosses several cells (per-run cache within a chunk's parts); a cached exact DEM / water term per lattice block, or sharing heights with `TerrainNear`; less junction-margin overhead of small parts (4-unit parts +24 % over 16-unit chunks).

## Decisions (human, 2026-12-20)

- Metric: the road view ring done time (after the first frame, one worker thread), median of 3 on RX 580 / i5-2500K. ms/km of road per stage is a supporting number in the notes.
- Fidelity: bit-identical output (same arrays / meshes as today, a hash test per stage); the TASK-275b identity test (union of chunks == whole cut) stays green; deterministic whatever the thread count (1 and 4) and build order.
- Scope: (a) the plan (junctions around the cell, strips incl. interval ownership, junction patches, end-node table, per-run section cache, fewer temp arrays / dictionaries, small-part margin overhead) and (b) the exact drape (cheaper exact ground height per near-lattice vertex; equality must be proven).
- **[ASSUMPTION]** Model opus (tricky algorithm, determinism).
- **[ASSUMPTION]** Measure first: per stage ms/km and an upper bound with a throwaway switch (not committed) that skips the stage. A stage is changed only if its bound justifies it; the gate is >= 70 % of the summed bound.
- **[ASSUMPTION]** Node / scene tree / `RenderingServer` access stays out of the planners (tested off the main thread); no shared cache without a lock.
- **[ASSUMPTION]** The start view still completes on the first frame (start radius done at 0 ms); no frame suite run: the drawn output must not change (readme_screenshot image / map hash unchanged).
- **[ASSUMPTION]** Pure presentation layer; no data or GDD change.

## Expected saving

Ring done: 81.0 -> <= 48.6 s (47:45), 46.6 -> <= 28.0 s (town), 179 -> <= 107 s (Vilnius), i.e. >= 40 % each. The plan is ~2/3 and the drape ~1/3 of the per-km cost, so both parts are needed.

## Acceptance criteria (testable)

- [ ] Before any change: per stage ms/km (junctions, strips, ownership, patches, end nodes, drape) on 47:45 and a throwaway-switch upper bound of the ring time at the three hexes (median of 3). If the achievable saving is < half of the 40 % target, stop and ask the human.
- [ ] Measuring Vilnius: the 180 s ring-wait cap is raised for the measurement (documented in the notes), so the ring time is a real "done" value, not the cap.
- [ ] Every changed stage's output (plan arrays per chunk part, junction table, patches) is hash-equal to before on a fixture street grid and on 47:45 chunks (test).
- [ ] Exact drape: every near-lattice vertex height equals the current `TerrainSurface.ground_height` result bit for bit (test: all vertices of several real-data chunks, incl. water edges and chunk borders); no approximation.
- [ ] The TASK-275b identity test (union of chunk cells == whole-cut `RoadRibbons.mesh`, two cell sizes) and the bridge-deck tests of TASK-275h stay green.
- [ ] Deterministic: the same hashes with the pool at 1 and at 4 threads and in forward / reverse build order (test).
- [ ] No node, scene tree or `RenderingServer` access in any changed planner function (test calls them off the main thread).
- [ ] The start radius is still complete at 0 ms after the first frame at all three hexes; "scene built" is not slower than after TASK-275h.
- [ ] Load gate: ring done drops by >= 40 % at 47:45 (<= 48.6 s), town (<= 28.0 s) and Vilnius (<= 107 s), median of 3, base re-measured the same day, and >= 70 % of the measured bound is reached; per-stage ms/km before / after in the notes.
- [ ] `tools/readme_screenshot.sh` image unchanged (or a map hash equal to before).

## Playtest (for the human)

1. Run `tools/load_time.sh` at 47:45, the town and Vilnius 64:17; read the `Load timeline:` and `view ring done` lines.
2. Ring done is >= 40 % shorter than the numbers above; the start view is complete at 0 ms.
3. Fly around while the ring streams: no gaps, no popping beyond the usual fade-in, roads and bridges look as before.

## Player manual

None (load time only).

## Out of scope

- `unit_views` waiting ~4.4 s for frames while workers plan road chunks: stays unowned (a future task if it still matters after this one).
- More worker threads for the ring.
- Any look change (coarser drape, simpler junctions), vegetation, other layers (TASK-275f/g/o).
- A frame suite run (nothing the battle scene draws changes).

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations._
