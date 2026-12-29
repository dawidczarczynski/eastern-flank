extends TestCase
## Deployment (TASK-208): an area plus a spacing instead of tiles, and every unit starts where it
## may stand. Also the tile bridge of the view: what it offers is a valid move.

const Fixtures := preload("res://tests/fixtures.gd")
const Tiles := preload("res://tests/battle_tiles.gd")


func test_first_free_keeps_the_spacing_and_the_order() -> void:
	var area: Array[Vector2] = [Vector2(0, 0), Vector2(100, 0), Vector2(200, 0)]
	var taken: Array[Vector2] = [Vector2(20, 0)]
	assert_eq(Deployment.first_free(area, taken, 80.0), Vector2(100, 0))
	assert_eq(Deployment.first_free(area, taken, 180.0), Vector2(200, 0))
	assert_eq(Deployment.first_free(area, taken, 500.0), null)


func test_nearest_free_goes_round_the_anchor_on_open_ground() -> void:
	var grid := Fixtures.plains_grid(3)
	for c in grid.coords():
		if c.y < 0:
			grid.set_terrain(c, Terrain.Type.WATER)
	var map := TacticalMap.from_grid(grid)
	var taken: Array[Vector2] = [Vector2.ZERO]
	for i in 8:
		var p: Vector2 = Deployment.nearest_free(map, Vector2.ZERO, taken, 100.0)
		assert_true(Deployment.is_ground(map, p), "%s on land" % p)
		assert_true(Deployment.is_free(p, taken, 100.0), "%s has room" % p)
		assert_true(p.length() < 250.0, "%s stays near" % p)
		taken.append(p)


func test_every_unit_of_the_default_battle_starts_where_it_may_stand() -> void:
	for vehicle_level: bool in [false, true]:
		var setup := Scenario.suwalki_battle_setup(5)
		setup.vehicle_level = vehicle_level
		var state := Scenario.from_setup(setup)
		for unit in state.living_units():
			var problem := Movement.stand_problem(state, unit, unit.position)
			assert_eq(problem, "", "unit %d (%s)" % [unit.id, vehicle_level])


func test_units_start_facing_the_enemy_side() -> void:
	var state := Scenario.suwalki_battle(5)
	for unit in state.living_units():
		var east := TacticalSpace.facing_vector(unit.facing).x
		assert_true(east > 0.0 if unit.owner_id == 0 else east < 0.0, "unit %d" % unit.id)


func test_every_tile_the_bridge_offers_is_a_valid_move() -> void:
	var state := Fixtures.battle(Fixtures.mixed_map(3), 2, 1)
	var unit: Unit = null
	for c in state.map.grid().coords():
		if state.map.grid().get_terrain(c) == Terrain.Type.PLAINS and c.y == 4:
			unit = state.add_unit(0, Fixtures.infantry(), Fixtures.at(c))
			break
	state.add_unit(0, Fixtures.infantry(), unit.position + Vector2(130, 0))
	var reach := Tiles.reachable(state, unit, unit.move_budget_left)
	assert_true(reach.size() > 3)
	for c: Vector2i in reach:
		var command := MoveUnitCommand.new(unit.id, Tiles.centre(state, c))
		assert_eq(command.validate(state), "", "tile %s" % c)
