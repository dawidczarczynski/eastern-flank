extends TestCase
## TASK-291 (GDD "Placement and deployment"): a unit of a vehicle-level battle never stands in a
## tree, water, a building, a wreck or another unit; moves end on free ground; company-level
## battles keep their rule.

const Fixtures := preload("res://tests/fixtures.gd")

const POND := Rect2(200, -40, 80, 80)
const HOUSE := Rect2(-260, -10, 30, 20)
const ROW_X := 100.0


## Plains with a pond, a house and a row of trees (north - south at ROW_X).
static func map(grid: HexGrid = null) -> TacticalMap:
	if grid == null:
		grid = Fixtures.plains_grid(5)
	var water := WaterGeometry.new()
	var ring := Fixtures.rect_ring(POND.position, POND.end)
	Fixtures._water_polygon(water, [ring], 90.0)
	grid.set_water(water)
	grid.set_buildings(
		Fixtures.building_geometry([[Fixtures.rect_ring(HOUSE.position, HOUSE.end)]])
	)
	var rows: Array[PackedVector2Array] = [
		PackedVector2Array([Vector2(ROW_X, -300), Vector2(ROW_X, 300)])
	]
	return TacticalMap.from_grid(
		grid, null, TacticalSpace.DEFAULT_METRES_PER_UNIT, null, PackedVector2Array(), rows
	)


static func battle(vehicle_level := true, grid: HexGrid = null) -> GameState:
	var state := GameState.new(map(grid), 2, 1)
	state.vehicle_level = vehicle_level
	return state


static func unit_def(id: StringName) -> UnitDefinition:
	return load("res://data/units/%s.tres" % id) as UnitDefinition


# --- the query -------------------------------------------------------------------------------


func _near(actual: float, expected: float, tolerance: float, message := "") -> void:
	assert_true(
		absf(actual - expected) <= tolerance, "%s: %f, not %f" % [message, actual, expected]
	)


func test_is_clear_of_trees_water_and_buildings() -> void:
	var rules := PlacementRules.of_map(map())
	var edge := ROW_X + TreeTrunks.ROW_HALF_WIDTH_M + TreeTrunks.TRUNK_RADIUS_M
	assert_true(rules.is_clear(Vector2(20, 0), 6.0))
	assert_true(rules.is_clear(Vector2(edge + 6.1, 0), 6.0), "beside the trees")
	assert_false(rules.is_clear(Vector2(edge + 5.9, 0), 6.0), "touches the trees")
	assert_true(rules.is_clear(Vector2(HOUSE.end.x + 6.1, 0), 6.0), "beside the house")
	assert_false(rules.is_clear(Vector2(HOUSE.end.x + 5.9, 0), 6.0), "touches the house")
	assert_false(rules.is_clear(HOUSE.get_center(), 1.0), "in the house")
	assert_false(rules.is_clear(POND.get_center(), 1.0), "in the pond")
	assert_true(rules.is_clear(Vector2(POND.position.x - 12, 0), 6.0), "beside the pond")
	assert_false(rules.is_clear(Vector2(POND.position.x - 1, 0), 6.0), "touches the pond")
	assert_false(rules.is_clear(Vector2(9000, 0), 6.0), "off the map")


func test_is_clear_of_other_units_footprints() -> void:
	var state := battle()
	var tank := state.add_unit(0, unit_def(&"m1a2_sepv3"), Vector2.ZERO)
	var other := state.add_unit(1, unit_def(&"t72b3"), Vector2(30, 0))
	var rules := PlacementRules.for_unit(state, tank)
	assert_true(rules.is_clear(Vector2(30, 12.1), 6.0))
	assert_false(rules.is_clear(Vector2(30, 11.9), 6.0))
	assert_true(rules.is_clear(tank.position, 6.0), "not its own footprint")
	other.hp = 0
	assert_true(rules.is_clear(Vector2(30, 11.9), 6.0), "living units only")


func test_a_wood_is_full_of_trunks_but_leaves_room_between_them() -> void:
	var grid := Fixtures.plains_grid(3)
	for c in grid.coords():
		grid.set_terrain(c, Terrain.Type.FOREST)
	var state := GameState.new(TacticalMap.from_grid(grid), 2, 1)
	state.vehicle_level = true
	var tank := state.add_unit(0, unit_def(&"m1a2_sepv3"), Vector2.ZERO)
	var rules := PlacementRules.for_unit(state, tank)
	assert_false(rules.is_clear(Vector2(60, 0), 6.0), "no whole tank between the trunks")
	assert_eq(rules.problem(Vector2.ZERO), &"", "the open spot at a tile's centre")
	var refused := 0
	for i in 200:
		var p := TacticalSpace.snap(Vector2(40 + i % 20 * 7.3, i / 20 * 6.1))
		var free := rules.settled(p)
		if free != p:
			refused += 1
		assert_eq(rules.problem(free), &"", "%s" % p)
		assert_true(p.distance_to(free) <= 6.1, "%s: free ground is near" % p)
	assert_true(refused > 60 and refused < 160, "%d of 200 points moved" % refused)


