extends TestCase
## Orders to several units at once (TASK-289, GDD "Vehicle-level battle units" -> Control): a move
## that keeps their layout and an attack of all that can, paid per platoon.

const Fixtures := preload("res://tests/fixtures.gd")

var state: GameState
var sim: GameSimulation
var tanks: Array[Unit] = []
var enemy: Unit
var events: Array[Dictionary] = []
var rejections: Array[String] = []


## Three tanks of platoon p1 and one of p2 in a loose group; the enemy far in the east.
func before_each() -> void:
	_start(Fixtures.plains_grid(12))


func _start(grid: HexGrid) -> void:
	state = Fixtures.battle(grid, 2, 1)
	tanks = []
	events = []
	rejections = []
	for i in 4:
		tanks.append(
			state.add_unit(
				0, Fixtures.fighter(4, 2, 10, 2), Vector2(-1500 - 250 * (i % 2), 250 * i)
			)
		)
		tanks[i].platoon = "k/p1" if i < 3 else "k/p2"
	enemy = state.add_unit(1, Fixtures.fighter(4, 2, 200, 1), Vector2(2200, 0))
	_begin()


func _begin() -> void:
	state.per_order_points = true
	sim = GameSimulation.new(state)
	sim.event_emitted.connect(func(e: Dictionary) -> void: events.append(e))
	sim.command_rejected.connect(
		func(_c: Command, reason: String) -> void: rejections.append(reason)
	)


func _ids(units: Array[Unit]) -> Array[int]:
	var ids: Array[int] = []
	for unit in units:
		ids.append(unit.id)
	return ids


func _middle(units: Array[Unit]) -> Vector2:
	var sum := Vector2.ZERO
	for unit in units:
		sum += unit.position
	return sum / units.size()


func _events_of(type: StringName) -> Array[Dictionary]:
	return events.filter(func(e: Dictionary) -> bool: return e["type"] == type)


func _limit(points: int) -> void:
	state.set_command_points_per_turn([points, points] as Array[int])


func test_move_keeps_the_layout() -> void:
	var before: Array[Vector2] = []
	for tank in tanks:
		before.append(tank.position)
	var shift := Vector2(400, 60)
	assert_true(sim.execute(MoveGroupCommand.new(_ids(tanks), _middle(tanks) + shift)))
	for i in tanks.size():
		assert_true(tanks[i].position.distance_to(before[i] + shift) < 0.05, "tank %d" % i)
	assert_eq(_events_of(&"unit_moved").size(), 4)


func test_the_plan_is_what_happens() -> void:
	var target := _middle(tanks) + Vector2(900, 100)
	var before := state.snapshot()
	var plan := GroupMovePlan.make(state, _ids(tanks), target)
	assert_eq(state.snapshot(), before, "planning changes nothing")
	assert_eq(plan.problem, "")
	sim.execute(MoveGroupCommand.new(_ids(tanks), target))
	for step in plan.steps:
		assert_eq(step.unit.position, step.place)


func test_too_far_stops_on_the_way() -> void:
	var start := tanks[0].position
	var ids: Array[int] = [tanks[0].id]
	var plan := GroupMovePlan.make(state, ids, start + Vector2(2500, 0))
	assert_true(plan.steps[0].short)
	sim.execute(MoveGroupCommand.new(ids, start + Vector2(2500, 0)))
	var gone := tanks[0].position.x - start.x
	assert_true(gone > 650.0 and gone <= 760.0, "3 points are 750 m, went %f" % gone)
	assert_true(absf(tanks[0].position.y - start.y) < 60.0)


func test_taken_place_takes_the_nearest_free_one() -> void:
	var other := state.add_unit(0, Fixtures.fighter(4, 2), tanks[0].position + Vector2(500, 0))
	var ids: Array[int] = [tanks[0].id]
	assert_true(sim.execute(MoveGroupCommand.new(ids, other.position + Vector2(-20, 0))))
	var gap := tanks[0].position.distance_to(other.position)
	assert_true(gap >= state.min_distance(tanks[0], other) - 0.05, "%f" % gap)
	assert_true(gap < state.min_distance(tanks[0], other) + 120.0, "%f" % gap)


