# TASK-207: Continuous tactical space (3/9): ranges in metres, line of sight by ray

- **Status**: done
- **Layers**: core, data
- **Depends on**: TASK-205
- **Sections**: ADR 0029 (decision 4); GDD "Combat" (find with `tools/doc.py gdd`)
- **Model**: sonnet
- **Topic**: Continuous tactical space
- **Tags**: continuous-space

## Goal

Ranges and sight as honest distances, so a unit's reach can be a smooth circle.

## Acceptance criteria (testable)

- [x] `UnitDefinition` ranges (weapon range, sight, minimum range, support ranges) get metre values next to the hex counts (`*_m`); a converter table (tile pitch of the tactical map) fills them; a test fails when a `.tres` has a hex range and no metre value. The hex fields stay until TASK-213.
- [x] `TacticalLineOfSight.visible(map, a, b, eye_a_m, target_m, smoke_zones)`: ray sampled over `height_at` and obstacle heights (forest / buildings from `cover_at`); same inputs as `LineOfSight` give the same answers at hex centres on the `Fixtures` maps (comparison test; differences only where documented).
- [x] Hit chance / damage tables take a **metre distance**: `AttackCommand.hit_on_at` and `CombatForecast` get metre overloads (the hex ones stay until TASK-208); at the converted distance of N hexes they give the numbers they gave for N hexes (test). *Deviation: the 2S19 Msta-S (21 600 / 24 700 m, not whole hexes) can differ beyond 86 hexes, see the notes.*
- [x] Smoke is a circle (centre, radius): a ray through it is blocked (test).

## Playtest (for the human)

None (core only).

## Player manual

none

## Out of scope

- Switching the commands to positions (TASK-208).

## Implementation notes

- **Converter**: `TacticalSpace.TILE_PITCH_M` (= `UnitDefinition.HEX_METRES` = 250 m, the centre-to-centre distance of two 250 m hexes on a default-scale `TacticalMap`) and `TacticalSpace.hexes_to_m(hexes) -> int`.
- **Ranges in metres**:
  - `UnitDefinition` weapon ranges were already metres since TASK-131a (`effective_range_m`, `max_range_m`, `min_range_m`; the hex counts are derived by `effective_hexes()` / `max_hexes()` / `min_hexes()`), so nothing was added there; a test checks that the metre test of a converted hex distance agrees with the hex test for every unit file (n = 0 … 199).
  - Support ranges = the order ranges: `OrderDefinition` gets `min_range_m`, `max_range_m`, `class_ranges_m` (class -> `Vector2i(min_m, max_m)`), `range_m_for(unit_class)` and the converter `fill_metres_from_hexes()`; `data/orders/smoke.tres` (250–500 m) and `blind_fire.tres` (250–500 m; MLRS / SP artillery 750–1500 m) hold its result. `test_metric_ranges` fails when an order `.tres` has a hex range and no (or a different) metre value.
  - New `OrderDefinition.radius_m` (smoke.tres: 125 m), the smoke cloud's circle.
- **`TacticalMap.ground_m_at(p)`** (metres: `LineOfSight.ground_m` per hex, blended between hex centres exactly like `TerrainSurface` – a lazily built copy of the grid with metre elevations under a plain `TerrainSurface`; equals `LineOfSight.ground_m` at every hex centre) and **`obstacle_m_at(p)`** (`los_obstacle_m` of forest / urban by the land-cover class at `p`, so a 16 m-raster wood blocks inside a plains hex).
- **`src/core/tactical_line_of_sight.gd` `TacticalLineOfSight`**: `visible(map, a, b, eye_a_m, target_m, smoke_zones: PackedVector3Array)` – ray from ground(a) + eye_a_m to ground(b) + target_m, sampled every `SAMPLE_STEP_M` = 16 m; a sample blocks when ground + obstacle is above the sight line; samples within `ENDPOINT_CLEAR_M` (144.34 m, the hex circumradius) of either end and off the map never block. `smoke_circles(map, smoke_hexes)` turns `GameState.smoke_hexes` into (x, y, radius) circles. A ray passing strictly inside a smoke circle is blocked at any height unless one end lies inside it (a unit in smoke sees and is seen, as the Smoke screen rule).
- **Metre overloads** (the hex versions stay until TASK-208): `AttackCommand.fire_problem_m(definition, distance_m, line_of_sight)`, `range_factor_m(definition, distance_m)`, `hit_on_at_m(state, striker, victim, distance_m, modifier)`; `CombatForecast.compute_at_m(state, attacker, defender, distance_m, line_of_sight)` and the new field `CombatForecast.distance_m` (also set by the hex versions). `compute_at` was split so both share `_fill_odds`.
- Decisions:
  - [DECISION] The metre falloff is continuous on the real metre ranges (falloff span and overshoot in whole centimetres through the same integer maths of `hit_faces` / `VehicleCombat.hit_on`), not floored to hexes. At `hexes_to_m(n)` it is identical to the hex version for every unit whose effective and maximum ranges are whole hexes (all shipped units except the 2S19 Msta-S, 21 600 / 24 700 m), and for every unit up to its effective range; the Msta-S differs only beyond 86 hexes (21.5 km), far outside any battle map. Range legality (`fire_problem_m`) agrees at every converted distance for every unit.
  - [DECISION] `compute_at_m` takes the distance and the line of sight from the caller (units have no metre positions until TASK-208); sight is mutual for the counter, as in `LineOfSight`. `CombatForecast.distance` is the metre distance rounded to hexes there.
  - [DECISION] The endpoint clearance is the hex circumradius (144.34 m) so that at hex centres the whole own hex is clear, as in `LineOfSight` (with 125 m, ~12 % of pairs on a flat test map differed only because a ray leaves its own wood through a corner). TASK-208 may want a smaller, unit-based clearance once units stand anywhere ([ASSUMPTION], a const like `LineOfSight.EYE_HEIGHT_M`).
  - [DECISION] Smoke radius 125 m (the inscribed circle of the 250 m hex the order targets today), as order data (`radius_m`).
  - [DECISION] No sight range is added: units have none (line of sight is unlimited in the GDD); the "support ranges" of the task are the order ranges. Other hex distances in the battle rules (Ambush reacts to a mover in an adjacent hex, `ContactSettings.defender_radius`, the operational `AirDefenceDefinition.radius_hexes` / `StrikeMeansDefinition.range_hexes`) are left to TASK-208 / TASK-214.
