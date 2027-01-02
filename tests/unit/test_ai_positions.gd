extends TestCase
## Choice of positions by the battle AI on the continuous map (TASK-209): bounded lists of legal
## points, cover, the way around obstacles, interrupted moves and determinism.

const Fixtures := preload("res://tests/fixtures.gd")
const T72B3 := preload("res://data/units/t72b3.tres")
const SQUAD := preload("res://data/units/pl_mech_infantry.tres")

var state: GameState
var sim: GameSimulation
var moves: Array[Dictionary] = []
var stops: Array[Dictionary] = []


## An open 0 m plain of radius 15; player 0 is the AI.
func before_each() -> void:
	var grid := Fixtures.plains_grid(15)
	for c in grid.coords():
		grid.set_elevation(c, 0.0)
	_use(Fixtures.battle(grid, 2, 1))


func _use(p_state: GameState) -> void:
	state = p_state
	sim = GameSimulation.new(state)
	moves = []
	stops = []
	sim.event_emitted.connect(
		func(e: Dictionary) -> void:
			if e["type"] == &"unit_moved":
				moves.append(e)
			elif e["type"] == &"move_interrupted":
				stops.append(e)
	)


func _place(c: Vector2i, terrain: Terrain.Type) -> void:
	state.map.grid().set_terrain(c, terrain)
	state.map.grid().set_elevation(c, 0.0)


## Checks the candidates of every unit of the current player of `battle`; returns their number.
func _check_candidates(battle: GameState, profile: AiProfile) -> int:
	var ground := AiGround.new(battle.map, profile)
	var ai := AiPlayer.new(profile)
	var total := 0
	for unit in battle.units_of(battle.current_player):
		var enemies := ai._enemies(battle, unit)
		var positions := AiPositions.new(battle, unit, unit.move_budget_left, ground, profile)
		var goals := battle.objectives.points
		var points := positions.candidates(ai._rings(unit, enemies), goals, 125.0)
		assert_true(points.size() <= profile.max_candidates, "%d points" % points.size())
		assert_eq(points[0], unit.position)
		for p in points.slice(1):
			var problem := MoveUnitCommand.new(unit.id, p).validate(battle)
			assert_eq(problem, "", "unit %d to %s" % [unit.id, p])
		total += points.size()
	return total


func test_candidates_are_bounded_and_legal() -> void:
	var battle := Scenario.suwalki_battle(1)
	var many := _check_candidates(battle, AiProfile.shipped())
	assert_true(many > 2 * battle.units_of(0).size(), "there is a choice (%d)" % many)
	var few := AiProfile.shipped().duplicate() as AiProfile
	few.max_candidates = 5
	_check_candidates(battle, few)


## Many rings and objectives around the unit fill their share of the list, not the places in cover.
func test_a_crowded_fight_still_weighs_cover() -> void:
	var unit := state.add_unit(0, Fixtures.fighter(4, 2, 10, 4), Fixtures.at(Vector2i(0, 0)))
	_place(Vector2i(1, 1), Terrain.Type.FOREST)
	var profile := AiProfile.shipped()
	var ground := AiGround.new(state.map, profile)
	var positions := AiPositions.new(state, unit, unit.move_budget_left, ground, profile)
	var rings := PackedVector3Array()
	for k in 40:
		var centre := Vector2.from_angle(TAU * k / 40) * 600.0
		rings.append(Vector3(centre.x, centre.y, 300.0 + k))
	var goals: Array[Vector2] = [Vector2(300, 0), Vector2(-300, 0)]
	var points := positions.candidates(rings, goals, 125.0)
	assert_true(points.size() <= profile.max_candidates)
	var rooms := profile.max_candidates - profile.cover_points - profile.open_points
	assert_true(points.size() > rooms, "samples got their share (%d)" % points.size())
	var in_wood := points.slice(rooms).filter(
		func(p: Vector2) -> bool: return Fixtures.hex(p) == Vector2i(1, 1)
	)
	assert_true(in_wood.size() > 0, "a point in the wood is weighed")