func test_column_moves_on_into_its_own_places() -> void:
	# each one's new place is where the one ahead still stands
	for i in 4:
		tanks[i].position = Vector2(-1500 + 250 * i, 0)
	var target := _middle(tanks) + Vector2(250, 0)
	assert_true(sim.execute(MoveGroupCommand.new(_ids(tanks), target)))
	for i in 4:
		assert_true(
			tanks[i].position.distance_to(Vector2(-1250 + 250 * i, 0)) < 0.05, "tank %d" % i
		)


func test_water_is_refused_and_a_lake_edge_is_not() -> void:
	var grid := Fixtures.plains_grid(12)
	for q in range(-2, 3):
		for r in range(-2, 3):
			grid.set_terrain(Vector2i(q, r), Terrain.Type.WATER)
	_start(grid)
	for i in 4:
		tanks[i].position = Vector2(-1300, 250 * i - 400)
		tanks[i].move_budget_left = Fixtures.budget(8)
	assert_false(sim.execute(MoveGroupCommand.new(_ids(tanks), Vector2.ZERO)))
	assert_eq(rejections, ["blocked_destination"] as Array[String])
	assert_true(sim.execute(MoveGroupCommand.new(_ids(tanks), Vector2(-700, 0))))
	for tank in tanks:
		assert_true(state.map.passable_at(tank.position))


func test_units_without_movement_stay_and_do_not_shift_the_layout() -> void:
	tanks[1].end_movement()
	var stays := tanks[1].position
	var movers: Array[Unit] = [tanks[0], tanks[2]]
	var target := _middle(movers) + Vector2(300, 0)
	assert_true(sim.execute(MoveGroupCommand.new(_ids([tanks[0], tanks[1], tanks[2]]), target)))
	assert_eq(tanks[1].position, stays)
	assert_true(_middle(movers).distance_to(target) < 0.05)


func test_rejections() -> void:
	var at := tanks[0].position + Vector2(300, 0)
	var none: Array[int] = []
	assert_eq(MoveGroupCommand.new(none, at).validate(state), "empty_selection")
	assert_eq(AttackGroupCommand.new(none, enemy.id).validate(state), "empty_selection")
	assert_eq(MoveGroupCommand.new([99] as Array[int], at).validate(state), "unit_not_found")
	assert_eq(
		MoveGroupCommand.new([tanks[0].id, enemy.id] as Array[int], at).validate(state),
		"not_your_unit"
	)
	assert_eq(AttackGroupCommand.new(_ids(tanks), 99).validate(state), "unit_not_found")
	assert_eq(AttackGroupCommand.new(_ids(tanks), tanks[0].id).validate(state), "not_an_enemy")
	assert_eq(AttackGroupCommand.new(_ids(tanks), enemy.id).validate(state), "out_of_range")
	for tank in tanks:
		tank.end_movement()
	assert_eq(MoveGroupCommand.new(_ids(tanks), at).validate(state), "unreachable")


func test_cost_is_one_point_per_platoon() -> void:
	_limit(3)
	enemy.position = tanks[0].position + Vector2(700, 0)
	assert_true(sim.execute(MoveGroupCommand.new(_ids(tanks), _middle(tanks) + Vector2(60, 0))))
	assert_eq(state.command_points, 1)
	assert_eq(_events_of(&"command_points_changed").size(), 1)
	var before := state.snapshot()
	assert_false(sim.execute(AttackGroupCommand.new(_ids(tanks), enemy.id)))
	assert_eq(rejections, ["no_command_points"] as Array[String])
	assert_eq(state.snapshot(), before, "nothing happens, no rng drawn")


