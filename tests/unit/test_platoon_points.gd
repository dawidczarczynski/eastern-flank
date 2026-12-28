extends TestCase
## TASK-288 (GDD "Command points per platoon"): with the vehicle-level flag every order costs one
## command point, N is scaled per side by platoons / companies, group cost = distinct platoons.

const Fixtures := preload("res://tests/fixtures.gd")

var state: GameState
var sim: GameSimulation
var rejections: Array[String] = []
var events: Array[Dictionary] = []
var a1: Unit
var a2: Unit
var b1: Unit
var c1: Unit
var enemy: Unit


func after_each() -> void:
	BattleSetup.vehicle_level_default = false


## Player 0: tanks a1, a2 in platoon p1, b1 in p2, c1 in p3; enemy next to a1.
func before_each() -> void:
	rejections.clear()
	events.clear()
	state = Fixtures.battle(Fixtures.plains_grid(6), 2, 1)
	a1 = state.add_unit(0, Fixtures.fighter(4, 2, 10), Fixtures.at(Vector2i(0, 0)))
	a2 = state.add_unit(0, Fixtures.fighter(4, 2, 10), Fixtures.at(Vector2i(0, 2)))
	b1 = state.add_unit(0, Fixtures.fighter(4, 2, 10), Fixtures.at(Vector2i(0, -2)))
	c1 = state.add_unit(0, Fixtures.fighter(4, 2, 10), Fixtures.at(Vector2i(-2, 0)))
	a1.platoon = "k/p1"
	a2.platoon = "k/p1"
	b1.platoon = "k/p2"
	c1.platoon = "k/p3"
	enemy = state.add_unit(1, Fixtures.fighter(4, 2, 30), Fixtures.at(Vector2i(1, 0)))
	state.per_order_points = true
	sim = GameSimulation.new(state)
	sim.command_rejected.connect(
		func(_c: Command, reason: String) -> void: rejections.append(reason)
	)
	sim.event_emitted.connect(func(e: Dictionary) -> void: events.append(e))


func _limit(points: int) -> void:
	state.set_command_points_per_turn([points, points] as Array[int])


func test_every_order_costs_a_point_example() -> void:
	_limit(3)
	assert_true(sim.execute(MoveUnitCommand.new(a1.id, Fixtures.at(Vector2i(0, 1)))))
	assert_eq(state.command_points, 2)
	assert_true(sim.execute(AttackCommand.new(a1.id, enemy.id)))
	assert_eq(state.command_points, 1)
	assert_true(sim.execute(MoveUnitCommand.new(a2.id, Fixtures.at(Vector2i(0, 3)))))
	assert_eq(state.command_points, 0)
	var before := state.snapshot()
	assert_false(sim.execute(MoveUnitCommand.new(b1.id, Fixtures.at(Vector2i(0, -3)))))
	assert_false(sim.execute(MoveUnitCommand.new(a1.id, Fixtures.at(Vector2i(0, 0)))))
	assert_eq(rejections, ["no_command_points", "no_command_points"] as Array[String])
	assert_eq(state.snapshot(), before)


func test_flag_off_keeps_one_point_per_unit() -> void:
	state.per_order_points = false
	_limit(2)
	assert_true(sim.execute(MoveUnitCommand.new(a1.id, Fixtures.at(Vector2i(0, 1)))))
	assert_true(sim.execute(AttackCommand.new(a1.id, enemy.id)))
	assert_eq(state.command_points, 1)


func test_command_points_changed_per_order() -> void:
	_limit(3)
	sim.execute(MoveUnitCommand.new(a1.id, Fixtures.at(Vector2i(0, 1))))
	sim.execute(AttackCommand.new(a1.id, enemy.id))
	var remaining: Array[int] = []
	for e in events:
		if e["type"] == &"command_points_changed":
			remaining.append(e["remaining"])
	assert_eq(remaining, [2, 1] as Array[int])


