extends TestCase
## The deployment phase before the first turn (TASK-210): area, placement rules, commands, codec,
## replay. It is off unless BeginDeploymentCommand opens it.

const Fixtures := preload("res://tests/fixtures.gd")
const SEED := 12345

var state: GameState
var sim: GameSimulation
var tank: Unit
var squad: Unit
var enemy: Unit
var events: Array[Dictionary] = []


func before_each() -> void:
	state = Fixtures.battle(Fixtures.plains_grid(12), 2, 1)
	tank = state.add_unit(0, Fixtures.generic_tank(), Vector2(-1500, 0))
	squad = state.add_unit(0, Fixtures.infantry(), Vector2(-1500, 600))
	enemy = state.add_unit(1, Fixtures.infantry(), Vector2(1500, 0))
	sim = GameSimulation.new(state)
	events = []
	sim.event_emitted.connect(func(e: Dictionary) -> void: events.append(e))


func _begin(players: Array[int] = [0]) -> void:
	assert_true(sim.execute(BeginDeploymentCommand.new(players)))


func _reason(command: Command) -> String:
	return command.validate(state)


func _margin() -> float:
	return float(MovementRules.shipped().deployment_margin_m)


func test_a_battle_has_no_phase_until_it_is_begun() -> void:
	assert_false(state.is_deploying())
	assert_eq(state.deploying_player(), -1)
	assert_false(state.snapshot().has("deploying"), "snapshots of other battles stay as they were")
	assert_eq(_reason(DeployUnitCommand.new(tank.id, tank.position, 0.0)), "not_deploying")
	assert_eq(_reason(ResetDeploymentCommand.new()), "not_deploying")
	assert_eq(_reason(EndDeploymentCommand.new()), "not_deploying")
	assert_eq(_reason(MoveUnitCommand.new(tank.id, Vector2(-1500, -300))), "")


func test_the_area_runs_from_the_map_edge_to_the_front_line() -> void:
	var area := DeploymentArea.of_player(state, 0)
	var bounds := state.map.bounds_m
	var front := -1500 + _margin()
	assert_true(area.contains(Vector2(-1500, 300)))
	assert_true(area.contains(Vector2(front, 300)))
	assert_false(area.contains(Vector2(front + 1, 300)))
	assert_true(absf(area.outside_m(Vector2(front + 60, 300)) - 60.0) < 0.01)
	assert_true(area.contains(bounds.position), "the corner behind the units")
	assert_true(area.contains(Vector2(bounds.position.x, bounds.end.y)), "the other one")
	assert_true(area.contains(Vector2(front, bounds.end.y)), "the whole width of the map")
	assert_false(area.contains(Vector2(bounds.position.x - 1, 0)), "not past the map")
	assert_eq(area.closest(Vector2(0, 300)), Vector2(front, 300))


func test_the_area_starts_at_the_edge_away_from_the_enemy() -> void:
	var bounds := state.map.bounds_m
	squad.position = Vector2(-1000, 0)
	tank.position = Vector2(-1200, 0)
	for side: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		tank.position = side * 1200.0
		squad.position = side * 1000.0
		enemy.position = side * -1000.0
		var area := DeploymentArea.of_player(state, 0)
		var edge := bounds.get_center() + side * (bounds.size / 2.0)
		assert_true(area.contains(edge), "reaches the edge at %s" % side)
		assert_false(area.contains(Vector2.ZERO), "stops before the middle")


func test_the_outline_runs_along_the_edge() -> void:
	for points: PackedVector2Array in [
		PackedVector2Array([Vector2(3, 4)]),
		PackedVector2Array([Vector2(0, 0), Vector2(500, 0)]),
		PackedVector2Array([Vector2(0, 0), Vector2(500, 0), Vector2(500, 400), Vector2(100, 200)]),
	]:
		var area := DeploymentArea.new(DeploymentArea.hull_of(points), 100.0)
		var ring := area.outline()
		assert_true(ring.size() >= 24)
		for p in ring:
			var off := DeploymentArea.hull_distance(PackedVector2Array([p]), area.hull)
			assert_true(absf(off - 100.0) < 0.05, "%s is %f m from the hull" % [p, off])
		for i in ring.size():
			assert_true(ring[i].distance_to(ring[(i + 1) % ring.size()]) > 0.5, "no repeats")
		assert_true(
			absf(_ring_area(ring)) > _hull_area(area) + 90.0 * _length(area.hull), "the full band"
		)


func _ring_area(ring: PackedVector2Array) -> float:
	var sum := 0.0
	for i in ring.size():
		sum += ring[i].cross(ring[(i + 1) % ring.size()])
	return sum / 2.0


func _hull_area(area: DeploymentArea) -> float:
	return absf(_ring_area(area.hull))