func test_an_interrupted_move_goes_on_without_a_point() -> void:
	_limit(1)
	for tank in tanks:
		tank.move_interrupted = true
	assert_true(sim.execute(MoveGroupCommand.new(_ids(tanks), _middle(tanks) + Vector2(60, 0))))
	assert_eq(state.command_points, 1)


func test_attack_of_all_that_can() -> void:
	enemy.position = tanks[0].position + Vector2(450, 0)
	tanks[2].position = Vector2(-2600, 900)
	tanks[1].has_attacked = true
	tanks[3].position = tanks[0].position + Vector2(0, 150)
	assert_true(sim.execute(AttackGroupCommand.new([4, 3, 2, 1] as Array[int], enemy.id)))
	var fired: Array[int] = []
	for e in _events_of(&"unit_attacked"):
		if not e["counter"]:
			fired.append(e["attacker_id"])
	assert_eq(fired, [tanks[0].id, tanks[3].id] as Array[int])
	var report := _events_of(&"group_attacked")[0]
	assert_eq(report["attacker_ids"], fired)
	assert_eq(report["target_id"], enemy.id)
	assert_eq(report["skipped"], {tanks[1].id: "already_attacked", tanks[2].id: "out_of_range"})
	assert_false(tanks[2].has_attacked)
	assert_true(tanks[2].move_budget_left > 0, "who did not fire may still move")


func test_same_rolls_as_single_attacks() -> void:
	enemy.position = tanks[0].position + Vector2(450, 0)
	tanks[3].position = tanks[0].position + Vector2(0, 150)
	var twin_ids: Array[int] = [tanks[0].id, tanks[3].id]
	sim.execute(AttackGroupCommand.new(twin_ids, enemy.id))
	var group := state.snapshot()
	before_each()
	enemy.position = tanks[0].position + Vector2(450, 0)
	tanks[3].position = tanks[0].position + Vector2(0, 150)
	for id in twin_ids:
		sim.execute(AttackCommand.new(id, enemy.id))
	assert_eq(state.snapshot(), group)


func test_a_dead_target_is_not_fired_at_again() -> void:
	enemy.position = tanks[0].position + Vector2(450, 0)
	enemy.hp = 1
	state.add_unit(1, Fixtures.fighter(4, 2), Vector2(2200, 400))
	tanks[0].definition = Fixtures.sure_fighter(10, 2, 2)
	tanks[3].position = tanks[0].position + Vector2(0, 150)
	sim.execute(AttackGroupCommand.new([tanks[0].id, tanks[3].id] as Array[int], enemy.id))
	assert_false(tanks[3].has_attacked)
	assert_eq(_events_of(&"group_attacked")[0]["skipped"], {tanks[3].id: "target_destroyed"})


func test_record_and_replay() -> void:
	enemy.position = tanks[0].position + Vector2(900, 0)
	var start := state.snapshot()
	sim.execute(MoveGroupCommand.new(_ids(tanks), _middle(tanks) + Vector2(480, 0)))
	sim.execute(AttackGroupCommand.new(_ids(tanks), enemy.id))
	assert_eq(sim.history.size(), 2, "%s" % [rejections])
	var text := JSON.stringify(sim.history.map(func(c: Command) -> Dictionary: return c.to_dict()))
	var final := state.snapshot()
	before_each()
	enemy.position = tanks[0].position + Vector2(900, 0)
	assert_eq(state.snapshot(), start)
	for d: Dictionary in JSON.parse_string(text):
		assert_true(sim.execute(CommandCodec.from_dict(d)))
	assert_eq(state.snapshot(), final)


func test_codec_refuses_malformed() -> void:
	for d: Dictionary in [
		{"type": "move_group", "unit_ids": 3, "target": [0, 0]},
		{"type": "move_group", "unit_ids": [1, "2"], "target": [0, 0]},
		{"type": "move_group", "unit_ids": [1]},
		{"type": "attack_group", "unit_ids": [1]},
		{"type": "attack_group", "unit_ids": [1.5], "target_id": 2},
	]:
		assert_true(CommandCodec.from_dict(d) == null, "%s" % d)
