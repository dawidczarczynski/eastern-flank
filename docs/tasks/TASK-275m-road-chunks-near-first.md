# TASK-275m: Terrain load time (4b/n) – road chunks of 8 units with a nearest-point start radius

- **Status**: blocked
- **Layers**: presentation (`RoadRibbonField`, `ChunkRings`, road chunk grid)
- **Depends on**: TASK-275d (soft: TASK-275b, TASK-275i)
- **Sections**: ARCHITECTURE "Chunked world"; TASK-275b (road `loading_filter`, fade, ribbons per chunk); TASK-275j Implementation notes §1, §3
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

Vilnius no longer builds whole 2.3 km road chunks behind the loading screen: the start radius is measured to a chunk's nearest point and road chunks are 8 units (1.15 km) instead of 16.

## Context

- `road_ribbons` layer off saves −18.1 s at Vilnius (−3.1 s at 47:45); the Vilnius start chunk alone is 77 s of worker time because the 1 km start radius (`start_reach_m`, TASK-275b) selects whole 16-unit chunks (`LatticeDrape` per near-lattice vertex under every road point).
- The chunk grid changes, so the frame suite and seam checks (chunk borders, junctions) apply.
- Siblings: TASK-275d (4a, start rules; this task uses them), TASK-275n (4c, terrain / buildings), TASK-275i (cheaper road plan / drape, may further reduce the cost).

## Decisions so far (2026-12-18, human)

- Roads: nearest-point start radius + 8-unit chunks (1.15 km).
- Own load gate: >= 70 % of the `road_ribbons` layer-off bound at Vilnius (−18.1 s today), re-measured at task start.

## Acceptance criteria (testable)

- [ ] Before any change: with a throwaway switch (not committed) that skips `road_ribbons` far chunks, time Vilnius with `tools/load_time.sh` (median of 3); record the re-measured bound in Implementation notes. If it is < half of 18.1 s, stop and ask the human.
- [ ] Road chunk size is 8 units; a test checks the grid and that every road point belongs to exactly one chunk.
- [ ] The start radius is measured to the chunk's nearest point: a chunk whose nearest point is within `start_reach_m` (+ 300 m margin, 275d) and touches the start frustum is built before the first frame; one whose nearest point is farther is not (test on a fixture).
- [ ] The Vilnius start frustum selects <= 6 road chunks, each with worker plan time <= 25 s (measured, recorded).
- [ ] Seam test: the ribbon outline at an 8-unit chunk border and at a junction lying on a border equals the 16-unit result within 0.05 m; no gap, no doubled ribbon.
- [ ] Background road chunks still fade in over <= 1 s (275b) with +0 pipeline compiles.
- [ ] Load gate: Vilnius "scene built" drops by >= 70 % of the re-measured road bound (median of 3, RX 580 / i5-2500K); 47:45 and town not slower than before.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (views start, overview, mid, in_forest, village, town), recorded (`--record`, `docs/perf/history.csv` committed), rows in Implementation notes.

## Playtest (for the human)

1. Load Vilnius; read `Load timeline:` (scene built).
2. Fly along roads crossing chunk borders and junctions (borders every ~1.15 km): no gaps, doubled or z-fighting ribbons, no popping.

## Player manual

None.

## Out of scope

- Cheaper road plan / drape (TASK-275i); bridges per chunk (TASK-275h); terrain and buildings (TASK-275n).

## Implementation notes

_Filled in by the agent when done._
