# gdlint: disable=max-public-methods
extends TestCase
## Stepped moves (TASK-208, ADR 0029 decisions 5 and 6): a move stops when an enemy comes into sight
## or can fire at the mover, pays for the walked part and may be continued without another command
## point. Distances are exact metres on flat plains, where everybody sees everybody.

const Fixtures := preload("res://tests/fixtures.gd")
## One metre of plains in budget units.
const M := NavGrid.COST_PER_M

var state: GameState
var sim: GameSimulation
var mover: Unit
var events: Array[Dictionary] = []
var rejections: Array[String] = []
var _rules_backup: Array = []


func before_each() -> void:
	var rules := MovementRules.shipped()
	_rules_backup = [rules.stop_on_sight, rules.stop_on_fire]
	state = Fixtures.battle(Fixtures.plains_grid(8), 2, 1)
	mover = state.add_unit(0, _runner(), Vector2(-1000, 0))
	_restart()


func after_each() -> void:
	MovementRules.shipped().stop_on_sight = _rules_backup[0]
	MovementRules.shipped().stop_on_fire = _rules_backup[1]


func _restart() -> void:
	sim = GameSimulation.new(state)
	events = []
	rejections = []
	sim.event_emitted.connect(func(e: Dictionary) -> void: events.append(e))
	sim.command_rejected.connect(
		func(_c: Command, reason: String) -> void: rejections.append(reason)
	)


## Company with 6 movement points (1500 m).
func _runner() -> UnitDefinition:
	var definition := Fixtures.infantry()
	definition.move_points = 6
	definition.unit_class = &"infantry"
	return definition


## Enemy firing 500 m, at `p`.
func _gun(p: Vector2) -> Unit:
	return state.add_unit(1, Fixtures.fighter(4, 2, 10, 2), p)


func _move(target: Vector2) -> bool:
	return sim.execute(MoveUnitCommand.new(mover.id, target))


func _types() -> Array:
	return events.map(func(e: Dictionary) -> StringName: return e["type"])


# --- stop / no stop -----------------------------------------------------------------------------


func test_a_move_into_enemy_fire_stops_at_the_first_step_in_range() -> void:
	var gun := _gun(Vector2(0, 0))
	assert_true(_move(Vector2(-300, 0)))
	assert_eq(_types(), [&"unit_moved", &"move_interrupted"])
	assert_eq(mover.position, Vector2(-500, 0), "20 steps of 25 m: the first point within 500 m")
	assert_eq(
		events[0],
		{
			"type": &"unit_moved",
			"unit_id": mover.id,
			"from": Vector2(-1000, 0),
			"to": Vector2(-300, 0),
			"path": PackedVector2Array([Vector2(-1000, 0), Vector2(-500, 0)]),
			"stopped_at": Vector2(-500, 0),
		}
	)
	assert_eq(
		events[1],
		{
			"type": &"move_interrupted",
			"unit_id": mover.id,
			"at": Vector2(-500, 0),
			"target": Vector2(-300, 0),
			"reason": &"range",
			"enemy_ids": [gun.id] as Array[int],
			"budget_left": mover.move_budget_left,
		}
	)


func test_a_move_stops_when_an_enemy_comes_into_sight() -> void:
	for r in range(-8, 1):  # a wood north of the origin's row, the enemy behind it
		state.map.grid().set_terrain(Vector2i(0, r), Terrain.Type.FOREST)
	mover.position = Fixtures.at(Vector2i(-2, 0))
	var scout := state.add_unit(1, Fixtures.fighter(4, 2, 10, 1), Fixtures.at(Vector2i(3, -3)))
	assert_false(state.has_line_of_sight(scout.position, mover.position), "hidden at the start")
	var target := Fixtures.at(Vector2i(0, 2))
	assert_true(state.has_line_of_sight(scout.position, target))
	assert_true(_move(target))
	assert_eq(_types(), [&"unit_moved", &"move_interrupted"])
	assert_eq(events[1]["reason"], &"sight")
	assert_eq(events[1]["enemy_ids"], [scout.id] as Array[int])
	assert_true(state.has_line_of_sight(scout.position, mover.position))
	var path: PackedVector2Array = events[0]["path"]
	var before := mover.position.move_toward(path[-2], MovementRules.shipped().step_m)
	assert_false(state.has_line_of_sight(scout.position, before), "one step earlier it was hidden")


func test_enemies_in_sight_and_range_from_the_start_do_not_stop_a_move() -> void:
	_gun(Vector2(-1000, 400))
	assert_true(_move(Vector2(-600, 0)))
	assert_eq(_types(), [&"unit_moved"])
	assert_eq(mover.position, Vector2(-600, 0))
	assert_eq(events[0]["stopped_at"], events[0]["to"])
	assert_false(mover.move_interrupted)


func test_own_units_never_stop_a_move() -> void:
	state.add_unit(0, Fixtures.fighter(4, 2, 10, 2), Vector2(0, 0))
	assert_true(_move(Vector2(-300, 0)))
	assert_eq(_types(), [&"unit_moved"])


