extends TestCase
## Vehicle-level combat (TASK-282, GDD "Single-unit rules", "Damage states", "Worked matchups"):
## with GameState.vehicle_level a unit fires its element shots, each hitting on
## randi_range(1, 100) <= hit_on (hit table by margin x range factor), 1 HP per hit, and gets
## weaker when damaged (HP <= element HP / 2).

const Fixtures := preload("res://tests/fixtures.gd")
const ABRAMS := preload("res://data/units/m1a2_sepv3.tres")
const T72 := preload("res://data/units/t72b3.tres")
const SQUAD := preload("res://data/units/pl_mech_infantry.tres")
const HOMAR := preload("res://data/units/homar_k.tres")
const URAGAN := preload("res://data/units/bm27_uragan.tres")
const EPS := 0.01

var state: GameState
var sim: GameSimulation
var events: Array[Dictionary] = []


func before_each() -> void:
	_reset(1)


func after_each() -> void:
	BattleSetup.vehicle_level_default = false


func _reset(seed_value: int) -> void:
	state = Fixtures.battle(Fixtures.plains_grid(7), 2, seed_value)
	state.vehicle_level = true
	sim = GameSimulation.new(state)
	events = []
	sim.event_emitted.connect(func(e: Dictionary) -> void: events.append(e))


## A vehicle-level unit at full element HP.
func _add(player: int, definition: UnitDefinition, coord: Vector2i) -> Unit:
	var unit := state.add_unit(player, definition, Fixtures.at(coord))
	unit.hp = definition.element_hp
	return unit


## A Rosomak-like IFV (GDD "Single-unit stats"): HP 2, move 4, A5 D2, 1500 / 3000 m, damaged
## move -1.
func _ifv() -> UnitDefinition:
	var d := UnitDefinition.new()
	d.id = &"test_ifv"
	d.unit_class = &"ifv"
	d.max_hp = 5
	d.element_hp = 2
	d.element_shots = 2
	d.damaged_effect = UnitDefinition.EFFECT_MOVE_MINUS_1
	d.move_points = 4
	d.attack = 5
	d.defense = 2
	Fixtures.set_range(d, 6, 12)
	return d


func _rng_copy() -> RandomNumberGenerator:
	var copy := RandomNumberGenerator.new()
	copy.seed = state.rng.seed
	copy.state = state.rng.state
	return copy


func _replay_hits(rng: RandomNumberGenerator, shots: int, hit_on: int) -> int:
	var hits := 0
	for i in shots:
		if rng.randi_range(1, 100) <= hit_on:
			hits += 1
	return hits


func _attacks() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for e in events:
		if e["type"] == &"unit_attacked":
			result.append(e)
	return result


func _near(actual: float, expected: float, label: String) -> void:
	assert_true(
		absf(actual - expected) <= EPS, "%s: %.4f, expected %.4f" % [label, actual, expected]
	)


# --- hit table ------------------------------------------------------------------------------


func test_hit_table_is_data() -> void:
	var table := HitTable.shipped()
	assert_eq(table.chances, PackedInt32Array([19, 20, 40, 55, 75, 85]))
	assert_eq(table.problem(), "")
	assert_eq(table.chance(-4), 19)
	assert_eq(table.chance(0), 19)
	assert_eq(table.chance(1), 20)
	assert_eq(table.chance(3), 55)
	assert_eq(table.chance(5), 85)
	assert_eq(table.chance(9), 85)


func test_hit_on_is_the_table_value_within_effective_range() -> void:
	var a := _add(0, ABRAMS, Vector2i(0, 0))
	var t := _add(1, T72, Vector2i(1, 0))
	assert_eq(AttackCommand.hit_on(state, a, t), 55)
	assert_eq(AttackCommand.die(state, a), 100)
	assert_eq(AttackCommand.hit_on(state, t, a), 40)