func _length(ring: PackedVector2Array) -> float:
	var sum := 0.0
	for i in ring.size():
		sum += ring[i].distance_to(ring[(i + 1) % ring.size()])
	return sum


func test_areas_never_come_near_the_enemy() -> void:
	enemy.position = Vector2(-1500 + 400, 300)
	var clearance := state.min_distance(tank, enemy)
	var a := DeploymentArea.of_player(state, 0)
	var b := DeploymentArea.of_player(state, 1)
	assert_true(a.outside_m(enemy.position) < 400.0 and a.outside_m(enemy.position) > clearance)
	assert_true(DeploymentArea.hull_distance(a.hull, b.hull) >= clearance - 0.01)
	enemy.position = Vector2(-1500 + clearance, 300)
	assert_eq(DeploymentArea.of_player(state, 0), null, "no room between the sides")
	assert_eq(_reason(BeginDeploymentCommand.new([0])), "no_deployment_area")


func test_begin_is_refused_for_wrong_players_and_once_the_battle_runs() -> void:
	assert_eq(_reason(BeginDeploymentCommand.new([])), "invalid_players")
	assert_eq(_reason(BeginDeploymentCommand.new([2])), "invalid_players")
	assert_eq(_reason(BeginDeploymentCommand.new([0, 0])), "invalid_players")
	assert_true(sim.execute(MoveUnitCommand.new(tank.id, Vector2(-1500, -300))))
	assert_eq(_reason(BeginDeploymentCommand.new([0])), "deployment_closed")
	before_each()
	assert_true(sim.execute(EndTurnCommand.new()))
	assert_eq(_reason(BeginDeploymentCommand.new([0])), "deployment_closed")


func test_no_order_of_a_turn_is_taken_during_the_phase() -> void:
	_begin()
	for command: Command in [
		MoveUnitCommand.new(tank.id, Vector2(-1500, -300)),
		AttackCommand.new(tank.id, enemy.id),
		FireSupportCommand.new(0, enemy.id),
		DigInCommand.new(tank.id),
		SmokeCommand.new(tank.id, Vector2(-1300, 0)),
		BlindFireCommand.new(tank.id, enemy.position),
		AmbushCommand.new(squad.id),
		ScootCommand.new(tank.id, Vector2(-1500, -300)),
		EndTurnCommand.new(),
	]:
		assert_eq(_reason(command), "deployment_phase", str(command.to_dict()))


func test_a_unit_is_placed_and_turned_for_free() -> void:
	_begin()
	var budget := tank.move_budget_left
	var to := Vector2(-1650.123, 200)
	assert_true(sim.execute(DeployUnitCommand.new(tank.id, to, TAU + PI / 2.0)))
	assert_eq(tank.position, Vector2(-1650.12, 200))
	assert_eq(tank.facing, 1.571)
	assert_eq(tank.move_budget_left, budget)
	assert_false(tank.activated)
	assert_eq(events.back()["type"], &"unit_deployed")
	assert_eq(events.back()["from"], Vector2(-1500, 0))
	assert_eq(events.back()["to"], tank.position)
	assert_eq(events.back()["facing"], tank.facing)
	assert_true(sim.execute(DeployUnitCommand.new(tank.id, tank.position, 0.0)), "turn on the spot")
	assert_eq(tank.facing, 0.0)


func test_placement_refusals_name_the_reason() -> void:
	state.map.grid().set_terrain(Fixtures.hex(Vector2(-1650, 200)), Terrain.Type.WATER)
	_begin()
	assert_eq(_reason(DeployUnitCommand.new(99, Vector2.ZERO, 0.0)), "unit_not_found")
	assert_eq(_reason(DeployUnitCommand.new(enemy.id, enemy.position, 0.0)), "not_your_unit")
	assert_eq(_reason(DeployUnitCommand.new(tank.id, Vector2.ZERO, 0.0)), "outside_area")
	assert_eq(_reason(DeployUnitCommand.new(tank.id, Vector2(NAN, 0), 0.0)), "outside_area")
	assert_eq(_reason(DeployUnitCommand.new(tank.id, Vector2(-1650, 200), 0.0)), "blocked_ground")
	var near := squad.position + Vector2(38, 0)
	assert_eq(_reason(DeployUnitCommand.new(tank.id, near, 0.0)), "too_close")
	var found := Deployment.check(state, tank, near)
	assert_eq(found["unit_id"], squad.id)
	assert_true(absf(found["distance_m"] - 38.0) < 0.01)
	assert_eq(found["needed_m"], float(state.min_distance(tank, squad)))
	var beside := squad.position + Vector2(state.min_distance(tank, squad), 0)
	assert_eq(_reason(DeployUnitCommand.new(tank.id, beside, 0.0)), "", "exactly the distance")
	assert_eq(
		Movement.stand_problem(state, tank, beside), "", "where a unit is placed it may stand"
	)


