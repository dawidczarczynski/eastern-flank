extends TestCase
## Losses per turn for the battle result screen (TASK-346f): their sums equal BattleResult.

const Fixtures := preload("res://tests/fixtures.gd")
const SEED := 12345


## Strength lost per player by the companies of `result`.
func _result_losses(result: BattleResult) -> Array[int]:
	var sums: Array[int] = [0, 0]
	for company in result.companies:
		sums[company.player] += company.losses()
	return sums


func _sum(values: PackedInt32Array) -> int:
	var total := 0
	for value in values:
		total += value
	return total


func _hurt(state: GameState, player: int, amount: int) -> void:
	var unit := state.units_of(player)[0]
	unit.hp = maxi(0, unit.hp - amount)


func _check_against_result(vehicle_level: bool) -> void:
	var setup := Scenario.suwalki_battle_setup(SEED)
	setup.vehicle_level = vehicle_level
	var sim := GameSimulation.new(Scenario.from_setup(setup))
	var losses := BattleLosses.follow(sim, setup)
	assert_eq(losses.turns(), 1)
	for turn in 3:
		for player in 2:
			_hurt(sim.state, 1 - player, 3 + turn)
			assert_true(sim.execute(EndTurnCommand.new()))
	# The unfinished turn counts.
	_hurt(sim.state, 0, 1000)
	losses.record(sim.state)
	var result := BattleResult.from_battle(setup, sim.state)
	var expected := _result_losses(result)
	assert_eq(losses.turns(), 4)
	for player in 2:
		assert_eq(losses.per_turn(player).size(), 4)
		assert_eq(_sum(losses.per_turn(player)), expected[player], "player %d" % player)
		assert_eq(losses.total(player), expected[player])
		assert_eq(losses.strength_start(player) - expected[player], losses.strength_left(player))
		for value in losses.per_turn(player):
			assert_true(value >= 0, "strength never rises")
	assert_true(losses.lost(0, 4) > 0)
	assert_true(losses.lost(1, 1) > 0)


func test_the_sums_equal_the_battle_result() -> void:
	_check_against_result(false)


func test_the_sums_equal_the_battle_result_at_vehicle_level() -> void:
	_check_against_result(true)


func test_a_battle_without_a_setup_counts_unit_hp_by_the_events() -> void:
	var state := Fixtures.battle(Fixtures.plains_grid(6), 2, 3)
	var tank := state.add_unit(0, Fixtures.generic_tank(), Vector2(0, 0))
	var enemy := state.add_unit(1, Fixtures.generic_tank(), Vector2(200, 0))
	var sim := GameSimulation.new(state)
	var losses := BattleLosses.follow(sim)
	var start: Array[int] = [tank.hp, enemy.hp]
	for i in 3:
		assert_true(sim.execute(AttackCommand.new(tank.id, enemy.id)))
		if state.is_over():
			break
		assert_true(sim.execute(EndTurnCommand.new()))
		if state.is_over():
			break
		assert_true(sim.execute(EndTurnCommand.new()))
	assert_true(losses.total(1) > 0)
	assert_eq(losses.total(0), start[0] - maxi(tank.hp, 0))
	assert_eq(losses.total(1), start[1] - maxi(enemy.hp, 0))
	assert_eq(losses.lost(1, 1), losses.per_turn(1)[0])
	assert_eq(losses.lost(1, 99), 0)
	assert_eq(losses.turns(), state.turn)


func test_a_company_that_fields_nothing_is_lost_in_the_first_turn() -> void:
	var setup := Scenario.suwalki_battle_setup(SEED)
	var state := Scenario.from_setup(setup)
	state.units.erase(1)
	var losses := BattleLosses.follow(GameSimulation.new(state), setup)
	var expected := _result_losses(BattleResult.from_battle(setup, state))
	assert_eq(losses.lost(0, 1), expected[0])
	assert_eq(losses.total(0), expected[0])
