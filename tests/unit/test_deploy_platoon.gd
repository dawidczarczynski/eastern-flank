extends TestCase
## Placing a whole platoon by hand (TASK-359, GDD "Placement and deployment"): its formation round a
## point, a vehicle without room takes the nearest legal place, or the platoon is refused.

const Fixtures := preload("res://tests/fixtures.gd")
const EAST := PI / 2.0
const PLATOON := "a/p1"

var state: GameState
var sim: GameSimulation
var tanks: Array[Unit] = []
var other: Unit


func before_each() -> void:
	_start(Fixtures.plains_grid(12))


func _start(grid: HexGrid) -> void:
	state = Fixtures.battle(grid, 2, 1)
	tanks = []
	for i in 4:
		tanks.append(state.add_unit(0, Fixtures.generic_tank(), Vector2(-1500, 200 * i)))
		tanks[i].platoon = PLATOON
	other = state.add_unit(0, Fixtures.infantry(), Vector2(-2000, 0))
	state.add_unit(1, Fixtures.infantry(), Vector2(1800, 0)).platoon = "b/p1"
	sim = GameSimulation.new(state)
	assert_true(sim.execute(BeginDeploymentCommand.new([0] as Array[int], true)))


## The whole side in one hex of open ground keeps company distances (min_distance): the wedge's 50 m
## are too close for it, so these tests measure with the distances of vehicles.
func _vehicles() -> void:
	state.vehicle_level = true


func _command(at: Vector2, facing := EAST) -> DeployPlatoonCommand:
	return DeployPlatoonCommand.new(PLATOON, at, facing)


func test_the_platoon_stands_in_its_formation_round_the_point() -> void:
	_vehicles()
	var at := _open_point()
	assert_eq(_command(at).validate(state), "")
	assert_true(sim.execute(_command(at)))
	var middle := Vector2.ZERO
	for tank in tanks:
		assert_true(state.is_placed(tank.id))
		assert_eq(tank.facing, _command(at).facing)
		middle += tank.position / 4.0
	assert_true(middle.distance_to(at) < 0.1, "%s, not %s" % [middle, at])
	var leader := tanks[0].position
	assert_true((tanks[1].position - leader).distance_to(Vector2(-30, 50)) < 0.1)
	assert_true((tanks[2].position - leader).distance_to(Vector2(-30, -50)) < 0.1)
	assert_true((tanks[3].position - leader).distance_to(Vector2(-60, 100)) < 0.1)


## A point with open ground for the whole wedge (single trees stand on plains).
func _open_point() -> Vector2:
	for i in 400:
		var p := Vector2(-1500, 0) + Vector2.from_angle(i * 2.4) * i * 2.0
		var plan := PlatoonPlan.make(state, 0, PLATOON, p, EAST)
		if plan.problem == "" and plan.moved == 0:
			return p
	assert_true(false, "no open ground")
	return Vector2.ZERO


func test_its_own_old_places_do_not_block_it() -> void:
	_vehicles()
	var at := _open_point()
	assert_true(sim.execute(_command(at)))
	var first := tanks[0].position
	assert_true(sim.execute(_command(at)))
	assert_eq(tanks[0].position, first, "the same order gives the same places")


func test_a_vehicle_without_room_takes_the_nearest_place() -> void:
	_vehicles()
	var at := _open_point()
	var plan := PlatoonPlan.make(state, 0, PLATOON, at, EAST)
	assert_true(sim.execute(DeployUnitCommand.new(other.id, plan.positions[1], 0.0)))
	assert_true(sim.execute(_command(at)))
	assert_eq(tanks[0].position, plan.positions[0])
	var gap := tanks[1].position.distance_to(other.position)
	assert_true(gap >= state.min_distance(tanks[1], other) - 0.01, "%f m" % gap)
	assert_true(gap <= ExpansionRules.shipped().slot_search_m + 0.1)
	for a in tanks:
		for b in tanks:
			if a != b:
				var needed := state.min_distance(a, b) - 0.01
				assert_true(a.position.distance_to(b.position) >= needed)


func test_without_room_for_one_the_platoon_is_refused_and_nobody_moves() -> void:
	var grid := Fixtures.plains_grid(12)
	for c in grid.coords():
		if Fixtures.at(c).distance_to(Vector2(-1500, 0)) < 700.0:
			grid.set_terrain(c, Terrain.Type.WATER)
	_start(grid)
	var before := state.snapshot()
	assert_eq(_command(Vector2(-1500, 0)).validate(state), "blocked_ground")
	assert_false(sim.execute(_command(Vector2(-1500, 0))))
	assert_eq(state.snapshot(), before)
	var outside := PlatoonPlan.make(state, 0, PLATOON, Vector2(1700, 0), EAST)
	assert_eq(outside.problem, "outside_area")
	assert_eq(outside.positions.size(), 4, "the formation is still shown")


func test_refusals() -> void:
	var at := Vector2(-1500, 0)
	assert_eq(DeployPlatoonCommand.new("b/p1", at, 0.0).validate(state), "platoon_not_found")
	assert_eq(DeployPlatoonCommand.new("", at, 0.0).validate(state), "platoon_not_found")
	var fresh := Fixtures.battle(Fixtures.plains_grid(6), 2, 1)
	assert_eq(_command(at).validate(fresh), "not_deploying")


func test_a_squad_stands_behind_its_carrier_and_guns_in_a_column() -> void:
	var rosomak := load("res://data/units/rosomak.tres") as UnitDefinition
	var squad := load("res://data/units/pl_mech_infantry.tres") as UnitDefinition
	var k9 := load("res://data/units/k9_thunder.tres") as UnitDefinition
	var rules := ExpansionRules.shipped()
	var pairs := PlatoonFormation.offsets(
		[rosomak, squad, rosomak, squad] as Array[UnitDefinition], rules
	)
	assert_eq(pairs[1] - pairs[0], Vector2(0, -rules.squad_back_m))
	assert_eq(pairs[2] - pairs[0], Vector2(rules.line_side_m, 0))
	assert_eq(pairs[3] - pairs[2], Vector2(0, -rules.squad_back_m))
	var guns := PlatoonFormation.offsets([k9, k9] as Array[UnitDefinition], rules)
	assert_eq(guns[1] - guns[0], Vector2(0, -rules.column_step_m))


func test_it_survives_json_and_gives_the_same_places() -> void:
	_vehicles()
	var command := _command(_open_point(), 1.234)
	var text := JSON.stringify(command.to_dict())
	var again := CommandCodec.from_dict(JSON.parse_string(text)) as DeployPlatoonCommand
	assert_eq(again.to_dict(), command.to_dict())
	assert_true(CommandCodec.from_dict({"type": "deploy_platoon", "platoon": 3}) == null)
