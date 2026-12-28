extends TestCase
## Command points in battle setups and the AI (TASK-091); the rules are in test_command_points.

const Fixtures := preload("res://tests/fixtures.gd")


func test_from_setup_reads_command_points_and_default_is_unlimited() -> void:
	assert_eq(Scenario.suwalki_battle(3).command_points_per_turn, [0, 0] as Array[int])
	var setup := Scenario.suwalki_battle_setup(3)
	setup.conditions[1].command_points = 4
	var game := Scenario.from_setup(setup)
	assert_eq(game.command_points_per_turn, [0, 4] as Array[int])
	assert_eq(game.command_points, 0)


func test_from_setup_rejects_negative_command_points() -> void:
	var setup := Scenario.suwalki_battle_setup(3)
	setup.conditions[0].command_points = -1
	assert_true(Scenario.from_setup(setup) == null)


func test_ai_with_one_point_activates_its_best_unit_not_the_first_id() -> void:
	var game := Fixtures.battle(Fixtures.plains_grid(4), 2, 1)
	var target := game.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(0, 0)))
	# lower id, only moves
	var walker := game.add_unit(1, Fixtures.infantry(), Fixtures.at(Vector2i(4, 0)))
	# adjacent: attacks
	var striker := game.add_unit(1, Fixtures.infantry(), Fixtures.at(Vector2i(1, 0)))
	game.set_command_points_per_turn([0, 1] as Array[int])
	var play := GameSimulation.new(game)
	play.execute(EndTurnCommand.new())
	AiPlayer.new().take_turn(play)
	assert_true(striker.activated)
	assert_true(striker.has_attacked)
	assert_false(walker.activated)
	assert_eq(Fixtures.hex(walker.position), Vector2i(4, 0))
	assert_true(target.hp < 10)
	assert_eq(game.current_player, 0, "the AI still ends its turn")


func test_ai_prefers_a_kill_and_spends_no_more_than_it_has() -> void:
	var game := Fixtures.battle(Fixtures.plains_grid(4), 2, 1)
	var wounded := game.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(0, 0)))
	wounded.hp = 2
	# Armoured so that hitting it is worth less than the kill (TASK-131a: the AI picks its firing
	# position by target score, not by the nearest enemy).
	var healthy := game.add_unit(0, Fixtures.fighter(4, 200), Fixtures.at(Vector2i(0, 2)))
	# only scratches
	var first := game.add_unit(1, Fixtures.fighter(1, 2), Fixtures.at(Vector2i(0, 3)))
	# kills the wounded one
	var killer := game.add_unit(1, Fixtures.sure_fighter(10), Fixtures.at(Vector2i(1, 0)))
	game.set_command_points_per_turn([0, 1] as Array[int])
	var play := GameSimulation.new(game)
	play.execute(EndTurnCommand.new())
	AiPlayer.new().take_turn(play)
	assert_false(wounded.is_alive())
	assert_eq(healthy.hp, 10)
	assert_true(killer.activated)
	assert_false(first.activated)
