# TASK-303: Ring water load time back within +0.3 s

- **Status**: blocked
- **Layers**: presentation (water terrain ring build, water field, map view load scheduling)
- **Depends on**: TASK-226b
- **Sections**: TASK-226b Implementation notes (load measurements, follow-ups)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Split from TASK-226b ([NIGHT DECISION] 2026-12-23): ring water is merged, but the HIGH Suwałki load is +1.2 s over the warm baseline (26.27 s with ring water vs 23.25 s with `RING_WATER_OFF=1` on the same code; 24.9–25.1 s for the old code). TASK-226b's criterion was ≤ +0.3 s. The cost left is the core `WaterTerrain.for_ring` build (lake pull 1.1 s, ring prime 0.54 s, shore index 0.47 s) and the water field join (0.8 s). The water field memory grew from ~34 MB to ~97 MB.

## Acceptance criteria (testable)

- [ ] Suwałki HIGH "scene built" with ring water is ≤ +0.3 s over the same tree with `RING_WATER_OFF=1` (3 runs each, warm cache, numbers in Implementation notes); time the stages first (`ChunkManager.stats()`, the water timers) before optimising.
- [ ] Ideas to measure (pick by measurement): coarser lake pull outside the drawn map, ring prime in parallel, a coarser second water field for the ring instead of one large field.
- [ ] The view does not change: before/after side-by-side shots of north 5 / north 24 (`tools/side_by_side.sh`); `tools/border_seam.sh` no worse than TASK-226b's numbers.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0, then `--record`, `docs/perf/history.csv` committed.

## Implementation notes
