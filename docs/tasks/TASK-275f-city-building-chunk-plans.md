# TASK-275f: Terrain load time (6/n) – cheaper building chunk plans in cities

- **Status**: ready
- **Layers**: presentation (`BuildingMeshes` plan_tile / plan_far / mesh_of / silhouette_of, `BuildingField` layers `buildings` / `buildings_far`, `BuildingMass`, `BuildingMask`, `BuildingFacadeLayout`, `BuildingExtras`)
- **Depends on**: TASK-275a (done); soft: TASK-275n (done; its numbers are the base)
- **Sections**: ARCHITECTURE "Chunked world"; Implementation notes of TASK-195a, TASK-275a, TASK-275e (table with the `buildings` stage), TASK-275n (ring fill); ADR 0044 appendix (the LOD1 spike)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The LOD1 and far building tiles of a city cut (Vilnius) cost far less worker time to plan, so the building ring fills sooner after the first frame. The buildings stay bit-identical.

## Context

- This task was written before TASK-275n. Then the plan time sat inside `chunk_prebuild` before the first frame (history: Vilnius `plan buildings` 42.2 s + `plan buildings_far` 4.7 s summed worker time, 47:45 7.5 + 1.8 s, town 3.6 + 1.6 s, TASK-275a table).
- Since TASK-275n only the start view's buildings are built behind the loading screen; the rest is planned after the first frame (the ring fill). Moved worker plan time: buildings ~4 s (47:45) and ~27 s (Vilnius). Ring fill with a still camera (`Chunk rings:` line): 13.4 s (47:45), 8.4 s (town), 25.9 s (Vilnius). Now the plan time shows as ring fill and as frame-time pressure while the player pans, not as loading time.
- ADR 0044 spike: one LOD1 tile plan is ~270-330 ms for 278 buildings (9 804 vertices). A bake was rejected (ADR 0044 withdrawn), so the runtime plan has to get cheaper.
- Out of scope here: the main-thread `map_build/buildings` field setup (~3 s at Vilnius, 0.9-1.2 s elsewhere).
- Ideas to measure first (not promises): per-building work repeated per part (fit to the ground, facade layout, street lookup, style colours); temporary arrays / dictionaries per building; the mask and silhouette work done twice; part-count overhead; caches shared between `plan_tile`, `plan_far` and the mask. Shared roof / wall templates only if they yield identical vertices.

## Decisions (human, 2026-12-20)

- Metric: summed worker plan time of `plan buildings` + `plan buildings_far` at Vilnius 64:17 drops by >= 50 % against the base re-measured at task start (about 27 s -> <= 13.5 s; the exact limit is half of the re-measured base), median of 3 on RX 580 / i5-2500K. Ring fill after loading (still camera, `Chunk rings:` line) is a supporting number in the notes and must not get slower.
- Fidelity: bit-identical output: the same meshes / arrays per tile as today (hash test per tile and plan stage), deterministic with the pool at 1 and 4 threads and in any build order. No coarser far LOD, no approximate shared templates.
- Scope: the worker plan only. Not the main-thread field setup.
- Hexes: the gate is Vilnius only; Suwalki 47:45 and Suwalki town must not get slower (plan time and "scene built").
- **[ASSUMPTION]** Model opus (tricky algorithm, determinism).
- **[ASSUMPTION]** Measure first: a per-stage profile of one LOD1 tile plan (footprint, roof, walls, facade, mask, silhouette, colours, array assembly) and an upper bound with a throwaway switch (not committed) that skips the stage. A stage is changed only if its bound justifies it; the gate is >= 70 % of the summed bound.
- **[ASSUMPTION]** Planners stay free of node / scene tree / `RenderingServer` access (tested off the main thread); no shared cache without a lock.
- **[ASSUMPTION]** The start view is still complete on the first frame.
- **[ASSUMPTION]** Pure presentation layer; no data, GDD or manual change.

## Expected saving

Vilnius: ~27 s -> <= 13.5 s summed worker plan time (-50 %), ring fill 25.9 s -> shorter by about the same share of the plan part. 47:45 and town: no slower.

## Acceptance criteria (testable)

- [ ] Before any change: base re-measured (3 runs, median) for `plan buildings` + `plan buildings_far` at all three hexes, a per-stage profile of one LOD1 tile plan, and a throwaway-switch upper bound at Vilnius. If the bound is < half of the 50 % target (< 25 % of the base), stop and ask the human.
- [ ] Every changed stage's output (arrays of `plan_tile`, `plan_far`, the mask, the silhouette) is hash-equal to before per tile on a fixture set and on real tiles of 47:45 and Vilnius (test).
- [ ] Deterministic: the same hashes with the pool at 1 and at 4 threads and in forward / reverse build order (test).
- [ ] No node, scene tree or `RenderingServer` access in any changed planner function (test calls them off the main thread).
- [ ] The existing building tests (tile ownership, parts, mask, LOD hand-over) stay green; no new tile, part or cache-size behaviour visible to `BuildingField` callers.
- [ ] The start view is still complete at 0 ms after the first frame at all three hexes; "scene built" at 47:45 and the town is not slower (median of 3).
- [ ] Load gate: summed `plan buildings` + `plan buildings_far` at Vilnius <= 50 % of the re-measured base (median of 3, RX 580 / i5-2500K) and >= 70 % of the measured bound is reached; 47:45 and town plan time not above their base; per-stage before / after and the ring fill (`Chunk rings:` line, Vilnius not slower) in the notes.
- [ ] Nothing drawn changes: `tools/readme_screenshot.sh` image unchanged (or a map hash equal to before).

## Playtest (for the human)

1. Run `tools/load_time.sh` at Vilnius 64:17; read the `Load timeline:` line and the plan times of `buildings` / `buildings_far`.
2. Expect about half the summed plan time of the base; the same for 47:45 and the town or less.
3. Look at the city: buildings, roofs, walls, windows and the vegetation gaps around them are identical to before.
4. Fly around while the ring fills: no holes, no longer fade-in of far buildings than before.

## Player manual

None (load time only).

## Frame suite

Not run: nothing the battle scene draws changes (the output is bit-identical), so the frame suite and `--record` are skipped. The hash tests and the unchanged readme image prove it.

## Out of scope

- The main-thread `map_build/buildings` field setup (maybe a later task).
- A coarser far LOD, approximate shared templates or any other look change.
- More worker threads, pool priority and ring order (TASK-275m / 275n).
- Road, terrain and vegetation plans (TASK-275i, 275g, 275o).

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations._
