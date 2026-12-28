# TASK-208: Continuous tactical space (4/9): core cutover – unit positions, move and attack commands, stepped execution

- **Status**: done
- **Layers**: core
- **Depends on**: TASK-205, TASK-206, TASK-207
- **Sections**: ADR 0029 (decisions 1, 5, 6); ARCHITECTURE "Flow of a single action", "Events"; GDD "Unit orders"
- **Model**: opus
- **Topic**: Continuous tactical space
- **Tags**: continuous-space

## Goal

The battle rules run on positions in metres: a unit stands anywhere, moves along a smooth track and its move can be interrupted. This is the cutover; the old tile commands are removed here.

## Acceptance criteria (testable)

- [x] `Unit.coord` -> `Unit.position` (snapped `Vector2`) + `facing`; `GameState.grid` -> `GameState.map: TacticalMap`; `unit_at` / `occupied()` -> circle queries (`units_near(p, r)`); footprint radius is a field of `UnitDefinition`.
- [x] `MoveUnitCommand(unit_id, target: Vector2)`: validated with `find_path` (`unreachable`, `blocked_destination`, `no_command_points` as before); the budget spent equals the path cost (test); command codec / `to_dict` carry the position in centimetres as integers.
- [x] Execution is stepped: the move is simulated in fixed steps (data: step length) and emits `unit_moved` with `path` (polyline) and `stopped_at`; a move **stops early** when an enemy enters sight or weapon range at a step (new event `move_interrupted`, added to the ARCHITECTURE event table; the remaining budget is kept) – tests for stop, no stop and tie order.
- [x] `AttackCommand`, `CombatForecast`, `BattleRules.capture`, `SmokeCommand`, `DigInCommand`, `BlindFireCommand`, `AmbushCommand` / `ScootCommand` (TASK-081c, if done by then – "adjacent" becomes a metre radius from data, Scoot's budget a path cost), `EndTurnCommand` use positions, metre distances, circular objective / smoke / cover areas (objective radius is data).
- [x] `ScenarioDefinition` / `BattleSetup` / formation placement place units at positions (a deployment area + spacing instead of tiles); `Scenario`, `Replay`, `MatchRecord` work with the new commands; **old replays are rejected with a clear reason** (version number in the replay).
- [x] Determinism: the same seed and the same command list give the same final state in two runs (test); no `GameState.rng` use is added or reordered unintentionally.
- [x] Tactical tests that used `Vector2i` are rewritten (not deleted); operational tests untouched; `tools/check.sh --full` green.

## Playtest (for the human)

None yet (the view still reads tiles until TASK-210); a headless match (`tools/simulate.sh 5`) finishes.

## Player manual

none (TASK-213 documents the player-facing change)

## Out of scope

- AI (TASK-209), the view (TASK-210 … 212).

## Implementation notes

**Built**

- `Unit.position` / `facing`, `GameState.map: TacticalMap` (+ `units_near`, `living_units`, `min_distance`, `obstacle_circles`, `objectives_at`, `has_line_of_sight(from, to)`); `grid`, `unit_at`, `occupied`, `smoke_hexes` are gone from `GameState`. `TacticalMap.nav()` builds the `NavGrid` on first use.
- `src/core/movement.gd` `Movement`: `route`, `stand_problem` / `can_stand`, `reachable`, `execute` (stepped), `partial_cost`; used by `MoveUnitCommand` and `ScootCommand`. Events: `unit_moved` (`path` in metres incl. `from`, `stopped_at`), new `move_interrupted`.
- `src/core/deployment.gd` `Deployment` (area + spacing), `Scenario.deployment_area`, `ContactMap.deploy`, `CompanyExpansion.deploy` on positions.
- `AttackCommand.fire_problem(state, def, from, to)` and `hit_on_at_m` / `range_factor_m` are the only versions; the hex ones are gone (their formulas live on in `test_combat_metres.gd` as the reference).
- Commands store targets in whole centimetres. `MatchRecord.VERSION` 3 and `CampaignRecord.VERSION` 2: older ones are rejected with the reason (hex tiles; a campaign gives the load error `old_version`).
- `src/core/hex_bridge.gd` `HexBridge`: the temporary tile <-> metre bridge of the view and part of the AI.

**New data** (all tunable)

- `data/battle/movement.tres` (`MovementRules`): `metres_per_move_point` 250, `step_m` 25, `stop_on_sight` true, `stop_on_fire` true, `company_spacing_m` 0, `element_spacing_m` 10.
- `UnitDefinition.company_footprint_radius_m`: 80 (homar_k, bm27_uragan, 2s19_msta_s, k9_thunder), 70 (tanks, IFV), 60 (infantry). `footprint_radius_m` (single vehicle / squad, 5-15 m, TASK-283) is the vehicle-level radius; `footprint_m(vehicle_level)` picks.
- `data/orders/ambush.tres` `radius_m` 260; `BattleObjectives.radius_m` 125; `ContactSettings` `deploy_spacing_m` 430, `defender_radius_m` 760, `objective_radius_m` 125; `ExpansionRules.deploy_spacing_m` 100.

**Decisions**

- [DECISION] `NavGrid` closes every cell a circle touches, which would trap a unit standing exactly at the minimum distance. The search gets the circles reduced by one cell diagonal (~11 m); where a unit may *stand* is checked with the full circles. While passing, a unit may come up to 11 m closer than it may stand.
- [DECISION] An interrupted unit that may not stand where the trigger happened halts at the next step where it may; triggers up to there are collected. If that is the target, the move is complete.
- [DECISION] Baseline of the triggers = everything seen / able to fire at the start or an earlier step, so an enemy lost and seen again in one move does not stop it a second time.
- [DECISION] `partial_cost` = ceil(full cost x walking cost of the walked part / of the whole path), between 1 and the full cost.
- [DECISION] Impassable ground or another unit's circle = `blocked_destination`; own position, off the map, no budget = `unreachable`.
- [DECISION] A second smoke screen on exactly the same point adds nothing. TAKE needs an own unit in the circle and no living enemy in it (a hex could hold only one unit); capturing is not blocked by an enemy in the circle.
- [DECISION] `TacticalMap` copies the river widths at creation, so the view's `RiverWidths.apply` cannot change the rules or replays.
- [DECISION] Scenario, contact and defender placement still sample candidate places at tile centres (battles start where they did); vehicle-level elements use a 100 m lattice around the company.
- [DECISION] `VictoryCondition.Kind.TAKE_HEXES` / `HOLD_HEXES` and the JSON kinds `take_hexes` / `hold_hexes` keep their names (rename in 213 if wanted).
- [DECISION] The view's "done" dimming counts less than one movement point as no movement left, because the bridge orders moves by tile.

**Tests**: new `test_stepped_move.gd` (stop, no stop, tie order, last step, budget, resume without a point, side by side, codes, snapshot flag, determinism), additions to `test_command_codec.gd`, `test_replay.gd`, `test_event_queue.gd`. Tactical tests place units with `Fixtures.at(tile)`. None deleted. Changed in meaning: `test_passing_by_does_not_trigger` (ambush) starts inside the ambusher's range, as coming into it now stops the mover; `test_homar_hidden_behind_a_forest_counts_as_out_of_reach` runs with the stop triggers off (it tests the choice of the place, the walk there is interrupted now); `test_flag_on_expands_the_default_battle` checks the minimum distance instead of one unit per hex; moves of exactly N tiles with N points end 20 m short (see below); the river test checks one crossing cost between two edges of the map. Regenerated because the rules changed: `tests/fixtures/replays/suwalki_battle_12345.json` and the golden marks of `test_damage_field.gd` that come from it.

**Known effects, for balancing**

- A path cost counts whole 8 m cells in eight directions, so a tile centre N tiles away usually costs up to ~8 % more than N points: through the tile bridge a unit with N points reaches about N - 1 tiles in a line. Free targets (210) reach ~92-100 % of N x 250 m. `metres_per_move_point` is the knob.
- Sight has no range limit, so about half of all moves in contact battles are interrupted. `stop_on_sight` / `stop_on_fire` are the knobs.
- Coming into an ambusher's weapon range stops the mover before it is inside the 260 m ambush radius (squads reach further than that), so an ambush needs the mover to go on; only an ambusher with a range of one tile strikes at the stop itself.

**For the follow-ups**

- 209 (AI): `AiPlayer` still thinks in tile centres (`HexBridge.reachable`), samples every 4th nav cell to approach and re-plans an interrupted move at most `MAX_REPLANS` times; it does not foresee interruptions. Its turns got slower, most of all in vehicle-level battles.
- 210 (movement view): `EventQueue.tile_steps` resamples a path to tile-long segments for the old walk animation (corners are cut); replace it with a constant speed. `move_interrupted` has no animation or notice yet. `HexBridge.unit_at` picks one unit per tile, so of several units on one tile (companies too: they may stand 120-160 m apart) only the one nearest the centre can be clicked or attacked by a click, even through its marker.
- 211 / 212 (overlays, HUD): reach, range, attack and smoke overlays still colour tiles; movement points are shown as whole numbers (`HexBridge.shown_moves`).
- 213: remove `HexBridge`, `LineOfSight.visible` on hexes and `TacticalLineOfSight.smoke_circles(map, hexes)` when unused; GDD and manual still speak of hexes in battle.

Review fixes (2026-12-28): (1) Blind fire checks the range to the struck unit's centre as well as to the aimed point, so aiming at the edge of a footprint does not extend the range (test). (2) A version 1 campaign gives its own load error and message instead of "damaged" (test). (3) The deployment spacing moved from a constant in `Scenario` to `movement.tres` (`deployment_spacing_m`). (4) The navigation grid is built behind the battle's loading screen.

Verification (orchestrator, 2026-12-28): `tools/check.sh --full` after the review fixes: 5275 tests, 4 failed, all wall-clock budgets in code this task does not touch (`test_building_field`, `test_building_mask`, `test_building_mass`, `test_railway_timing`); each file passes when run alone. The run before the fixes was green; `tools/simulate.sh 5` complete, 0 errors, 0 rejected commands (before the fixes). `tools/perf.sh --suite` not run: the look of the scene is unchanged by intent and the frame gate belongs to TASK-212, before the merge.