func test_platoon_cost_counts_distinct_platoons() -> void:
	_limit(5)
	assert_eq(state.platoon_cost([a1.id, b1.id, c1.id]), 3)
	assert_eq(state.platoon_cost([a1.id, a2.id]), 1)
	sim.execute(MoveUnitCommand.new(a1.id, Fixtures.at(Vector2i(0, 1))))
	assert_eq(state.platoon_cost([a1.id, a2.id]), 1, "earlier orders give no discount")


func test_unit_without_platoon_is_its_own_platoon() -> void:
	a1.platoon = ""
	a2.platoon = ""
	assert_eq(state.platoon_cost([a1.id, a2.id]), 2)
	assert_eq(state.platoon_cost([a1.id, a1.id]), 1)


func test_group_with_too_few_points_is_rejected_atomically() -> void:
	_limit(2)
	assert_eq(state.group_problem([a1.id, b1.id, c1.id]), "no_command_points")
	assert_eq(state.command_points, 2)
	assert_eq(state.group_problem([a1.id, b1.id]), "")
	var spent := state.spend_group([a1.id, b1.id])
	assert_eq(state.command_points, 0)
	assert_eq(spent.size(), 1)
	assert_eq(spent[0]["remaining"], 0)
	assert_false(sim.execute(MoveUnitCommand.new(a1.id, Fixtures.at(Vector2i(0, 1)))))
	assert_eq(rejections, ["no_command_points"] as Array[String])


func test_group_problem_unlimited_is_empty() -> void:
	assert_eq(state.group_problem([a1.id, b1.id, c1.id]), "")


func test_scaled_points_rounds_half_up() -> void:
	assert_eq(PlatoonPoints.scaled(2, 7, 4), 4)
	assert_eq(PlatoonPoints.scaled(2, 6, 6), 2)
	assert_eq(PlatoonPoints.scaled(0, 7, 4), 0, "unlimited stays unlimited")
	assert_eq(PlatoonPoints.scaled(1, 1, 4), 1, "never below 1 while limited")


func test_scenario_scales_n_with_the_flag_only() -> void:
	var setup := Scenario.suwalki_battle_setup(3)
	setup.conditions[0].command_points = 2
	setup.conditions[1].command_points = 2
	var off := Scenario.from_setup(setup)
	assert_eq(off.command_points_per_turn, [2, 2] as Array[int])
	assert_false(off.per_order_points)
	setup.vehicle_level = true
	var game := Scenario.from_setup(setup)
	assert_true(game.per_order_points)
	var elements := CompanyExpansion.fieldable(CompanyExpansion.plan(setup).elements)
	var expected: Array[int] = []
	for player in 2:
		var keys := {}
		var companies := 0
		for c in setup.companies:
			if c.player == player:
				companies += 1
		for el in elements:
			if el.player == player:
				keys[el.platoon] = true
		expected.append(PlatoonPoints.scaled(2, keys.size(), companies))
	assert_eq(game.command_points_per_turn, expected)
	assert_true(expected[0] > 2, "Poland has more platoons than companies")


func test_ai_never_issues_an_order_it_cannot_pay() -> void:
	_limit(3)
	sim.execute(EndTurnCommand.new())
	var ai_rejections := 0
	sim.command_rejected.connect(func(_c: Command, _r: String) -> void: ai_rejections += 1)
	for round_no in 6:
		AiPlayer.new().take_turn(sim)
		sim.execute(EndTurnCommand.new())
		if state.is_over():
			break
	assert_eq(ai_rejections, 0)


func test_ai_vehicle_battle_with_n_has_no_rejected_commands() -> void:
	var setup := Scenario.suwalki_battle_setup(5)
	setup.vehicle_level = true
	setup.conditions[0].command_points = 2
	setup.conditions[1].command_points = 2
	var game := Scenario.from_setup(setup)
	var play := GameSimulation.new(game)
	var count := [0]
	play.command_rejected.connect(func(_c: Command, _r: String) -> void: count[0] += 1)
	for i in 6:
		if game.is_over():
			break
		AiPlayer.new().take_turn(play)
	assert_eq(count[0], 0)
	assert_true(game.turn > 1)