## Units packed at the minimum distance of a vehicle-level battle: rings and samples among them.
func test_candidates_among_crowded_vehicles_are_legal() -> void:
	state.vehicle_level = true
	for i in 9:
		@warning_ignore("integer_division")
		var p := Vector2(30.0 * (i % 3), 30.0 * (i / 3))
		state.add_unit(0, T72B3, p)
		state.add_unit(1, T72B3, p + Vector2(300, 0))
	assert_true(_check_candidates(state, AiProfile.shipped()) > 9)


func test_same_state_gives_the_same_commands_twice() -> void:
	var logs: Array = []
	for run in 2:
		var battle := GameSimulation.new(Scenario.suwalki_battle(3))
		var ai := AiPlayer.new()
		for turn in 6:
			# What an AiPlayer remembers must not show: once kept, once new every turn.
			ai = ai if run == 0 else AiPlayer.new()
			ai.take_turn(battle)
		logs.append(battle.history.map(func(c: Command) -> Dictionary: return c.to_dict()))
	assert_true(logs[0].size() > 20)
	assert_eq(logs[1], logs[0])


## The unit fires from the wood 250 m to the side at the same range, not from the open.
func test_of_equal_firing_positions_the_one_in_cover_wins() -> void:
	var shooter := state.add_unit(0, Fixtures.fighter(4, 2, 10, 4), Fixtures.at(Vector2i(0, 0)))
	var target := state.add_unit(1, Fixtures.fighter(4, 2, 10, 4), Fixtures.at(Vector2i(3, 0)))
	_place(Vector2i(0, 1), Terrain.Type.FOREST)
	AiPlayer.new().take_turn(sim)
	assert_eq(Fixtures.hex(shooter.position), Vector2i(0, 1))
	assert_true(target.hp < 10)


## A lake between the unit and its objective, open only far to the south: the unit walks towards the
## gap (away from the straight line) instead of waiting at the shore, and gets there.
func test_a_unit_goes_around_a_lake() -> void:
	for r in range(-15, 5):
		for q in [2, 3]:
			var column := Vector2i(q - floori(r / 2.0), r)
			if state.map.grid().has_tile(column):
				_place(column, Terrain.Type.WATER)
	var hexes: Array[Vector2i] = [Vector2i(5, 0)]
	var take := Fixtures.condition(VictoryCondition.Kind.TAKE_HEXES, 0, hexes)
	state.set_objectives(Fixtures.objectives(0, hexes, [1], [take]))
	var unit := state.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(1, 0)))
	state.add_unit(1, Fixtures.infantry(), Fixtures.at(Vector2i(-13, 0)))
	var ai := AiPlayer.new()
	for turn in 6:
		ai.take_turn(sim)
		if state.is_over():
			break
		sim.execute(EndTurnCommand.new())
	assert_eq(state.objective_owners[0], 0, "stands at %s" % unit.position)


## The short forecast the AI weighs shots with has the odds of the full one.
func test_forecast_from_faces_matches_the_full_forecast() -> void:
	var a := state.add_unit(0, T72B3, Fixtures.at(Vector2i(0, 0)))
	var b := state.add_unit(1, SQUAD, Fixtures.at(Vector2i(2, 0)))
	for metres: float in [500.0, 700.0, 2400.0]:
		var full := CombatForecast.compute_at_m(state, a, b, metres, true)
		var counter := full.counter_hit_on if full.counter_possible else -1
		var short := CombatForecast.of_faces(state, a, b, full.hit_on, counter)
		assert_eq(AiPlayer.target_score(short), AiPlayer.target_score(full))


func test_battle_numbers_of_the_profile_are_checked() -> void:
	assert_eq(AiProfile.shipped().problem(), "")
	var profile := AiProfile.new()
	profile.max_candidates = 0
	assert_true(profile.problem() != "")
	profile = AiProfile.new()
	profile.sample_pitch_m = 0.0
	assert_true(profile.problem() != "")