# --- moves -----------------------------------------------------------------------------------


func test_a_move_ends_beside_the_obstacle() -> void:
	var sim := GameSimulation.new(battle())
	var tank := sim.state.add_unit(0, unit_def(&"m1a2_sepv3"), Vector2.ZERO)
	sim.state.add_unit(1, unit_def(&"t72b3"), Vector2(-900, 0))
	for target: Vector2 in [Vector2(ROW_X, 20), Vector2(HOUSE.end.x + 2, 0)]:
		tank.move_budget_left = Fixtures.budget(5)
		var route := Movement.route(sim.state, tank, target, tank.move_budget_left)
		assert_eq(route["problem"], "", "%s" % target)
		var end: Vector2 = (route["path"] as PackedVector2Array)[-1]
		var rules := PlacementRules.for_unit(sim.state, tank)
		assert_true(end != target and end.distance_to(target) <= 16.1, "%s -> %s" % [target, end])
		assert_true(sim.execute(MoveUnitCommand.new(tank.id, target)))
		assert_eq(tank.position, end, "the preview's path and the command agree")
		assert_true(rules.is_clear(tank.position, 6.0))


func test_the_preview_marks_the_place_the_unit_really_ends_at() -> void:
	var state := battle()
	var tank := state.add_unit(0, unit_def(&"m1a2_sepv3"), Vector2.ZERO)
	tank.move_budget_left = Fixtures.budget(5)
	var asked := Vector2(ROW_X, 20)
	var model := MovePreviewModel.build(state, tank, asked)
	assert_true(model["ok"])
	assert_true(model["target"] != asked, "not in the row of trees")
	assert_eq(model["target"], model["path"][-1])


func test_a_move_into_the_middle_of_a_pond_is_refused() -> void:
	var state := battle()
	var tank := state.add_unit(0, unit_def(&"m1a2_sepv3"), Vector2.ZERO)
	state.add_unit(1, unit_def(&"t72b3"), Vector2(-900, 0))
	var middle := POND.get_center()
	assert_eq(MoveUnitCommand.new(tank.id, middle).validate(state), "blocked_destination")
	assert_eq(Movement.refusal(state, tank, middle, tank.move_budget_left), &"water")


func test_a_unit_drives_through_trees_but_does_not_stop_there() -> void:
	var state := battle()
	var tank := state.add_unit(0, unit_def(&"m1a2_sepv3"), Vector2(60, 0))
	state.add_unit(1, unit_def(&"t72b3"), Vector2(-900, 0))
	var route := Movement.route(state, tank, Vector2(150, 0), tank.move_budget_left)
	assert_eq(route["problem"], "")
	for p: Vector2 in route["path"]:
		assert_true(absf(p.y) < 2.0, "straight through the row, not by %s" % p)


func test_a_wreck_blocks_the_spot_but_not_the_way() -> void:
	var state := battle()
	var tank := state.add_unit(0, unit_def(&"m1a2_sepv3"), Vector2.ZERO)
	var wreck := state.add_unit(1, unit_def(&"t72b3"), Vector2(50, 0))
	var squad := state.add_unit(1, unit_def(&"ru_motor_rifle"), Vector2(0, 100))
	wreck.hp = 0
	squad.hp = 0
	var rules := PlacementRules.for_unit(state, tank)
	assert_eq(rules.problem(Vector2(50, 0)), PlacementRules.WRECK)
	assert_eq(rules.problem(Vector2(50, 12)), &"")
	assert_eq(rules.problem(Vector2(0, 100)), &"", "a squad leaves nothing")
	var through := Movement.route(state, tank, Vector2(80, 0), tank.move_budget_left)
	assert_eq((through["path"] as PackedVector2Array).size(), 2)
	var onto := Movement.route(state, tank, Vector2(50, 0), tank.move_budget_left)
	_near((onto["path"] as PackedVector2Array)[-1].distance_to(wreck.position), 12.0, 0.1)