func test_reset_returns_every_unit_even_when_places_were_swapped() -> void:
	_begin()
	var before := state.snapshot()
	var a := tank.position
	var b := squad.position
	assert_true(sim.execute(DeployUnitCommand.new(tank.id, Vector2(-1700, 300), 1.0)))
	assert_true(sim.execute(DeployUnitCommand.new(squad.id, a, 1.0)))
	assert_true(sim.execute(DeployUnitCommand.new(tank.id, b, 1.0)))
	events.clear()
	assert_true(sim.execute(ResetDeploymentCommand.new()))
	assert_eq(state.snapshot(), before)
	assert_eq(events.size(), 2)


func test_the_phase_ends_once_every_deploying_player_is_done() -> void:
	_begin([1, 0])
	assert_eq(state.deploying_player(), 1)
	assert_eq(_reason(DeployUnitCommand.new(tank.id, tank.position, 0.0)), "not_your_unit")
	assert_true(sim.execute(EndDeploymentCommand.new()))
	assert_eq(events.back(), {"type": &"deployment_ended", "player": 1, "next": 0})
	assert_true(sim.execute(EndDeploymentCommand.new()))
	assert_eq(events.back(), {"type": &"deployment_ended", "player": 0, "next": -1})
	assert_false(state.is_deploying())
	assert_eq(_reason(BeginDeploymentCommand.new([0])), "deployment_closed", "only once")
	assert_eq(_reason(MoveUnitCommand.new(tank.id, Vector2(-1500, -300))), "")


func test_commands_survive_the_text_round_trip() -> void:
	for command: Command in [
		BeginDeploymentCommand.new([1, 0]),
		DeployUnitCommand.new(3, Vector2(-3127.49, 88.01), 6.2831),
		ResetDeploymentCommand.new(),
		EndDeploymentCommand.new(),
	]:
		var parsed: Variant = JSON.parse_string(JSON.stringify(command.to_dict()))
		var decoded := CommandCodec.from_dict(parsed)
		assert_true(decoded != null, str(command.to_dict()))
		assert_eq(decoded.get_script(), command.get_script())
		assert_eq(decoded.to_dict(), command.to_dict())
	for broken: Dictionary in [
		{"type": "deploy_begin"},
		{"type": "deploy_begin", "players": ["0"]},
		{"type": "deploy_unit", "unit_id": 3, "position": [0, 0]},
		{"type": "deploy_unit", "unit_id": 3, "position": [0], "facing": 0},
		{"type": "deploy_unit", "unit_id": 3, "position": [0, 0], "facing": 0.5},
	]:
		assert_eq(CommandCodec.from_dict(broken), null, str(broken))


func test_a_deployed_battle_replays_to_the_same_state_without_randomness() -> void:
	var game := GameSimulation.new(Scenario.suwalki_battle(SEED))
	var rng := game.state.rng.state
	assert_true(game.execute(BeginDeploymentCommand.new([0])))
	var unit := game.state.units_of(0)[0]
	var to := unit.position
	for i in 16:
		var p := TacticalSpace.snap(unit.position + Vector2.from_angle(TAU * i / 16.0) * 100.0)
		if Deployment.problem(game.state, unit, p) == "":
			to = p
			break
	assert_true(to != unit.position)
	assert_true(game.execute(DeployUnitCommand.new(unit.id, to, 2.0)))
	assert_true(game.execute(EndDeploymentCommand.new()))
	assert_eq(game.state.rng.state, rng)
	assert_true(game.execute(EndTurnCommand.new()))
	var record := MatchRecord.from_json(MatchRecord.from_simulation(game, SEED).to_json())
	var replayed := Replay.run(record)
	assert_true(replayed["ok"], str(replayed))
	assert_eq((replayed["simulation"] as GameSimulation).state.snapshot(), game.state.snapshot())


func test_shipped_battles_have_a_wide_area_for_both_sides() -> void:
	for battle: GameState in [
		Scenario.suwalki_battle(SEED),
		Scenario.from_setup(Scenario.contact_battle_setup(SEED)),
	]:
		var areas: Array[DeploymentArea] = []
		var map_m2 := battle.map.bounds_m.get_area()
		for player in 2:
			var area := DeploymentArea.of_player(battle, player)
			assert_true(area != null)
			areas.append(area)
			var share := _hull_area(area) / map_m2
			print("deployment area of player %d: %.0f %% of the map" % [player, share * 100.0])
			assert_true(share >= 0.15, "room to choose: %f" % share)
			for unit in battle.units_of(player):
				assert_true(area.contains(unit.position))
		assert_true(DeploymentArea.hull_distance(areas[0].hull, areas[1].hull) > 0.0)
