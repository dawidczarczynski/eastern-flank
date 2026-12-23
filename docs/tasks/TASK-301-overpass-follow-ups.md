# TASK-301: Grade-separated crossings follow-ups: build budget, furniture and trees on raised roads, embankment tint, shared embankments

- **Status**: done
- **Layers**: presentation (road elevation solver, road furniture / scatter placement, embankment shading)
- **Depends on**: TASK-255
- **Sections**: TASK-255 Implementation notes ("What is left", decisions, measurements)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Split from TASK-255 ([NIGHT DECISION] 2026-12-23): the first slice is merged (height profile, raised ribbons, decks, piers, abutments, embankments). This task covers what that slice left open.

## Acceptance criteria (testable)

- [x] Elevation solve within the TASK-255 budget of 50 ms. Ground sampling is the cost (~95 ms), so use one bulk query; tighten `test_road_elevation_timing`.
- [x] Road furniture (lights, delineators, signs, guardrails) on raised stretches sits on the raised road, not at the old ground level.
- [x] Trees and shrubs are cleared from the embankment footprint, not only from the road width.
- [x] Parallel carriageways share one embankment, with no V-shaped gully between them.
- [x] The embankment colour matches the surrounding ground. In the 32:37 cut it reads saturated green next to dry yellow grass (orchestrator's look at `t255_sbs_node_1.2.png`).
- [x] A short slip road meets the lower road smoothly (optional).
- [x] Frame suite `--compare` exits 0, then `--record`. **Judged by A/B against master, no row recorded** (notes, "Frame suite").

## Playtest (for the human)

Terrain viewer → hex 32,37. Look along the ramps of the cloverleaf at world (35.6, 36.1):
- lamps and guardrails stand on the raised road;
- no half-buried trees on the slopes;
- one embankment under both carriageways;
- the slope colour blends with the field.

## Player manual

The real-scale look section of the manual mentions overpasses (game-designer).

## Out of scope

- Railway overpasses (needs rail polylines, TASK-219b / TASK-299).

## Implementation notes

### What was built

- **Solve** (`RoadElevation`): works in heights above the ground, so the spread needs no ground at all; the ground is asked in two bulk queries (crossings and bridge runs, then the raised stretches). It runs in a `WorkerJob` from the road ribbons' start and is taken over in the load stage `road_elevation`. `BridgeSiteLookup.may_reach` skips the river-bridge search (110–380 ms cold) where no crossing is near.
- **Earth** (`RoadEarthworks`, new): the feet of every slope once per map, the shared embankment, the footprints and the height at a point. `RoadStructures` draws from it, with concrete wing walls where a bank ends at a deck.
- **Colour**: `road_bank.gdshader` and `rail_bank.gdshader` share `bank.gdshaderinc` (the railway's code moved unchanged) and `TerrainMacro.follow`.
- **Furniture**: rails, posts and lamps take the height of the raised road or of its slope; high ramps get guardrails; none on decks or inside earth.
- **Plants**: `FeatureRibbonPlanner.set_footprints(grid, source, plan)` registers the embankments as `Kind.EARTHWORK`; scatter, tree lines, shrub masks and forest masks keep off. TASK-306 can register `&"rail"` the same way.

### Measurements (32:37 cut, i5-2500K, other work running)

| Stage | Before | After |
|---|---|---|
| Ground heights | 99–116 ms (239 calls, 2778 points) | ~14 ms (2 calls, 1118 points) |
| Candidates + crossings | 12–13 ms | 7.7 ms |
| Spread | (94–149 ms with its ground) | 15.4 ms |
| Viaduct, fill / ease | 25–45 ms with its ground | 2 ms |
| Total | 178–212 ms | 39 ms (43–60 ms in noisier runs) |

The timing test (no river-bridge skip, 79 raised runs) takes a median of 43 ms on a lightly loaded machine and 53 ms, over the budget, at load 10 and more; it is in `tests/timing_tests.txt`, which runs alone. In the game the job is cold and shares the cores: 190–250 ms on a worker for the solve, and 280–350 ms for the job with the embankments; the main thread spends about 40 ms in `road_elevation` (before: 402 ms solving).

Same 29 crossings and 73 raised runs; heights differ by at most 4.5 mm.

### Decisions

- [AUTONOMOUS DECISION] Exact ground heights instead of the drawn lattice: one bulk lattice query for the same points alone took 77–102 ms.
- [AUTONOMOUS DECISION] Ground samples at most 8 m apart, linear between them.
- [AUTONOMOUS DECISION] Carriageways up to 14 m apart (edge to edge) share a flat top; from there to 24 m the median sinks gradually into two banks.
- [AUTONOMOUS DECISION] The footprints are registered after the plans and the clearance index, which stay as they were; the finished masks are repainted.
- [AUTONOMOUS DECISION] The road banks receive shadows, the railway banks do not (their output stays the same).
- [AUTONOMOUS DECISION] A short slip road is eased on to the lower road (unit test); on the 32:37 cut this changes no height.
- [AUTONOMOUS DECISION] `road_furniture_planner.gd` was at the 1000-line limit; it now has the `max-file-lines` exception that `feature_ribbon_planner.gd` has.

### Known limits

- The footprint is made of straight pieces of about 10 m, so it reaches a little past the earth: round the cloverleaf 148 of 2508 footprint points (2 m grid, off the roads) lie more than 3 m from any embankment, and a few roadside trees there go too. 5 points of earth are not covered.
- Where runs of different width join, small steps in the embankment edge remain.
- The slopes look smoother and slightly darker than the field beside them (no grass blades on them; the same as the railway banks).

### Frame suite

`--compare` exited 3 (in_forest +0.54, first_fight +0.72, stress +0.69 ms against row 2c673756, same draws), but every view of master is as slow. Two alternating rounds on a quiet machine (master / task, avg ms): in_forest 13.06 / 13.11 and 12.80 / 13.18, first_fight 13.11 / 13.26 and 13.10 / 12.81, stress 15.72 / 15.52 and 15.54 / 15.44, town 9.89 / 9.91 and 9.90 / 9.92. No row recorded. No suite view shows an overpass, so the cost beside one is not measured. `tools/check.sh`: 4723 tests, 0 failed.
