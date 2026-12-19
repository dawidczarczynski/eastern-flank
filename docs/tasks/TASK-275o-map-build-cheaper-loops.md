# TASK-275o: Terrain load time (5b/n) – cheaper or tiled long loops of the map build

- **Status**: blocked
- **Layers**: presentation (`FeatureRibbonPlanner.clearance_index`, `TreeLines`, `SatelliteColour.from_layer`, `RealScaleVegetation`, whatever is still long after TASK-275e)
- **Depends on**: TASK-275e
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; Implementation notes of TASK-275a, TASK-275e, TASK-276, TASK-277
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The long GDScript loops that remain in the map build after the overlap (TASK-275e) get cheaper algorithms or are tiled, so the longest stages shrink. The map stays bit-identical.

## Context

- Measured 2026-12-19 on 47:45 (before 275e): ribbon_clearance 4.8 s, tree_lines 4.2 s, forest 3.4 s, cover/colour 1.8 s, water_terrain 1.3 s, grass 1.3 s, parcels_apply 5.0 s, crops 0.7 s, far_shadow 1.4 s. Full table and the idle-core analysis: TASK-275e.
- Known candidates: the clearance index's ~1 M segment registrations made one by one in GDScript (275a notes); `TreeLines` loops; the colour crop (`SatelliteColour.from_layer` samples the layer's own pixel centres, so probably an image crop – prove equality first); and whatever is still long in the `Load timeline` after 275e.
- The list of stages is decided from the state after 275e, not from the table above.

## Decisions (human, 2026-12-19)

- Stages: all that are still >= ~0.7 s after 275e, biggest first.
- Approach: cheaper algorithms or tiling of the remaining long loops (overlap was 275e).
- Output bit-identical: same arrays and meshes as today, a hash test per stage (as in 275a); deterministic whatever the thread timing.
- Load gate: >= 70 % of the upper bound re-measured from the state after 275e, with a throwaway switch; stop and ask the human if the bound is below half of the expected share.
- [ASSUMPTION] Node / scene tree / RenderingServer work stays on the main thread; only pure data planning may use workers (no shared caches without a lock).
- [ASSUMPTION] Timings: median of 3 `tools/load_time.sh` runs, base re-measured the same day.

## Expected saving

Estimate (replaced by the measured bound): about −3 s (47:45) / −2 s (town) / −5 s (Vilnius), the rest of the −9 / −5 / −13 s target after 275e's −6 / −3 / −8 s. Can move behind the first frame: no, except possibly the far parts of the tree lines.

## Acceptance criteria (testable)

- [ ] Before any change: re-measure the base after 275e; with a throwaway switch (not committed) that skips the candidate stages, record the bound at the three hexes (median of 3). If it is < half of the expected share (−1.5 / −1 / −2.5 s), stop and ask the human.
- [ ] The clearance index registers segments in a way that cuts the stage to <= 50 % of its post-275e time on 47:45 (e.g. batched `PackedArray` writes or a coarser cell grid); `is_clear` answers identical for every sampled point (test: 10 000 random points on a fixture hex, equal to the old index).
- [ ] The colour crop: `SatelliteColour.from_layer` equals the per-pixel `layer.sample` result byte for byte (test on a fixture layer incl. edge pixels) before the image-crop path replaces it; if not equal, keep the old path and say so in the notes.
- [ ] `TreeLines` output (positions, kinds, order) hash equal to before (test), stage <= 50 % of its post-275e time.
- [ ] Every other stage still >= 0.7 s after 275e: hash of its output equal to before, with the pool at 1 and at 4 threads (test).
- [ ] No node, scene tree or `RenderingServer` access in any changed planner function (test calls them off the main thread).
- [ ] Yields between stages (`build_pause`) still fire >= 250 ms apart; a tiled loop yields between tiles where it exceeds 250 ms.
- [ ] Load gate: "scene built" drops by >= 70 % of the re-measured bound at 47:45, town and Vilnius (median of 3, RX 580 / i5-2500K); per-stage ms before / after in the notes.
- [ ] `tools/readme_screenshot.sh` image unchanged (or a map hash equal to before).

## Playtest (for the human)

1. Open the terrain viewer at 47:45, the town and Vilnius 64:17; read the `Load timeline:` line.
2. The listed stages are shorter, the load log shows no long main-thread block without a note, and the terrain is unchanged.

## Player manual

None (load time only).

## Out of scope

- Road ribbons (TASK-275i), chunk plans (TASK-275f), vegetation masks (TASK-275g), overlapping stages as worker jobs (TASK-275e).
- `unit_views` waiting 4.4 s for frames while workers plan road chunks (TASK-275i).
- A frame suite run (nothing the battle scene draws changes).

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations._
