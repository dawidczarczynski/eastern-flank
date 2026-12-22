# TASK-278: Real-scale look: Terrain load time – a cheaper or batched exact raw_height for building fits and road drape (core)

- **Status**: idea
- **Layers**: core (`src/core/` WaterTerrain.drawn_height_at / RingSurface / terrain surface); callers in presentation: BuildingGround.fit via TerrainNear.raw_height, road drape
- **Depends on**: TASK-275q (done), TASK-275f (done)
- **Sections**: ARCHITECTURE "Chunked world"; Implementation notes of TASK-275f (2026-12-21 and 2026-12-22) and TASK-275q
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

Cut the load time of city maps: the exact ground height query (`raw_height`, ~20 us per vertex) is now the biggest single cost of the building plans and of the road ribbon drape.

## Context

- After 275q + 275f, Vilnius 64:17 summed worker plan time of buildings + buildings_far is 26.5 s (32.5 s before 275f). The ground fit is ~12 s of it: ~535 k `raw_height` calls at ~20 us (472 k distinct). With every other stage removed the plan would still take 13.6 s, so the fit is the limit.
- The same exact `ground_height` dominates the road ribbon drape (TASK-275i notes).
- Human decision 2026-12-22: TASK-275f closed at -18.6 % (gate -50 % waived); this task is the only path to the remaining saving.
- Ideas, to measure first and not promises: a batched block query (heights for a footprint / vertex set at once, sharing shore-distance and segment lookups); a cheaper `drawn_height_at` near water; a per-cut shared vertex cache (11.8 % repeats measured).

## Acceptance criteria (testable)

- [ ] Bit-identical: same heights as today for every queried point; goldens show 0 mismatches at 47:45 / town / Vilnius (as in 275q).
- [ ] Deterministic: same result for the same input regardless of batch order or batch size (unit test with shuffled / split batches).
- [ ] Pure core: new code is RefCounted / Resource only, no nodes; unit tests written first (TDD).
- [ ] [ASSUMPTION] Fit time at Vilnius falls by >= 50 % (12 s -> <= 6 s headless); measured with the stage timings of `ChunkManager.stats()`, numbers in Implementation notes.
- [ ] [ASSUMPTION] Batch API (e.g. heights for N points) equals N single `raw_height` calls on a shore, bridge and open-water fixture.
- [ ] [ASSUMPTION] BuildingGround.fit uses the batch API; the output md5 of every building plan equals the 2026-12-21 reference.
- [ ] [ASSUMPTION] Road drape switches to the batch API with bit-identical ribbons (md5 of road plans unchanged).
- [ ] Timing assertions (if any) go to `tests/timing_tests.txt`.
- No frame suite: nothing drawn changes.

## Open questions (for /refine-task)

- Target: is fit -50 % the right bar, or a total load-time number per map?
- Which callers switch to the batch API (building fit only, or road drape too; is the drape in scope)?
- Gate hexes / maps for the goldens beyond 47:45, town and Vilnius?
- Is a per-cut shared vertex cache worth it (11.8 % repeats) next to the batch query?

## Playtest (for the human)

1. Load Vilnius and 47:45; compare load time with the 275f numbers.
2. Buildings and roads look unchanged (output is bit-identical).

## Player manual

None (internal, no visible change).

## Out of scope

- Changing any height value, mesh or visual.
- GPU port of the ground fit.

## Implementation notes

_Filled in by the agent when done._