func test_each_trigger_can_be_switched_off_in_the_data() -> void:
	_gun(Vector2(0, 0))
	MovementRules.shipped().stop_on_fire = false
	assert_true(_move(Vector2(-300, 0)))
	assert_eq(_types(), [&"unit_moved"], "seen from the start and fire does not count")


func test_enemies_triggering_at_one_step_come_in_one_event_by_ascending_id() -> void:
	var first := _gun(Vector2(0, 300))
	var second := _gun(Vector2(0, -300))
	assert_true(_move(Vector2(-200, 0)))
	assert_eq(_types(), [&"unit_moved", &"move_interrupted"])
	assert_eq(mover.position, Vector2(-400, 0), "3-4-5 triangle")
	assert_eq(events[1]["enemy_ids"], [first.id, second.id] as Array[int])


func test_a_trigger_on_the_last_step_completes_the_move() -> void:
	_gun(Vector2(0, 0))
	assert_true(_move(Vector2(-500, 0)))
	assert_eq(_types(), [&"unit_moved"], "arrived: nothing left to interrupt")
	assert_eq(mover.position, Vector2(-500, 0))
	assert_false(mover.move_interrupted)


func test_an_interrupted_unit_halts_at_the_next_point_where_it_may_stand() -> void:
	_gun(Vector2(0, 0))
	# 119 m beside the first point in range: 1 m too close to stop there, far enough to pass.
	state.add_unit(0, _runner(), Vector2(-500, 119))
	assert_true(_move(Vector2(-300, 0)))
	assert_eq(events[1]["type"], &"move_interrupted")
	assert_eq(events[1]["reason"], &"range")
	assert_true(mover.position.distance_to(Vector2(-475, 0)) < 1.0, "%s" % mover.position)
	assert_eq(Movement.stand_problem(state, mover, mover.position), "")


# --- budget -------------------------------------------------------------------------------------


func test_a_complete_move_pays_the_path_cost() -> void:
	var cost: int = Movement.route(state, mover, Vector2(-600, 80), mover.move_budget_left)["cost"]
	assert_true(_move(Vector2(-600, 80)))
	assert_eq(mover.move_budget_left, Fixtures.budget(6) - cost)


func test_an_interrupted_move_pays_only_the_walked_part() -> void:
	_gun(Vector2(0, 0))
	assert_true(_move(Vector2(-300, 0)))
	var spent := Fixtures.budget(6) - mover.move_budget_left
	assert_true(absi(spent - 500 * M) < 5 * M, "500 of 700 m, up to a cell's rounding: %d" % spent)


func test_partial_cost_follows_the_ground_and_is_a_whole_number() -> void:
	state.map.grid().set_terrain(Vector2i(0, 0), Terrain.Type.FOREST)
	var nav := state.map.nav()
	var path := PackedVector2Array([Vector2(-500, 0), Vector2(0, 0)])
	var cost: int = nav.find_path(path[0], path[1], Fixtures.budget(6))["cost"]
	assert_true(cost > 500 * M, "the last part is forest")
	var half := PackedVector2Array([Vector2(-500, 0), Vector2(-250, 0)])
	var paid := Movement.partial_cost(nav, path, half, cost)
	assert_true(paid > 245 * M and paid < 260 * M, "only plains so far: %d" % paid)
	assert_eq(Movement.partial_cost(nav, path, path, cost), cost)
	var first := PackedVector2Array([Vector2(-500, 0), Vector2(-499.99, 0)])
	assert_true(Movement.partial_cost(nav, path, first, cost) >= 1, "never free")


# --- continuing ---------------------------------------------------------------------------------


func test_an_interrupted_move_is_continued_without_a_second_command_point() -> void:
	_gun(Vector2(0, 0))
	state.per_order_points = true  # every order costs a point, a second move too
	state.set_command_points_per_turn([2, 0])
	assert_true(_move(Vector2(-300, 0)))
	assert_eq(_types(), [&"unit_moved", &"move_interrupted", &"command_points_changed"])
	assert_eq(state.command_points, 1)
	assert_true(mover.move_interrupted)
	events.clear()
	assert_true(_move(Vector2(-400, 0)))
	assert_eq(_types(), [&"unit_moved"], "the gun is no news any more, and no point is spent")
	assert_eq(state.command_points, 1)
	assert_false(mover.move_interrupted)
	assert_true(_move(Vector2(-300, 0)))
	assert_eq(state.command_points, 0, "a complete move is over: the next one is a new order")


func test_an_interrupted_move_is_continued_with_no_point_left() -> void:
	_gun(Vector2(0, 0))
	state.per_order_points = true
	state.set_command_points_per_turn([1, 0])
	assert_true(_move(Vector2(-300, 0)))
	assert_eq(state.command_points, 0)
	assert_true(_move(Vector2(-400, 0)))
	assert_false(_move(Vector2(-300, 0)))
	assert_eq(rejections, ["no_command_points"] as Array[String])


func test_another_order_and_a_new_turn_end_the_interrupted_move() -> void:
	_gun(Vector2(0, 0))
	assert_true(_move(Vector2(-300, 0)))
	assert_true(sim.execute(DigInCommand.new(mover.id)))
	assert_false(mover.move_interrupted)
	mover.move_interrupted = true
	sim.execute(EndTurnCommand.new())
	sim.execute(EndTurnCommand.new())
	assert_false(mover.move_interrupted)


