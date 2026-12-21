# TASK-275i: Terrain load time – a cheaper road ribbon plan and drape per km

- **Status**: ready
- **Layers**: presentation (`RoadRibbonChunks`, `RoadRibbons`, `RoadJunctions`, `LatticeDrape`, `RoadRibbonField`)
- **Depends on**: TASK-275q (a cheaper exact `ground_height`; the drape is 82–89 % that query, see the 2026-12-21 notes), TASK-275b (done); soft: TASK-275h, TASK-275m (done; their numbers are the base)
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

### 2026-12-20: stopped at the measurement gate – the achievable saving is below half the target; nothing implemented

**Stop rule hit** (criterion 1: "if the achievable saving is < half of the 40 % target, stop and ask
the human"). The road ring is ~40-50 % exact drape, and the drape is ~85 % `TerrainSurface.ground_height`
(src/core, `WaterTerrain._shape` + `_dry`), which the presentation layer cannot make cheaper without
an approximation (forbidden) or a core change (outside this task's layers). The part the task's
layers own – the plan and the mesh – is only 31-38 % of the ring, so even an optimistic -40 % on it
plus the drape's bookkeeping gives ~-16..-18 % of the ring, below the 20 % stop line and far below
the 40 % gate. No code was changed (only the measurement tool, below). **Human decision needed**
(see "Options").

**Measurement setup**: `tools/load_time.sh --runs=3` on the Windows Godot (RX 580, i5-2500K),
HEAD f4fbbb9 (after TASK-275o), same session, `SCREENSHOT_ROAD_RING=600000`: the ring wait's cap
raised from 180 s to 600 s (new: `SCREENSHOT_ROAD_RING=<ms>` sets the cap, `tools/screenshot.gd` /
`tools/load_time.sh`), so every Vilnius run is a real "done" (176.6-178.8 s, none at the cap). Each
run's mirror copy of the switched file was checked with `cmp` against the working tree (the bound
code really ran; the file was restored and touched afterwards). Logs:
`.screenshots/load_time/275i_{base,bound_drape,bound_all}` (+ `.txt` summaries).

**Ring done after streaming began** (ms, median of 3; runs in brackets):

| | 47:45 | town | Vilnius 64:17 |
|---|---|---|---|
| base (today) | **80 156** (80 348 / 80 156 / 79 587) | **45 893** (45 853 / 46 068 / 45 893) | **177 404** (176 618 / 178 806 / 177 404) |
| target (-40 %) | <= 48 094 | <= 27 536 | <= 106 442 |
| bound A: drape skipped (flat heights; throwaway in `RoadRibbonField._road_part`) | 47 617 (47 659 / 47 521 / 47 617) | 28 186 (28 186 / 28 212 / 28 179) | 90 305 (89 459 / 90 305 / 91 389) |
| bound B: plan + drape skipped (`_road_part` returns null) | 17 245 (17 245 / 17 235 / 17 326) | 11 544 (11 636 / 11 544 / 11 543) | 34 681 (34 489 / 34 681 / 36 101) |
| → drape share (base - A) | 32.5 s (41 %) | 17.7 s (39 %) | 87.1 s (49 %) |
| → plan + mesh share (A - B) | 30.4 s (38 %) | 16.6 s (36 %) | 55.6 s (31 %) |
| → floor (B: bridge site search + decks, scheduling) | 17.2 s (21 %) | 11.5 s (25 %) | 34.7 s (20 %) |
| scene built (base / A / B, s) | 25.34 / 23.62 / 23.01 | 18.20 / 17.62 / 17.56 | 46.18 / 39.53 / 34.03 |

Even the plan + mesh removed entirely (bound B against A) misses -40 % at the town (-36 %) and
Vilnius (-31 %): the target needs the drape. Start radius done at 0 ms in every run.

**Per stage** (headless Linux, serial, every chunk part of the cut planned as `RoadRibbonField`
does; one-off script `.screenshots/prof_roads.gd`, not committed; ms and ms/km of drawn road):

| stage | 47:45 (1 424 km) | town (819 km) | Vilnius (2 662 km) |
|---|---|---|---|
| runs_in + strip select | 0.2 s · 0.1 | 0.1 s · 0.1 | 0.3 s · 0.1 |
| junctions (`build_near`, incl. patch building) | 7.2 s · 5.1 | 4.1 s · 5.0 | 17.3 s · 6.5 |
| end nodes | 0.3 s · 0.2 | 0.1 s · 0.2 | 0.6 s · 0.2 |
| claims raster | 0.5 s · 0.4 | 0.3 s · 0.3 | 1.2 s · 0.4 |
| strips (`append_run`, incl. ownership) | 13.4 s · 9.4 | 7.1 s · 8.7 | 27.6 s · 10.4 |
| · of which ownership (`_owned`) | 3.0 s · 2.1 | 1.8 s · 2.2 | 6.5 s · 2.5 |
| · of which densify + junction-cut pieces | 1.1 s · 0.8 | – | – |
| patches (`append_patch`) | 6.1 s · 4.3 | 3.4 s · 4.1 | 14.3 s · 5.4 |
| **plan total** | **27.7 s · 19.5** | **15.1 s · 18.4** | **61.3 s · 23.0** |
| drape (`LatticeDrape`) | 31.7 s · 22.3 | 15.7 s · 19.2 | 92.2 s · 34.6 |
| · ground_height calls | 26.7 s · 18.7 (84 %) | 12.9 s · 15.8 (82 %) | 81.9 s · 30.8 (89 %) |
| · lattice bookkeeping (cells, corners, per point) | 4.6 s · 3.3 | 2.6 s · 3.2 | 9.7 s · 3.6 |
| all parts | 61.9 s · 43.5 | 32.3 s · 39.4 | 158.8 s · 59.7 |

(The mesh creation `FeatureRibbons.real_road_mesh` is not in the headless profile; it is in
the Windows "plan + mesh" share.) Lattice vertices sampled per part: 872 628 at 47:45, of which
859 422 distinct – a cross-part height cache would save 1.5 %. The section densify of whole runs
(the "per-run section cache" idea) is 1.1 s of 13.4 s: runs are not re-densified much
(849 k dense points for 1 424 km).

**ground_height at 47:45** (168 k road lattice vertices, 99.96 % dry): 27.4 us = `height_at` 19.0
(`WaterTerrain.height_at` → `_shape` 18.6: DEM 2.0, shore distances 2.9, the rest the reach
segment loop and the lake bank) + `water_level_at` 6.8 (`_dry` 6.1, which repeats the shore
distances and the segment loop `_shape` just did). All of it is src/core.

**Achievable estimate in the task's layers**: plan + mesh -40 % (optimistic for GDScript: the
per-vertex appends of strips and patches are most of it; junctions shared between neighbouring
parts would save their 30-90 % margin overlap of the junction stage only) = -12.2 / -6.6 / -22.2 s,
plus half the drape's bookkeeping (-2.3 / -1.2 / -6 s scaled to Windows) = **~-18 % / -17 % / -16 %
of the ring** – below the 20 % stop line, and the 40 % / 70 %-of-bound gate is out of reach.

**Options for the human** (not done; pick one):
1. A core task (gameplay-engineer, `src/core/water_terrain.gd` / `terrain_surface.gd`): one exact
   `ground_height` pass that computes the shore distances and the reach segments once for `_shape`
   and `_dry` (they are computed twice today), and a dry fast path for cells with no bank or water
   within reach (the DEM there, bit for bit). With `ground_height` 3x cheaper the drape share falls
   by ~2/3 (-27 % / -26 % / -33 % of the ring); together with this task's plan work the 40 % is
   reachable. Then re-open this task on top of it.
2. Accept a smaller gate for this task (plan + mesh only, ~-16..-18 % expected) and implement it.
3. Drop the target: the ring streams in the background and the start view is complete at 0 ms.

**Tool change kept (uncommitted)**: `SCREENSHOT_ROAD_RING=<ms>` (a value above 1) sets the ring
wait's cap in `tools/screenshot.gd`; `tools/load_time.sh` passes it through (default 1 = 180 s as
before). No game code changed, no test added; `tools/check.sh` green (4 154 tests, 0 failed).