# --- interrupted moves ---------------------------------------------------------------------------


## A squad marching to an objective past enemies hidden behind woods, each of which stops it once.
func _march_past(watchers: int) -> Unit:
	var hexes: Array[Vector2i] = [Vector2i(9, 0)]
	var take := Fixtures.condition(VictoryCondition.Kind.TAKE_HEXES, 0, hexes)
	state.set_objectives(Fixtures.objectives(0, hexes, [1], [take]))
	var definition := Fixtures.infantry()
	definition.move_points = 10
	var unit := state.add_unit(0, definition, Fixtures.at(Vector2i(0, 0)))
	# Reaches 2 km minus 200 m per watcher: a new one can fire every 200 m of the way.
	for i in watchers:
		var gun := Fixtures.fighter(1, 2)
		gun.effective_range_m = 2000 - 200 * i
		gun.max_range_m = gun.effective_range_m
		state.add_unit(1, gun, Vector2(2800, 700.0 - 200.0 * i))
	return unit


func test_an_interrupted_move_goes_on_to_its_goal() -> void:
	var unit := _march_past(2)
	AiPlayer.new().take_turn(sim)
	assert_true(stops.size() >= 1, "the march was interrupted")
	assert_eq(Fixtures.hex(unit.position), Vector2i(9, 0))
	assert_eq(state.objective_owners[0], 0)


func test_replanning_is_bounded_by_the_profile() -> void:
	for replans in [0, 1]:
		before_each()
		_march_past(4)
		var profile := AiProfile.shipped().duplicate() as AiProfile
		profile.max_replans = replans
		AiPlayer.new(profile).take_turn(sim)
		assert_eq(moves.size(), replans + 1)
		assert_eq(stops.size(), replans + 1)


## An order keeps the route it found only until another one is carried out (GameState.revision),
## so an interrupted move whose place was taken meanwhile is refused and the AI chooses again.
func test_a_checked_order_is_checked_again_after_another_one() -> void:
	var unit := state.add_unit(0, T72B3, Fixtures.at(Vector2i(0, 0)))
	var other := state.add_unit(0, T72B3, Vector2(500, 400))
	var order := MoveUnitCommand.new(unit.id, Vector2(500, 0))
	assert_eq(order.validate(state), "")
	assert_eq(order.validate(state), "")
	assert_true(sim.execute(MoveUnitCommand.new(other.id, Vector2(500, 0))))
	assert_eq(order.validate(state), "blocked_destination")


# --- whole battles --------------------------------------------------------------------------------


## The first turns of a contact battle: nothing refused, nobody inside another unit's circle, and
## the attacker gets a unit into the objective.
func test_contact_battle_is_played_by_the_rules_and_for_the_objective() -> void:
	# Seed 8: one where the attacker gets that far; most attacks stall before the circle (TASK-295).
	_use(Scenario.build("contact_battle", 8, FactionRegistry.DEFAULT_IDS))
	var refused: Array[String] = []
	sim.command_rejected.connect(
		func(c: Command, reason: String) -> void: refused.append("%s %s" % [c.to_dict(), reason])
	)
	var ai := AiPlayer.new()
	var attacker := -1
	for condition in state.objectives.conditions:
		if condition.kind == VictoryCondition.Kind.TAKE_HEXES:
			attacker = condition.player
	var entered := false
	while not state.is_over():
		ai.take_turn(sim)
		_check_distances()
		for p in state.objectives.points:
			for unit in state.units_near(p, state.objectives.radius_m):
				entered = entered or unit.owner_id == attacker
	assert_eq(refused, [] as Array[String])
	assert_true(entered, "the attacker contests the objective")


func _check_distances() -> void:
	var units := state.living_units()
	for i in units.size():
		for j in range(i + 1, units.size()):
			var apart := units[i].position.distance_to(units[j].position)
			var least := state.min_distance(units[i], units[j]) - 0.011
			assert_true(apart >= least, "%d and %d: %.2f" % [units[i].id, units[j].id, apart])
