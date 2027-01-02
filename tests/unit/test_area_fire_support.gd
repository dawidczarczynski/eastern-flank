extends TestCase
## The area salvo of fire support in vehicle-level battles (TASK-297): who stands inside, the
## draws, the events, the forecast against the GDD's calibration, and how the AI calls it.

const Fixtures := preload("res://tests/fixtures.gd")
const ABRAMS := preload("res://data/units/m1a2_sepv3.tres")
const T72 := preload("res://data/units/t72b3.tres")
const SQUAD := preload("res://data/units/pl_mech_infantry.tres")
const ROSOMAK := preload("res://data/units/rosomak.tres")
const URAGAN := preload("res://data/units/bm27_uragan.tres")

var state: GameState
var sim: GameSimulation
var events: Array[Dictionary] = []


func before_each() -> void:
	_reset(1)


func _reset(seed_value: int) -> void:
	state = Fixtures.battle(Fixtures.plains_grid(7), 2, seed_value)
	state.vehicle_level = true
	state.fire_support_left[0] = 2
	sim = GameSimulation.new(state)
	events = []
	sim.event_emitted.connect(func(e: Dictionary) -> void: events.append(e))


## A unit `east` metres east of the middle of the map.
func _add(player: int, definition: UnitDefinition, east := 0.0, south := 0.0) -> Unit:
	var at := Fixtures.at(Vector2i(0, 0)) + Vector2(east, south)
	var unit := state.add_unit(player, definition, at)
	unit.hp = definition.element_hp
	return unit


func _of_type(type: StringName) -> Array[Dictionary]:
	return events.filter(func(e: Dictionary) -> bool: return e["type"] == type)


func _ids(units: Array[Unit]) -> Array:
	return units.map(func(unit: Unit) -> int: return unit.id)


func test_the_circle_takes_the_centres_within_the_radius_of_both_sides() -> void:
	var own := _add(0, ABRAMS, -60.0)
	var target := _add(1, T72)
	var inside := _add(1, T72, 99.9)
	var outside := _add(1, T72, 0.0, 100.1)
	var dead := _add(1, T72, 30.0)
	dead.hp = 0
	assert_eq(_ids(FireSupportCommand.units_hit(state, 0, target)), [own.id, target.id, inside.id])
	state.fire_support_type[0] = BattleConditionsRules.MLRS
	assert_eq(
		_ids(FireSupportCommand.units_hit(state, 0, target)),
		[own.id, target.id, inside.id, outside.id],
		"150 m for rockets"
	)


func test_every_unit_inside_draws_its_two_shots_in_id_order_also_when_one_dies() -> void:
	for seed_value in 12:
		_reset(seed_value)
		var units: Array[Unit] = [_add(1, URAGAN, 40.0), _add(0, ABRAMS, 20.0), _add(1, T72)]
		_add(1, T72, 2000.0)
		units[0].hp = 1
		var rng := RandomNumberGenerator.new()
		rng.seed = state.rng.seed
		rng.state = state.rng.state
		var expected := {}
		for unit in units:
			var hits := 0
			for i in 2:
				if rng.randi_range(1, 100) <= FireSupportCommand.hit_on(state, unit):
					hits += 1
			expected[unit.id] = maxi(0, unit.hp - hits)
		assert_true(sim.execute(FireSupportCommand.new(0, units[2].id)))
		for unit in units:
			assert_eq(unit.hp, expected[unit.id], "seed %d" % seed_value)
		assert_eq(state.rng.state, rng.state, "no other draw")


func test_one_event_for_the_mission_and_one_for_each_other_unit() -> void:
	var near := _add(1, URAGAN, 50.0)
	var target := _add(1, T72)
	_add(1, T72, 2000.0)
	for i in 40:
		near.hp = 1
		target.hp = 3
		events.clear()
		state.fire_support_left[0] = 1
		state.fire_support_used_turn[0] = false
		assert_true(sim.execute(FireSupportCommand.new(0, target.id)))
		var used := _of_type(&"fire_support_used")
		assert_eq(used.size(), 1)
		assert_eq([used[0]["target_id"], used[0]["target_hp"]], [target.id, target.hp])
		var hit := _of_type(&"fire_support_hit")
		assert_eq(hit.size(), 1)
		assert_eq([hit[0]["unit_id"], hit[0]["hp"]], [near.id, near.hp])
		assert_eq(hit[0]["damaged"], VehicleCombat.is_damaged(near))
		if not near.is_alive():
			assert_eq(events[2], {"type": &"unit_died", "unit_id": near.id})
			return
	assert_true(false, "the launcher never died in 40 salvos")


func test_a_lone_target_far_from_others_is_the_only_one_hit() -> void:
	var target := _add(1, T72)
	_add(0, ABRAMS, 300.0)
	sim.execute(FireSupportCommand.new(0, target.id))
	assert_eq(_of_type(&"fire_support_hit").size(), 0)


