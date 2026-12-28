extends TestCase
## Vehicle-level combat (TASK-282): the forecast uses exactly the numbers the resolution draws
## with, and Ambush reactions / fire support follow the element shots and report the damage
## state.

const Fixtures := preload("res://tests/fixtures.gd")
const ABRAMS := preload("res://data/units/m1a2_sepv3.tres")
const T72 := preload("res://data/units/t72b3.tres")
const SQUAD := preload("res://data/units/pl_mech_infantry.tres")

var state: GameState
var sim: GameSimulation
var events: Array[Dictionary] = []


func before_each() -> void:
	_reset(1)


func _reset(seed_value: int) -> void:
	state = Fixtures.battle(Fixtures.plains_grid(7), 2, seed_value)
	state.vehicle_level = true
	sim = GameSimulation.new(state)
	events = []
	sim.event_emitted.connect(func(e: Dictionary) -> void: events.append(e))


func _add(player: int, definition: UnitDefinition, coord: Vector2i) -> Unit:
	var unit := state.add_unit(player, definition, Fixtures.at(coord))
	unit.hp = definition.element_hp
	return unit


func _rng_copy() -> RandomNumberGenerator:
	var copy := RandomNumberGenerator.new()
	copy.seed = state.rng.seed
	copy.state = state.rng.state
	return copy


func _replay_hits(rng: RandomNumberGenerator, shots: int, die: int, hit_on: int) -> int:
	var hits := 0
	for i in shots:
		if rng.randi_range(1, die) <= hit_on:
			hits += 1
	return hits


func _of_type(type: StringName) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for e in events:
		if e["type"] == type:
			result.append(e)
	return result


## Resolves an attack of a fresh pair on many seeds and checks that the forecast's shots, die,
## hit_on and counter_hit_on are exactly what the strike and the counter draw with.
func _check_forecast_matches_resolution(
	label: String,
	attacker_def: UnitDefinition,
	defender_def: UnitDefinition,
	target: Vector2i,
	attacker_hp: int = -1,
	ambush: bool = false
) -> void:
	for seed_value in range(1, 25):
		_reset(seed_value)
		var a := _add(0, attacker_def, Vector2i(0, 0))
		var d := _add(1, defender_def, target)
		if attacker_hp > 0:
			a.hp = attacker_hp
		d.ambush = ambush
		var f := CombatForecast.compute(state, a, d)
		var rng := _rng_copy()
		var hits := _replay_hits(rng, f.shots, f.die, f.hit_on)
		var left := maxi(0, d.hp - hits)
		var counter_shots := 0
		var counter_hits := 0
		if left > 0 and f.counter_possible:
			counter_shots = AttackCommand.shots_at(state, d, left)
			counter_hits = _replay_hits(
				rng, counter_shots, AttackCommand.die(state, d), f.counter_hit_on
			)
		assert_true(sim.execute(AttackCommand.new(a.id, d.id)), label)
		var attacks := _of_type(&"unit_attacked")
		assert_eq(attacks[0]["shots"], f.shots, label)
		assert_eq(attacks[0]["damage"], hits, "%s seed %d" % [label, seed_value])
		if counter_shots > 0:
			assert_eq(attacks[1]["shots"], counter_shots, label)
			assert_eq(attacks[1]["damage"], counter_hits, "%s seed %d" % [label, seed_value])
		else:
			assert_eq(attacks.size(), 1, label)
		assert_eq(state.rng.state, rng.state, "%s seed %d" % [label, seed_value])


func test_forecast_numbers_are_the_resolution_numbers() -> void:
	_check_forecast_matches_resolution("Abrams v T-72B3", ABRAMS, T72, Vector2i(1, 0))
	_check_forecast_matches_resolution("damaged Abrams", ABRAMS, T72, Vector2i(1, 0), 2)
	_check_forecast_matches_resolution(
		"Abrams v ambushing squad", ABRAMS, SQUAD, Vector2i(1, 0), -1, true
	)
	var falloff := Fixtures.fighter(7, 2, 10, 1)
	falloff.element_hp = 3
	Fixtures.set_range(falloff, 1, 3)
	_check_forecast_matches_resolution("range falloff", falloff, SQUAD, Vector2i(2, 0))


