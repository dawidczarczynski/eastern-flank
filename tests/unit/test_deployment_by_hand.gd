extends TestCase
## Placing by hand (TASK-346f): units start not placed, "Place for me" fills in the rest, the
## battle starts only when all are placed.

const Fixtures := preload("res://tests/fixtures.gd")
const SEED := 12345

var state: GameState
var sim: GameSimulation
var tank: Unit
var squad: Unit
var third: Unit
var enemy: Unit
var events: Array[Dictionary] = []


func before_each() -> void:
	state = Fixtures.battle(Fixtures.plains_grid(12), 2, 1)
	tank = state.add_unit(0, Fixtures.generic_tank(), Vector2(-1500, 0))
	squad = state.add_unit(0, Fixtures.infantry(), Vector2(-1500, 600))
	third = state.add_unit(0, Fixtures.infantry(), Vector2(-1500, 300))
	enemy = state.add_unit(1, Fixtures.infantry(), Vector2(1500, 0))
	sim = GameSimulation.new(state)
	events = []
	sim.event_emitted.connect(func(e: Dictionary) -> void: events.append(e))


func _begin() -> void:
	assert_true(sim.execute(BeginDeploymentCommand.new([0] as Array[int], true)))


func _ids(units: Array[Unit]) -> Array:
	return units.map(func(u: Unit) -> int: return u.id)


## Every placed unit of `game` stands in its side's area, on ground, clear of every other one.
func _assert_all_stand_well(game: GameState, player: int) -> void:
	var area: DeploymentArea = game.deployment_areas[player]
	for unit in game.units_of(player):
		if not game.is_placed(unit.id):
			continue
		assert_true(area.contains(unit.position), "unit %d in the area" % unit.id)
		assert_true(Deployment.is_ground(game.map, unit.position), "unit %d on ground" % unit.id)
		for other in game.living_units():
			if other.id != unit.id and game.is_placed(other.id):
				var needed := game.min_distance(unit, other)
				assert_true(
					unit.position.distance_to(other.position) >= needed - 0.02,
					"units %d and %d keep %d m" % [unit.id, other.id, needed]
				)


func test_the_default_mode_leaves_every_unit_placed() -> void:
	var command := BeginDeploymentCommand.new([0] as Array[int])
	assert_eq(command.to_dict(), {"type": "deploy_begin", "players": [0]})
	assert_true(sim.execute(command))
	assert_true(state.is_placed(tank.id))
	assert_eq(state.unplaced_units(0).size(), 0)
	assert_false(state.snapshot().has("unplaced"))
	assert_eq(PlaceRemainingCommand.new().validate(state), "nothing_to_place")
	assert_true(sim.execute(EndDeploymentCommand.new()))


func test_by_hand_starts_with_the_deploying_units_not_placed() -> void:
	_begin()
	assert_eq(_ids(state.unplaced_units(0)), [tank.id, squad.id, third.id])
	assert_false(state.is_placed(tank.id))
	assert_true(state.is_placed(enemy.id))
	assert_eq(state.unplaced_units(1).size(), 0)
	assert_eq(state.snapshot()["unplaced"], [tank.id, squad.id, third.id])
	assert_eq(events.back()["by_hand"], true)
	assert_eq(EndDeploymentCommand.new().validate(state), "units_unplaced")


func test_an_unplaced_unit_blocks_no_place() -> void:
	_begin()
	var spot := squad.position
	assert_true(sim.execute(DeployUnitCommand.new(tank.id, spot, 1.0)))
	assert_true(state.is_placed(tank.id))
	assert_eq(events.back()["newly_placed"], true)
	assert_eq(
		DeployUnitCommand.new(squad.id, spot, 0.0).validate(state),
		"too_close",
		"its own setup place is taken"
	)
	assert_true(sim.execute(DeployUnitCommand.new(tank.id, spot, 2.0)), "turn on the spot")
	assert_eq(events.back()["newly_placed"], false)


func test_the_battle_starts_only_when_all_are_placed() -> void:
	_begin()
	for unit: Unit in [tank, squad]:
		assert_true(sim.execute(DeployUnitCommand.new(unit.id, unit.position, 0.0)))
	assert_eq(EndDeploymentCommand.new().validate(state), "units_unplaced")
	assert_true(sim.execute(DeployUnitCommand.new(third.id, third.position, 0.0)))
	assert_false(state.snapshot().has("unplaced"))
	assert_true(sim.execute(EndDeploymentCommand.new()))


func test_place_for_me_uses_the_setup_places() -> void:
	_begin()
	var places := [tank.position, squad.position, third.position]
	var rng := state.rng.state
	events.clear()
	assert_true(sim.execute(PlaceRemainingCommand.new()))
	assert_eq(events.map(func(e: Dictionary) -> int: return e["unit_id"]), [1, 2, 3])
	assert_eq(events[0]["type"], &"unit_deployed")
	assert_eq(events[0]["newly_placed"], true)
	assert_eq([tank.position, squad.position, third.position], places)
	assert_eq(state.unplaced_units(0).size(), 0)
	assert_eq(state.rng.state, rng)
	assert_eq(PlaceRemainingCommand.new().validate(state), "nothing_to_place")
	assert_true(sim.execute(EndDeploymentCommand.new()))
	assert_eq(PlaceRemainingCommand.new().validate(state), "not_deploying")