func test_the_forecast_agrees_with_the_calibration_of_the_gdd() -> void:
	var tanks: Array[Unit] = [_add(1, T72), _add(1, T72, 50.0), _add(1, T72, -50.0)]
	var losses := FireSupportCommand.expected_losses(state, 0, tanks[0])
	_near(_sum(losses), 1.14, 0.001)
	_near(_sum(losses) / 3.0 / 6.0, 0.063, 0.001, "share of a company of 6")
	_reset(1)
	var share := 0.0
	var first: Unit = null
	for i in 3:
		var squad := _add(1, SQUAD, 30.0 * i - 30.0, 0.0)
		first = squad if first == null else first
		_add(1, ROSOMAK, 30.0 * i - 30.0, 20.0)
	losses = FireSupportCommand.expected_losses(state, 0, first)
	assert_eq(losses.size(), 6)
	for id: int in losses:
		var unit := state.get_unit(id)
		var weight := 2.0 if unit.definition == SQUAD else 1.0
		share += weight * losses[id] / unit.definition.element_hp / 15.0
	_near(share, 0.12, 0.001, "mechanised platoon")
	_reset(1)
	var launcher := _add(1, URAGAN)
	_add(1, URAGAN, 60.0)
	losses = FireSupportCommand.expected_losses(state, 0, launcher)
	_near(_sum(losses) / 2.0 / 4.0, 0.275, 0.001)


func test_the_forecast_never_takes_more_than_a_unit_has() -> void:
	var target := _add(1, URAGAN)
	target.hp = 1
	# 1 - 0.45 x 0.45
	_near(FireSupportCommand.expected_losses(state, 0, target)[target.id], 0.7975, 0.0001)


func _near(value: float, expected: float, slack: float, message := "") -> void:
	assert_true(absf(value - expected) <= slack, "%s: %f, not %f" % [message, value, expected])


func _sum(losses: Dictionary) -> float:
	var total := 0.0
	for id: int in losses:
		total += losses[id]
	return total


func test_the_type_of_the_side_survives_json_and_reaches_the_state() -> void:
	var setup := Fixtures.auto_case("mirror", 3)
	assert_false(setup.conditions[0].to_dict().has("fire_support_type"), "the default is not said")
	setup.conditions[1].fire_support_type = BattleConditionsRules.MLRS
	var text := JSON.stringify(setup.conditions[1].to_dict())
	var back := BattleSetup.Conditions.from_dict(JSON.parse_string(text))
	assert_eq(back.fire_support_type, BattleConditionsRules.MLRS)
	var broken: Dictionary = JSON.parse_string(text)
	broken["fire_support_type"] = "magic"
	assert_eq(BattleSetup.Conditions.from_dict(broken), null)
	var built := Scenario.from_setup(setup)
	assert_eq(
		built.fire_support_type,
		[BattleConditionsRules.TUBE, BattleConditionsRules.MLRS] as Array[StringName]
	)
	assert_eq(built.snapshot()["fire_support_type"], ["tube", "mlrs"])


func test_a_salvo_replays_from_the_history() -> void:
	var states: Array[Dictionary] = []
	var history: Array = []
	for round_number in 2:
		_reset(5)
		var target := _add(1, T72)
		_add(1, URAGAN, 60.0)
		_add(0, ABRAMS, -70.0)
		if round_number == 0:
			sim.execute(FireSupportCommand.new(0, target.id))
			sim.execute(EndTurnCommand.new())
			history = sim.history.map(func(c: Command) -> Dictionary: return c.to_dict())
		else:
			for command: Dictionary in history:
				assert_true(sim.execute(CommandCodec.from_dict(command)))
		states.append(state.snapshot())
	assert_eq(states[0], states[1])


# --- the AI -----------------------------------------------------------------------------------


func test_the_ai_aims_where_the_enemy_loses_most() -> void:
	_add(0, ABRAMS, -2000.0)
	_add(1, T72, 1500.0)
	var first := _add(1, T72)
	_add(1, T72, 80.0)
	_add(1, T72, -80.0)
	AiPlayer.new().take_turn(sim)
	var order: FireSupportCommand = sim.history[0]
	assert_eq(order.target_id, first.id, "the one in the middle has all three inside")
	assert_eq(state.fire_support_left[0], 1)


func test_the_ai_spares_its_own_units() -> void:
	var ai := AiPlayer.new()
	var target := _add(1, T72)
	_add(0, ABRAMS, 50.0)
	assert_true(ai.support_score(state, 0, target) < 0.0, "0.38 - 2 x 0.38")
	ai.take_turn(sim)
	assert_false(sim.history.any(func(c: Command) -> bool: return c is FireSupportCommand))


func test_the_ai_of_a_company_battle_calls_none() -> void:
	state.vehicle_level = false
	_add(0, ABRAMS, -2000.0)
	_add(1, T72)
	AiPlayer.new().take_turn(sim)
	assert_false(sim.history.any(func(c: Command) -> bool: return c is FireSupportCommand))