func test_hit_on_scales_with_range_factor_rounded_half_up() -> void:
	var shooter := Fixtures.fighter(7, 2, 10, 1)
	shooter.element_hp = 3
	Fixtures.set_range(shooter, 1, 3)
	var a := _add(0, shooter, Vector2i(0, 0))
	var t := _add(1, T72, Vector2i(2, 0))
	# margin 3 -> 55 %; distance 2: factor 0.75 -> 41.25 -> 41.
	assert_eq(AttackCommand.hit_on(state, a, t), 41)
	t.position = Fixtures.at(Vector2i(3, 0))
	# distance 3 (maximum): factor 0.5 -> 27.5 -> 28.
	assert_eq(AttackCommand.hit_on(state, a, t), 28)


# --- shots and damage states ------------------------------------------------------------------


func test_damaged_at_half_element_hp_halves_the_shots() -> void:
	var a := _add(0, ABRAMS, Vector2i(0, 0))
	var t := _add(1, T72, Vector2i(1, 0))
	var h := _add(1, HOMAR, Vector2i(2, 0))
	a.hp = 3
	assert_false(VehicleCombat.is_damaged(a))
	a.hp = 2
	assert_true(VehicleCombat.is_damaged(a))
	t.hp = 2
	assert_false(VehicleCombat.is_damaged(t))
	t.hp = 1
	assert_true(VehicleCombat.is_damaged(t))
	h.hp = 1
	assert_true(VehicleCombat.is_damaged(h))
	# Shots: element shots, halved when damaged.
	var s := _add(0, SQUAD, Vector2i(0, 1))
	a.hp = 4
	t.hp = 3
	assert_eq(AttackCommand.shots_at(state, a, a.hp), 2)
	assert_eq(AttackCommand.shots_at(state, a, 3), 2)
	assert_eq(AttackCommand.shots_at(state, a, 2), 1)
	assert_eq(AttackCommand.shots_at(state, s, 2), 1)
	assert_eq(AttackCommand.shots_at(state, t, 2), 2)
	assert_eq(AttackCommand.shots_at(state, t, 1), 1)


func test_damaged_ifv_keeps_two_shots_and_loses_one_move() -> void:
	var full := _add(1, _ifv(), Vector2i(2, 2))
	var ifv := _add(1, _ifv(), Vector2i(1, 0))
	ifv.hp = 1
	assert_eq(AttackCommand.shots_at(state, ifv, 1), 2)
	assert_eq(VehicleCombat.move_points(state, ifv), 3)
	sim.execute(EndTurnCommand.new())
	assert_eq(ifv.move_budget_left, Fixtures.budget(3))
	assert_eq(full.move_budget_left, Fixtures.budget(4), "a full IFV keeps its move")
	var slow := _ifv()
	slow.move_points = 1
	var crawler := _add(1, slow, Vector2i(3, 0))
	crawler.hp = 1
	assert_eq(VehicleCombat.move_points(state, crawler), 1, "move never below 1")


# --- determinism ----------------------------------------------------------------------------


func test_attacker_draws_exactly_its_shots_also_after_the_target_died() -> void:
	var a := _add(0, ABRAMS, Vector2i(0, 0))
	var h := _add(1, HOMAR, Vector2i(1, 0))
	h.hp = 1
	# Every shot of a sure hitter kills on the first draw; the second is still drawn.
	var rng := _rng_copy()
	var hits := _replay_hits(rng, 2, AttackCommand.hit_on(state, a, h))
	assert_true(sim.execute(AttackCommand.new(a.id, h.id)))
	var attack := _attacks()[0]
	assert_eq(attack["shots"], 2)
	assert_eq(attack["damage"], hits)
	assert_eq(
		state.rng.state, rng.state, "exactly 2 draws, no counter from a dead / out of range target"
	)