func test_place_for_me_goes_round_a_unit_put_on_another_ones_setup_place() -> void:
	_begin()
	var squad_setup := squad.position
	var third_setup := third.position
	assert_true(sim.execute(DeployUnitCommand.new(tank.id, squad_setup, 1.0)))
	events.clear()
	assert_true(sim.execute(PlaceRemainingCommand.new()))
	assert_eq(events.size(), 2)
	assert_eq(tank.position, squad_setup, "placed by hand: never moved")
	assert_eq(tank.facing, 1.0)
	assert_eq(third.position, third_setup, "a free setup place stays its unit's")
	assert_true(squad.position != squad_setup)
	assert_true(
		squad.position.distance_to(squad_setup) <= state.min_distance(tank, squad) + 15.0,
		"near its own place"
	)
	_assert_all_stand_well(state, 0)


func test_place_for_me_reports_a_unit_that_has_no_place() -> void:
	_begin()
	assert_true(sim.execute(DeployUnitCommand.new(tank.id, tank.position, 0.0)))
	for c in state.map.grid().coords():
		state.map.grid().set_terrain(c, Terrain.Type.WATER)
	events.clear()
	assert_true(sim.execute(PlaceRemainingCommand.new()))
	assert_eq(
		events, [{"type": &"units_not_placed", "player": 0, "unit_ids": [squad.id, third.id]}]
	)
	assert_eq(_ids(state.unplaced_units(0)), [squad.id, third.id])
	assert_eq(EndDeploymentCommand.new().validate(state), "units_unplaced")


func test_reset_unplaces_every_unit() -> void:
	_begin()
	var begun := state.snapshot()
	assert_true(sim.execute(DeployUnitCommand.new(tank.id, Vector2(-1700, 300), 1.0)))
	assert_true(sim.execute(DeployUnitCommand.new(squad.id, Vector2(-1500, 600), 1.0)))
	events.clear()
	assert_true(sim.execute(ResetDeploymentCommand.new()))
	assert_eq(state.snapshot(), begun)
	assert_eq(events.size(), 2)
	assert_eq(events[0]["type"], &"unit_unplaced")
	assert_eq(events[0]["unit_id"], tank.id)
	assert_eq(events[0]["to"], tank.position)


func test_the_mode_survives_the_text_round_trip_and_replays() -> void:
	for command: Command in [
		BeginDeploymentCommand.new([0] as Array[int], true), PlaceRemainingCommand.new()
	]:
		var parsed: Variant = JSON.parse_string(JSON.stringify(command.to_dict()))
		var decoded := CommandCodec.from_dict(parsed)
		assert_true(decoded != null, str(command.to_dict()))
		assert_eq(decoded.to_dict(), command.to_dict())
	assert_eq(
		CommandCodec.from_dict({"type": "deploy_begin", "players": [0], "by_hand": "yes"}), null
	)
	var game := GameSimulation.new(Scenario.suwalki_battle(SEED))
	assert_true(game.execute(BeginDeploymentCommand.new([0] as Array[int], true)))
	assert_true(game.execute(PlaceRemainingCommand.new()))
	assert_true(game.execute(EndDeploymentCommand.new()))
	var record := MatchRecord.from_json(MatchRecord.from_simulation(game, SEED).to_json())
	var replayed := Replay.run(record)
	assert_true(replayed["ok"], str(replayed))
	assert_eq((replayed["simulation"] as GameSimulation).state.snapshot(), game.state.snapshot())


func test_place_for_me_fills_a_vehicle_level_battle() -> void:
	var setup := Scenario.suwalki_battle_setup(SEED)
	setup.vehicle_level = true
	var game := GameSimulation.new(Scenario.from_setup(setup))
	assert_true(game.execute(BeginDeploymentCommand.new([0] as Array[int], true)))
	var own := game.state.units_of(0)
	# The first units are put where later ones would start.
	var taken: Array[Vector2] = [own[-1].position, own[-2].position, own[-3].position]
	for i in taken.size():
		assert_true(game.execute(DeployUnitCommand.new(own[i].id, taken[i], 0.0)))
	var start := Time.get_ticks_msec()
	assert_true(game.execute(PlaceRemainingCommand.new()))
	print("Place for me, %d units: %d ms" % [own.size(), Time.get_ticks_msec() - start])
	assert_eq(game.state.unplaced_units(0).size(), 0)
	_assert_all_stand_well(game.state, 0)
	assert_true(game.execute(EndDeploymentCommand.new()))