- **Documented differences from `LineOfSight` at hex centres** (tests in `tests/unit/test_tactical_line_of_sight.gd`):
  1. The ray can be blocked by a hex beside `Hex.line` that the straight path crosses (a corner the hex line steps around).
  2. On the six between-axis directions the straight line runs along hex edges and `Hex.line` breaks the tie to one side; the hex rule can then be blocked by a hex the ray only touches.
  3. Where the ground steps between hexes, a line hex can block the ray in its part nearer the lower end (the hex rule tests one sight height per hex); on authored maps the blended ground between centres differs from the per-hex values.
  4. Smoke circles cover the inscribed circle of the smoke hex: a ray clipping a smoke hex's corner is not blocked; one through a smoke circle beside the hex line is.
  - Measured agreement over every pair of hex centres (once, during development): flat map with 20 % forest / urban, radius 6, pairs up to 6 hexes: 4510 / 4662 (96.7 %, every difference is case 1 or 2); `Fixtures.mixed_map` up to 5 hexes: 3120 / 3316 (94 %; on flat-per-tile ground the ray sees past the hex rule only in case 2); imported `sample_map.tres`: 373 / 411 (91 %). The tests compare every third hex as a source (flat up to 5 hexes, fixtures up to 4) to stay fast, assert case 1 / 2 for every flat-map difference, case 2 for every "ray sees, hex doesn't" on mixed_map, and agreement ≥ 95 % (flat) / ≥ 90 % (fixture maps).
- Tests: `tests/unit/test_metric_ranges.gd` (5), `tests/unit/test_tactical_line_of_sight.gd` (18), `tests/unit/test_combat_metres.gd` (8: `hit_on_at_m` company and vehicle level for every shipped unit pair and a test fighter at sampled hex distances, `range_factor_m`, continuous falloff, `fire_problem_m` at n = 0 … 199, every forecast field at 1, 2, 3, 5, 8 hexes in both battle modes, forecast without line of sight).
- Open for later tasks: `TacticalLineOfSight` costs one `ground_m_at` + `obstacle_m_at` per 16 m (~190 samples for 3 km); the AI (TASK-209) may need caching or an early-out by bounding the height of the ground. No new event types.
- Verification before the review fixes (2026-12-23): `tools/check.sh --full`: 4635 tests, 5 failed, so the run is not green and the tree is not stamped. All five are wall-clock budgets in code this task does not touch (machine load ~5-6 from parallel sessions; not rerun alone): `test_building_field` (51.1 ms / 50), `test_building_mask` (7.1 ms / 1), `test_real_scale_suwalki` shrub masks (3117 ms), `test_water_ring_suwalki` (4106 ms), `test_water_terrain` theatre cut (1994 ms).

Review fixes (2026-12-23), each with a test:

1. Symmetry: `visible` always traces from the end with the lower (y, x) and swaps the heights with the ends. Before, float rounding on hex edges made a few flat-map pairs depend on the direction. All pairs up to 5 hexes were checked once; the kept test uses every third hex as a source.
2. Smoke: a circle blocks only when the ray passes more than 1 cm inside its rim, and an end counts as inside with the same tolerance. A ray along the edge of a smoke hex is tangent to its 125 m circle and now always passes, also between two smoke hexes sharing that edge.
3. Tests added: a sloped ray (30 m eye, 2 m target) over a 20 m wood near either end, in both directions and with the heights swapped; a belt one 16 m cell wide at 43 positions (pins `SAMPLE_STEP_M`); fixture agreement threshold raised to 90 %.
4. Range legality: `fire_problem_m` compares whole centimetres with 1 cm of slack, because real hex centres N hexes apart can be up to about 1 cm off N x 250 m. The same noise also cost a hit face where the integer maths rounds down (T-72B3 at 2000.008 m: 1 instead of 2), so `hit_on_at_m` takes the same slack off the overshoot. `range_factor_m` stays exact (display).
5. `TacticalMap.prime()` builds the metre surface (otherwise built by the first `ground_m_at`): call it once before querying from threads. The grid must not change afterwards.
