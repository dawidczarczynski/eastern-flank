# TASK-218b: Road furniture by road class (2/2) – roundabouts, traffic lights

- **Status**: ready
- **Layers**: data (rows in `RoadFurnitureRules`) + presentation (junction planner)
- **Depends on**: TASK-218a (rule resource, planner, drawer, signs), TASK-202 (junctions, classes)
- **Sections**: ARCHITECTURE "Terrain rendering" (road ribbon bullet); code (grep CODEMAP): `bridge_sites.gd`, `bridges.gd`, `FeatureRibbonPlanner`, `RoadFurniturePlanner` (218a)
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Junctions look like real ones: a simple roundabout in towns and traffic lights at main-road crossings in towns. Rule-based per road class. `true` preset only. (Overpasses moved to TASK-255, 2026-12-11: they come from OSM `bridge` / `layer`, not from rules.)

## Decisions / assumptions

- **[ASSUMPTION]** Roundabout: a junction of roads of class ≤ 3 inside a settlement with ≥ 4 links gets an island disc (8 m radius), a ring ribbon and 4 yield signs; a T-junction does not. "Rozjazdy" is read as junctions; full motorway interchanges with slip roads are a follow-up.
- **[ASSUMPTION]** Traffic lights: only where class 2 crosses class ≤ 3 in a settlement; one set per crossing (a pole with a light head at each arm). No light emission animation beyond a static colour (one emissive material, no per-instance lights).
- GPU-first as in 218a (repeated items placed in the shader; only junction / crossing sites come from the CPU); performance as in 218a (shared meshes, MultiMesh where repeated).
- **Road pipeline since this task was written (2026-12-22):** road ribbons are planned and built per chunk around the camera (TASK-275b, 8-unit road chunks with a nearest-point start radius TASK-275m), the plan and drape are cheaper and shared (TASK-275i, junction memo, `Claims` ownership), bridges are planned per chunk (TASK-275h). Read those tasks' Implementation notes before planning; new geometry must fit the per-chunk plan, stay bit-identical where it does not change the look, and keep the road ring load numbers of TASK-275i.

## Acceptance criteria (testable)

- [ ] Rule rows for roundabout / traffic light live in `RoadFurnitureRules` (no hard-coded numbers); changing them changes output (test).
- [ ] 4-link class-3 junction in a settlement -> roundabout (island + ring + 4 yield signs); a T-junction and the same 4-link junction in open land -> none.
- [ ] Traffic lights only at class-2 ↔ class ≤ 3 crossings in settlements, one set per crossing; none elsewhere.
- [ ] Furniture parts do not overlap other ribbons or buildings; existing `bridge_sites` / `bridges` output on a river-bridge fixture is identical before and after.
- [ ] Determinism, `balanced` preset unchanged (test), maps without class data get none.
- [ ] Budget on `true` at Suwałki: planning < 20 ms per chunk, frame time within 0.3 ms of before, 60 FPS kept.
- [ ] Screenshots (Read) of a roundabout and a signalised crossing at camera distance 0.4 / 1.2 / 5, compared with the look reference (TASK-190); deviations stated.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. `tools/run.sh --scenario=suwalki_battle` on the `true` scale: find a town roundabout and a signalised crossing.
2. Default scale: roads look exactly as before.

## Player manual

docs/MANUAL.md "Roads and rivers": roundabouts and traffic lights on the true-size scale; purely visual.

## GDD

No rule changes – GDD untouched.

## Out of scope

- Overpasses and raised slip roads (TASK-255), real roundabouts from OSM, railway crossings, tunnels, traffic and vehicles.

## Implementation notes

_Filled in by the agent when done._