func test_a_company_battle_knows_no_trees_or_houses() -> void:
	var state := battle(false)
	var tank := state.add_unit(0, unit_def(&"m1a2_sepv3"), Vector2.ZERO)
	for p: Vector2 in [HOUSE.get_center(), POND.get_center(), Vector2(ROW_X, 0)]:
		var path: PackedVector2Array = Movement.route(state, tank, p, tank.move_budget_left)["path"]
		assert_eq(path[-1], p)


# --- deployment by hand -------------------------------------------------------------------------


func test_deployment_names_the_obstacle() -> void:
	var state := battle()
	var tank := state.add_unit(0, unit_def(&"m1a2_sepv3"), Vector2.ZERO)
	state.add_unit(0, unit_def(&"m1a2_sepv3"), Vector2(150, 60))
	state.add_unit(1, unit_def(&"t72b3"), Vector2(-1200, 0))
	assert_eq(BeginDeploymentCommand.new([0] as Array[int]).validate(state), "")
	BeginDeploymentCommand.new([0] as Array[int]).apply(state)
	var cases := {
		POND.get_center(): "water",
		HOUSE.get_center(): "buildings",
		Vector2(ROW_X, 0): "trees",
		Vector2(20, 20): "",
	}
	for p: Vector2 in cases:
		assert_eq(Deployment.problem(state, tank, p), cases[p], "%s" % p)
		assert_eq(DeployUnitCommand.new(tank.id, p, 0.0).validate(state), cases[p])
	var place: Variant = Deployment.nearest_valid(state, tank, HOUSE.get_center())
	assert_eq(Deployment.problem(state, tank, place), "")


# --- AI ----------------------------------------------------------------------------------------


func test_ai_positions_are_valid_moves() -> void:
	var grid := Fixtures.plains_grid(5)
	for c in grid.coords():
		if c.x > 0:
			grid.set_terrain(c, Terrain.Type.FOREST)
	var state := battle(true, grid)
	var tank := state.add_unit(0, unit_def(&"m1a2_sepv3"), Vector2.ZERO)
	state.add_unit(1, unit_def(&"t72b3"), Vector2(-900, 0))
	var profile := AiProfile.new()
	var positions := AiPositions.new(
		state, tank, tank.move_budget_left, AiGround.new(state.map, profile), profile
	)
	var found := positions.candidates(PackedVector3Array(), [Vector2(300, 100)], 100.0)
	assert_true(found.size() > 10)
	for p in found:
		if p != tank.position:
			assert_eq(MoveUnitCommand.new(tank.id, p).validate(state), "", "%s" % p)
			assert_eq(Movement.stand_problem(state, tank, p), "", "%s is free itself" % p)


## Trees along the edge of an objective and better cover just outside it: a spot shifted out of the
## objective would not hold it.
func test_the_ai_is_not_shifted_out_of_an_objective() -> void:
	var grid := Fixtures.plains_grid(5)
	var wood := Vector2i(1, 0)
	grid.set_terrain(wood, Terrain.Type.FOREST)
	var way := Fixtures.at(wood).normalized()
	var edge := 0.0
	while Fixtures.hex(way * edge) != wood:
		edge += 1.0
	var side := way.orthogonal() * 20.0
	var row := PackedVector2Array([way * edge - side, way * edge + side])
	var rows: Array[PackedVector2Array] = [row]
	var made := TacticalMap.from_grid(
		grid, null, TacticalSpace.DEFAULT_METRES_PER_UNIT, null, PackedVector2Array(), rows
	)
	var state := GameState.new(made, 2, 1)
	state.vehicle_level = true
	var radius: float = state.objectives.radius_m
	var goal := way * (edge - 0.98 * radius)
	var tank := state.add_unit(0, unit_def(&"m1a2_sepv3"), goal - way * 300.0)
	tank.move_budget_left = Fixtures.budget(5)
	var ai := AiPlayer.new()
	var positions := AiPositions.new(
		state, tank, tank.move_budget_left, AiGround.new(made, ai.profile), ai.profile
	)
	var chosen: Vector2 = ai._into_goal(state, positions, goal)
	assert_true(chosen.distance_to(goal) <= radius, "%.1f m" % chosen.distance_to(goal))


func test_the_ground_does_not_keep_its_map_alive() -> void:
	var made := map()
	assert_true(PlacementRules.of_map(made).is_clear(Vector2(20, 0), 6.0))
	var kept: WeakRef = weakref(made)
	made = null
	assert_true(kept.get_ref() == null, "TacticalMap and its StandingGround refer to each other")