func test_the_snapshot_has_the_flag_only_while_a_move_is_interrupted() -> void:
	_gun(Vector2(0, 0))
	assert_false((state.snapshot()["units"][0] as Dictionary).has("move_interrupted"))
	assert_true(_move(Vector2(-300, 0)))
	assert_eq(state.snapshot()["units"][0]["move_interrupted"], true)
	assert_eq(state.snapshot()["units"][0]["position"], [-50000, 0])
	assert_true(_move(Vector2(-400, 0)))
	assert_false((state.snapshot()["units"][0] as Dictionary).has("move_interrupted"))


func test_an_interrupted_scoot_is_over() -> void:
	var gun := _gun(Vector2(0, 0))
	mover.definition.unit_class = &"mlrs"
	mover.position = Vector2(-600, 0)
	mover.has_attacked = true
	mover.end_movement()
	assert_true(sim.execute(ScootCommand.new(mover.id, Vector2(-300, 0))))
	assert_eq(_types(), [&"unit_order_issued", &"unit_moved", &"move_interrupted"])
	assert_eq(events[2]["enemy_ids"], [gun.id] as Array[int])
	assert_eq(mover.position, Vector2(-500, 0))
	assert_eq(mover.move_budget_left, 0)
	assert_false(mover.move_interrupted)
	assert_true(mover.scoot_used)


func test_orders_end_after_the_interruption_event() -> void:
	_gun(Vector2(0, 0))
	mover.dug = true
	state.set_command_points_per_turn([1, 0])
	assert_true(_move(Vector2(-300, 0)))
	assert_eq(
		_types(),
		[&"unit_moved", &"move_interrupted", &"unit_order_cleared", &"command_points_changed"]
	)


# --- standing room ------------------------------------------------------------------------------


func test_two_units_stand_side_by_side_and_part_again() -> void:
	for vehicle_level: bool in [false, true]:
		before_each()
		state.vehicle_level = vehicle_level
		var other := state.add_unit(0, _runner(), Vector2(0, 0))
		var gap := float(state.min_distance(mover, other))
		assert_true(_move(Vector2(-gap, 0)), "touching footprints")
		assert_eq(mover.position, Vector2(-gap, 0))
		assert_false(_move(Vector2(1 - gap, 0)), "a metre closer")
		assert_eq(rejections, ["blocked_destination"] as Array[String])
		assert_true(_move(Vector2(-gap - 30, 0)), "away again")
		assert_true(_move(Vector2(-gap, 0)))
		assert_true(_move(Vector2(-gap, 200)), "along the neighbour")
		assert_true(sim.execute(MoveUnitCommand.new(other.id, Vector2(0, 200 - gap))))


func test_company_footprints_are_larger_than_single_vehicles() -> void:
	var other := state.add_unit(0, _runner(), Vector2(0, 0))
	var company := state.min_distance(mover, other)
	assert_eq(company, state.radius_of(mover) + state.radius_of(other))
	state.vehicle_level = true
	assert_true(state.min_distance(mover, other) < company)


func test_rejection_codes_name_the_destination_first() -> void:
	state.add_unit(1, _runner(), Vector2(1000, 0))
	state.map.grid().set_terrain(Fixtures.hex(Vector2(-1000, 433)), Terrain.Type.WATER)
	assert_false(_move(Vector2(1000, 50)), "on an enemy and out of reach")
	assert_false(_move(Vector2(-1125, 433)), "water")
	assert_false(_move(mover.position))
	assert_false(_move(Vector2(1500, 300)), "too far")
	assert_false(_move(Vector2(99999, 0)), "off the map")
	assert_eq(
		rejections,
		(
			[
				"blocked_destination",
				"blocked_destination",
				"unreachable",
				"unreachable",
				"unreachable"
			]
			as Array[String]
		)
	)


func test_the_unit_faces_the_way_it_walked() -> void:
	assert_true(_move(Vector2(-600, 0)))
	assert_true(absf(mover.facing - PI / 2.0) < 0.001, "east is a bearing of 90 degrees")


func test_shipped_movement_rules_are_valid() -> void:
	assert_eq(MovementRules.shipped().problem(), "")
	assert_eq(MovementRules.shipped().budget_of(4), 1000 * M)


# --- determinism --------------------------------------------------------------------------------


func test_same_seed_and_commands_give_the_same_snapshot() -> void:
	var results: Array[Dictionary] = []
	for i in 2:
		before_each()
		var gun := _gun(Vector2(0, 0))
		assert_true(_move(Vector2(-300, 70)))
		assert_true(mover.move_interrupted)
		assert_true(_move(Vector2(-260, 70)))
		mover.definition = Fixtures.fighter(4, 2, 10, 2)
		assert_true(sim.execute(AttackCommand.new(mover.id, gun.id)))
		sim.execute(EndTurnCommand.new())
		assert_true(sim.execute(AttackCommand.new(gun.id, mover.id)))
		results.append(state.snapshot())
	assert_eq(results[0], results[1])
