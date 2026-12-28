extends TestCase
## AI use of unit orders (TASK-081c, GDD "Unit orders" / "AI use"): Dig in and Ambush on held
## objective hexes, Scoot of rocket artillery that fired from inside an enemy's range.

const Fixtures := preload("res://tests/fixtures.gd")

var sim: GameSimulation
var state: GameState
var issued: Array[Dictionary] = []


func before_each() -> void:
	issued = []
	state = Fixtures.battle(Fixtures.plains_grid(6), 2, 1)
	sim = GameSimulation.new(state)
	sim.event_emitted.connect(
		func(e: Dictionary) -> void:
			if e["type"] == &"unit_order_issued":
				issued.append(e)
	)


func _typed(definition: UnitDefinition, unit_class: StringName) -> UnitDefinition:
	definition.unit_class = unit_class
	return definition


## The AI (player 0) holds the objective hex (0, 0).
func _hold_objective() -> void:
	var hexes: Array[Vector2i] = [Vector2i(0, 0)]
	state.set_objectives(
		Fixtures.objectives(
			0, hexes, [0], [Fixtures.condition(VictoryCondition.Kind.HOLD_HEXES, 0, hexes)]
		)
	)


func _inf(coord: Vector2i, owner := 0) -> Unit:
	return state.add_unit(
		owner, _typed(Fixtures.fighter(4, 2, 10, 1), &"infantry"), Fixtures.at(coord)
	)


func _orders() -> Array:
	return issued.map(func(e: Dictionary) -> StringName: return e["order"])


func test_infantry_on_a_held_objective_digs_in() -> void:
	_hold_objective()
	var unit := _inf(Vector2i(0, 0))
	_inf(Vector2i(6, -6), 1)
	var rng_before := state.rng.state
	AiPlayer.new().take_turn(sim)
	assert_true(unit.dug)
	assert_false(unit.ambush)
	assert_eq(_orders(), [&"dig_in"])
	assert_eq(state.rng.state, rng_before, "orders consume no rng")


func test_tank_on_a_held_objective_digs_in_but_never_ambushes() -> void:
	_hold_objective()
	var tank := state.add_unit(
		0, _typed(Fixtures.generic_tank(), &"tank"), Fixtures.at(Vector2i(0, 0))
	)
	_inf(Vector2i(6, -6), 1)
	AiPlayer.new().take_turn(sim)
	assert_true(tank.dug)
	sim.execute(EndTurnCommand.new())
	issued = []
	AiPlayer.new().take_turn(sim)
	assert_eq(_orders(), [])


func test_dug_infantry_on_a_held_objective_ambushes() -> void:
	_hold_objective()
	var unit := _inf(Vector2i(0, 0))
	unit.dug = true
	_inf(Vector2i(6, -6), 1)
	AiPlayer.new().take_turn(sim)
	assert_true(unit.ambush)
	assert_true(unit.dug)
	assert_eq(_orders(), [&"ambush"])


func test_unit_that_attacked_gives_no_order() -> void:
	_hold_objective()
	var unit := _inf(Vector2i(0, 0))
	var foe := _inf(Vector2i(1, 0), 1)
	AiPlayer.new().take_turn(sim)
	assert_true(foe.hp < 10)
	assert_false(unit.dug)
	assert_eq(_orders(), [])


func test_no_order_off_objectives_or_on_an_enemy_objective() -> void:
	var hexes: Array[Vector2i] = [Vector2i(0, 0)]
	state.set_objectives(
		Fixtures.objectives(
			0, hexes, [1], [Fixtures.condition(VictoryCondition.Kind.TAKE_HEXES, 1, hexes)]
		)
	)
	var off := _inf(Vector2i(0, 3))
	_inf(Vector2i(6, -6), 1)
	off.move_budget_left = 0
	off.definition.move_points = 0
	AiPlayer.new().take_turn(sim)
	assert_false(off.dug)
	assert_eq(_orders(), [])


## Rocket artillery that cannot move this turn (so it fires from where it stands), range 3-8.
func _mlrs(coord: Vector2i) -> Unit:
	var definition := _typed(Fixtures.fighter(6, 1, 6), &"mlrs")
	Fixtures.set_range(definition, 8, 8, 3, UnitDefinition.FIRE_INDIRECT)
	definition.move_points = 0
	return state.add_unit(0, definition, Fixtures.at(coord))


func test_mlrs_inside_an_enemy_range_scoots_as_far_away_as_it_gets() -> void:
	var gun := _mlrs(Vector2i(0, 0))
	var foe := state.add_unit(1, Fixtures.fighter(2, 1, 10, 4), Fixtures.at(Vector2i(4, 0)))
	AiPlayer.new().take_turn(sim)
	assert_true(foe.hp < 10)
	assert_eq(_orders(), [&"scoot"])
	# 500 m of Scoot budget: nearly all of it is spent straight away from the enemy, 1000 m off.
	var apart := gun.position.distance_to(foe.position)
	assert_true(apart > 1450.0 and apart <= 1500.0, "%.1f m" % apart)
	assert_true(gun.scoot_used)


func test_mlrs_outside_enemy_range_does_not_scoot() -> void:
	var gun := _mlrs(Vector2i(0, 0))
	var foe := state.add_unit(1, Fixtures.fighter(2, 1, 10, 1), Fixtures.at(Vector2i(4, 0)))
	AiPlayer.new().take_turn(sim)
	assert_true(foe.hp < 10)
	assert_eq(Fixtures.hex(gun.position), Vector2i(0, 0))
	assert_eq(_orders(), [])
