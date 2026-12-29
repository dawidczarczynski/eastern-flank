extends TestCase
## MapOverlays (TASK-211): the ground marks of the battle – reach, range, targets, aim – and that no
## tile shape is left.

const Fixtures := preload("res://tests/fixtures.gd")

static var _view: MapView
static var _state: GameState
static var _tank: Unit

var _overlays: MapOverlays


func assert_almost_eq(actual: float, expected: float, tolerance: float, message := "") -> void:
	assert_true(
		absf(actual - expected) <= tolerance, "%s: %s is not %s" % [message, actual, expected]
	)


func before_all() -> void:
	_state = Fixtures.battle(Fixtures.plains_grid(3), 2, 1)
	_tank = _state.add_unit(0, Fixtures.generic_tank(), Fixtures.at(Vector2i.ZERO))
	_view = Fixtures.map_view(_state.map.grid())


func after_all() -> void:
	_view.free()
	_view = null
	_state = null
	_tank = null


func before_each() -> void:
	_overlays = MapOverlays.new()
	_overlays.units_per_metre = 1.0 / _state.map.metres_per_unit
	_overlays.setup(_view.terrain().lattice)


func after_each() -> void:
	_overlays.free()


func _sheet(sheet_name: String) -> GroundSheet:
	return _overlays.get_node(sheet_name)


func _area() -> NavArea:
	return Movement.reachable(_state, _tank, MovementRules.shipped().budget_of(1))


func _show_range(definition: UnitDefinition) -> void:
	_overlays.show_range(
		_tank.position,
		RangeOverlayModel.build(definition),
		SightLines.of_state(_state),
		_state.smoke_zones(),
		_state.map.bounds_m
	)


func test_the_battle_view_has_no_tile_shapes() -> void:
	assert_true(_view.chunks().layer(&"grid") == null)
	assert_false(_view.has_method("show_reach"))


func test_nothing_is_drawn_before_it_is_shown() -> void:
	for sheet_name: String in ["Reach", "Range", "Targets", "Aim"]:
		assert_false(_sheet(sheet_name).visible, sheet_name)


func test_the_height_texture_is_the_lattice() -> void:
	var lattice := _view.terrain().lattice
	var image := GroundSheet.height_texture(lattice).get_image()
	assert_eq(image.get_size(), lattice.cells + Vector2i.ONE)
	for cell: Vector2i in [Vector2i.ZERO, lattice.cells / 2, lattice.cells]:
		var p := lattice.origin + Vector2(cell) * TerrainLattice.STEP
		var expected := lattice.mesh_height_at(p.x, p.y)
		assert_almost_eq(
			maxf(image.get_pixelv(cell).r, TerrainSurface.WATER_SURFACE), expected, 1e-3, str(cell)
		)


func test_reach_covers_the_reached_ground() -> void:
	var area := _area()
	_overlays.show_reach(area)
	var sheet := _sheet("Reach")
	assert_true(sheet.visible)
	assert_true(sheet.multimesh.visible_instance_count > 0)
	var place := _tank.position * _overlays.units_per_metre
	assert_true(sheet.covered().has_point(place))
	_overlays.show_reach(null)
	assert_false(sheet.visible)


func test_range_draws_circles_in_world_units_and_the_sight_of_direct_fire() -> void:
	var tank := Fixtures.generic_tank()
	tank.min_range_m = 0
	tank.effective_range_m = 500
	tank.max_range_m = 750
	_show_range(tank)
	var material := _sheet("Range").material
	assert_almost_eq(
		float(material.get_shader_parameter(&"r_max")), 750.0 * _overlays.units_per_metre, 1e-4
	)
	_overlays.finish_sight()
	assert_true(material.get_shader_parameter(&"use_sight"))
	assert_true(_overlays.sight().is_done())
	var known := _overlays.sight()
	_overlays.clear_range()
	assert_false(_sheet("Range").visible)
	_show_range(tank)
	assert_eq(_overlays.sight(), known, "the same place again is not traced again")


func test_targets_and_aim_are_circles_at_exact_points() -> void:
	var at := Vector2(133.5, -71.25)
	_overlays.show_targets(
		[{"at": at, "radius_m": 100.0, "style": MapOverlays.Style.ATTACK}] as Array[Dictionary]
	)
	var material := _sheet("Targets").material
	assert_eq(material.get_shader_parameter(&"count"), 1)
	var circle: Vector4 = (material.get_shader_parameter(&"circles") as PackedVector4Array)[0]
	var place := at * _overlays.units_per_metre
	assert_almost_eq(circle.x, place.x, 1e-4)
	assert_almost_eq(circle.y, place.y, 1e-4)
	_overlays.show_aim(at, 125.0, false)
	var aim: Vector4 = (
		_sheet("Aim").material.get_shader_parameter(&"circles") as PackedVector4Array
	)[0]
	assert_eq(int(aim.w), MapOverlays.Style.AIM_BAD)
	_overlays.clear()
	assert_false(_sheet("Targets").visible)
	assert_false(_sheet("Aim").visible)


func test_a_band_alone_is_drawn() -> void:
	_overlays.show_targets(
		[] as Array[Dictionary], {"at": Vector2.ZERO, "min_m": 250, "max_m": 500}
	)
	assert_true(_sheet("Targets").visible)
	_overlays.show_targets([] as Array[Dictionary])
	assert_false(_sheet("Targets").visible)