func test_counter_draws_the_defenders_current_shots_after_the_hit() -> void:
	for seed_value in range(1, 30):
		_reset(seed_value)
		var a := _add(0, ABRAMS, Vector2i(0, 0))
		var t := _add(1, T72, Vector2i(1, 0))
		var rng := _rng_copy()
		var hits := _replay_hits(rng, 2, 55)
		var left := maxi(0, 3 - hits)
		var counter_shots := 1 if left == 1 else 2
		var counter_hits := _replay_hits(rng, counter_shots, 40) if left > 0 else 0
		assert_true(sim.execute(AttackCommand.new(a.id, t.id)))
		var attacks := _attacks()
		assert_eq(attacks[0]["damage"], hits)
		if left > 0:
			assert_eq(attacks[1]["shots"], counter_shots, "seed %d" % seed_value)
			assert_eq(attacks[1]["damage"], counter_hits, "seed %d" % seed_value)
		assert_eq(state.rng.state, rng.state, "seed %d" % seed_value)


func test_unit_attacked_reports_the_damaged_state() -> void:
	var a := _add(0, ABRAMS, Vector2i(0, 0))
	var t := _add(1, T72, Vector2i(1, 0))
	t.hp = 1
	state.map.grid().set_terrain(Vector2i(1, 0), Terrain.Type.PLAINS)
	sim.execute(AttackCommand.new(a.id, t.id))
	var attack := _attacks()[0]
	assert_eq(attack["target_damaged"], VehicleCombat.is_damaged(t))


func test_flagged_battle_replays_to_the_same_snapshot() -> void:
	BattleSetup.vehicle_level_default = true
	var game := Scenario.suwalki_battle(7)
	assert_true(game.vehicle_level, "Scenario.from_setup sets the combat flag")
	var play := GameSimulation.new(game)
	var attacked := [0]
	play.event_emitted.connect(
		func(e: Dictionary) -> void:
			if e["type"] == &"unit_attacked":
				attacked[0] += 1
	)
	for i in 16:
		if game.is_over():
			break
		AiPlayer.new().take_turn(play)
	assert_true(attacked[0] > 0, "the AI fought")
	var record := MatchRecord.from_json(MatchRecord.from_simulation(play, 7).to_json())
	var result := Replay.run(record)
	assert_eq(result["ok"], true)
	var replayed: GameSimulation = result["simulation"]
	assert_eq(replayed.state.snapshot(), game.snapshot())


# --- forecast: GDD worked matchups ----------------------------------------------------------


func test_forecast_abrams_on_t72() -> void:
	var f := CombatForecast.compute(
		state, _add(0, ABRAMS, Vector2i(0, 0)), _add(1, T72, Vector2i(1, 0))
	)
	assert_eq(f.shots, 2)
	assert_eq(f.die, 100)
	_near(f.expected_damage, 1.10, "hits")
	_near(f.kill_chance, 0.0, "destroy")
	_near(f.counter_expected, 0.68, "counter")


func test_forecast_t72_on_abrams() -> void:
	var f := CombatForecast.compute(
		state, _add(0, T72, Vector2i(0, 0)), _add(1, ABRAMS, Vector2i(1, 0))
	)
	_near(f.expected_damage, 0.80, "hits")
	_near(f.kill_chance, 0.0, "destroy")
	_near(f.counter_expected, 1.01, "counter")


func test_forecast_squad_on_t72() -> void:
	var f := CombatForecast.compute(
		state, _add(0, SQUAD, Vector2i(0, 0)), _add(1, T72, Vector2i(1, 0))
	)
	_near(f.expected_damage, 0.38, "hits")
	_near(f.counter_expected, 1.08, "counter")


func test_forecast_abrams_on_squad() -> void:
	var f := CombatForecast.compute(
		state, _add(0, ABRAMS, Vector2i(0, 0)), _add(1, SQUAD, Vector2i(1, 0))
	)
	_near(f.expected_damage, 1.50, "hits")
	_near(f.kill_chance, 0.0, "destroy")
	_near(f.counter_expected, 0.27, "counter")


func test_forecast_homar_on_uragan() -> void:
	var f := CombatForecast.compute(
		state, _add(0, HOMAR, Vector2i(0, 0)), _add(1, URAGAN, Vector2i(3, 0))
	)
	_near(f.expected_damage, 1.70, "hits")
	_near(f.kill_chance, 0.7225, "destroy")
	_near(f.counter_expected, 0.26, "counter")