func test_forecast_of_a_one_shot_unit_is_exact() -> void:
	var a := _add(0, ABRAMS, Vector2i(0, 0))
	a.hp = 1
	var t := _add(1, T72, Vector2i(1, 0))
	var f := CombatForecast.compute(state, a, t)
	assert_eq(f.shots, 1)
	assert_eq(f.die, 100)
	assert_eq(f.hit_on, AttackCommand.hit_on(state, a, t))
	assert_true(absf(f.expected_damage - f.hit_on / 100.0) < 1e-9)
	assert_eq(f.counter_hit_on, AttackCommand.hit_on(state, t, a))


func test_ambush_reaction_fires_element_shots_and_reports_damage() -> void:
	var mover := _add(0, T72, Vector2i(0, 0))
	var ambusher := _add(1, SQUAD, Vector2i(3, 0))
	ambusher.ambush = true
	ambusher.hp = 2  # damaged: 1 shot
	var probe := _rng_copy()
	var hits := _replay_hits(probe, 1, 100, 19)
	assert_true(sim.execute(MoveUnitCommand.new(mover.id, Fixtures.at(Vector2i(2, 0)))))
	var hit := _of_type(&"unit_attacked")[0]
	assert_eq(hit["reaction"], true)
	assert_eq(hit["shots"], 1)
	assert_eq(hit["damage"], hits)
	assert_eq(hit["target_damaged"], VehicleCombat.is_damaged(mover))
	assert_eq(state.rng.state, probe.state, "one d100 draw, no counter")


func test_full_ambusher_draws_two_shots() -> void:
	var mover := _add(0, T72, Vector2i(0, 0))
	var ambusher := _add(1, SQUAD, Vector2i(3, 0))
	ambusher.ambush = true
	var probe := _rng_copy()
	var hits := _replay_hits(probe, 2, 100, 19)
	assert_true(sim.execute(MoveUnitCommand.new(mover.id, Fixtures.at(Vector2i(2, 0)))))
	var hit := _of_type(&"unit_attacked")[0]
	assert_eq(hit["shots"], 2)
	assert_eq(hit["damage"], hits)
	assert_true(hit.has("target_damaged"))
	assert_eq(state.rng.state, probe.state)


func test_fire_support_reports_the_damage_state() -> void:
	var t := _add(1, T72, Vector2i(1, 0))
	t.hp = 2
	state.fire_support_left[0] = 1
	assert_true(sim.execute(FireSupportCommand.new(0, t.id)))
	var used := _of_type(&"fire_support_used")[0]
	assert_eq(used["target_damaged"], VehicleCombat.is_damaged(t))


func test_flag_off_events_have_no_damage_state() -> void:
	state.vehicle_level = false
	var t := state.add_unit(1, T72, Fixtures.at(Vector2i(1, 0)))
	var a := state.add_unit(0, ABRAMS, Fixtures.at(Vector2i(0, 0)))
	state.fire_support_left[0] = 1
	assert_true(sim.execute(FireSupportCommand.new(0, t.id)))
	assert_true(sim.execute(AttackCommand.new(a.id, t.id)))
	assert_false(_of_type(&"fire_support_used")[0].has("target_damaged"))
	assert_false(_of_type(&"unit_attacked")[0].has("target_damaged"))


func test_damaged_ifv_starts_a_flagged_scenario_with_one_less_move() -> void:
	var ifv := UnitDefinition.new()
	ifv.element_hp = 2
	ifv.damaged_effect = UnitDefinition.EFFECT_MOVE_MINUS_1
	ifv.move_points = 4
	var unit := state.add_unit(0, ifv, Fixtures.at(Vector2i(0, 0)))
	unit.hp = 1
	assert_eq(VehicleCombat.move_points(state, unit), 3)
	BattleSetup.vehicle_level_default = true
	var game := Scenario.suwalki_battle(3)
	BattleSetup.vehicle_level_default = false
	for u: Unit in game.units.values():
		assert_eq(u.move_budget_left, Fixtures.budget(VehicleCombat.move_points(game, u)))