func test_forecast_t72_on_ifv() -> void:
	var f := CombatForecast.compute(
		state, _add(0, T72, Vector2i(0, 0)), _add(1, _ifv(), Vector2i(1, 0))
	)
	_near(f.expected_damage, 1.50, "hits")
	_near(f.kill_chance, 0.5625, "destroy")
	_near(f.counter_expected, 0.175, "counter")


# --- margin shifts --------------------------------------------------------------------------


func test_dig_in_tile_blind_fire_and_ambush_shift_the_margin() -> void:
	var a := _add(0, ABRAMS, Vector2i(0, 0))
	var t := _add(1, T72, Vector2i(1, 0))
	t.dug = true
	assert_eq(AttackCommand.hit_on(state, a, t), 20, "Dig in +2: margin 1")
	t.dug = false
	state.map.grid().set_terrain(Vector2i(1, 0), Terrain.Type.FOREST)
	assert_eq(AttackCommand.hit_on(state, a, t), 40, "forest +1: margin 2")
	state.map.grid().set_terrain(Vector2i(1, 0), Terrain.Type.PLAINS)
	assert_eq(CombatForecast.blind_hit_on(state, a, t), 40, "Blind fire -1: margin 2")
	var s := _add(1, SQUAD, Vector2i(0, 1))
	var f0 := CombatForecast.compute(state, a, s)
	s.ambush = true
	var f1 := CombatForecast.compute(state, a, s)
	assert_eq(f0.counter_hit_on, 19, "squad v Abrams margin 0")
	assert_eq(f1.counter_hit_on, 20, "Ambush +1 on the counter: margin 1")


# --- fire support ---------------------------------------------------------------------------


func test_fire_support_fires_two_table_shots_at_attack_4() -> void:
	var rules := BattleConditionsRules.shipped()
	assert_eq([rules.tube_unit_shots, rules.mlrs_unit_shots], [2, 2])
	var t := _add(1, T72, Vector2i(1, 0))
	var u := _add(1, URAGAN, Vector2i(3, 0))
	assert_eq(FireSupportCommand.shots(state), 2)
	assert_eq(FireSupportCommand.die(state), 100)
	assert_eq(FireSupportCommand.hit_on(state, t), 19)
	assert_eq(FireSupportCommand.hit_on(state, u), 55)
	_near(FireSupportCommand.expected_hits(state, t), 0.38, "v T-72B3")
	_near(FireSupportCommand.expected_hits(state, u), 1.10, "v MLRS")
	state.fire_support_left[0] = 1
	var rng := _rng_copy()
	var hits := _replay_hits(rng, 2, 19)
	assert_true(sim.execute(FireSupportCommand.new(0, t.id)))
	assert_eq(t.hp, 3 - hits)
	assert_eq(state.rng.state, rng.state, "exactly 2 draws of a d100")


# --- flag off -------------------------------------------------------------------------------


func test_flag_off_keeps_company_rolls() -> void:
	state.vehicle_level = false
	var a := state.add_unit(0, ABRAMS, Fixtures.at(Vector2i(0, 0)))
	var t := state.add_unit(1, T72, Fixtures.at(Vector2i(1, 0)))
	assert_false(Fixtures.battle(Fixtures.plains_grid(2), 2, 1).vehicle_level, "off by default")
	assert_eq(AttackCommand.die(state, a), ABRAMS.max_hp)
	assert_eq(AttackCommand.shots_at(state, a, a.hp), a.hp)
	assert_eq(AttackCommand.hit_on(state, a, t), 3)
	assert_eq(FireSupportCommand.shots(state), 6)
	assert_eq(FireSupportCommand.die(state), 10)
	t.hp = 1
	assert_eq(VehicleCombat.move_points(state, t), T72.move_points)
	assert_false(Scenario.suwalki_battle(7).vehicle_level)
