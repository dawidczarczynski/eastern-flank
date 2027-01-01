extends TestCase
## BattleMinimap (TASK-346d): the frame, what it shows and how often it is drawn, clicks. The look
## is checked by screenshot.

const Fixtures := preload("res://tests/fixtures.gd")

var _map: BattleMinimap
var _grid: HexGrid
var _bounds: Rect2
var _state: GameState
var _knowledge: BattleKnowledge


func before_each() -> void:
	_grid = Fixtures.plains_grid(20)
	var centers: Array[Vector3] = []
	for c in _grid.coords():
		centers.append(Hex.to_world(c, 1.0))
	_bounds = CameraMath.map_bounds(centers, 1.0)
	_state = Fixtures.battle(_grid)
	_state.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(0, 0)))
	_state.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(2, 0)))
	_state.add_unit(1, Fixtures.infantry(), Fixtures.at(Vector2i(6, 0)))
	_knowledge = BattleKnowledge.new(0)
	_map = BattleMinimap.new()
	_map.setup_map(_grid, LandCover.from_grid(_grid), _bounds)
	_show()


func after_each() -> void:
	_map.free()


func _world(p: Vector2) -> Vector3:
	return BattleCursor.world_of(_state, p, 1.0)


func _show(selected := -1) -> void:
	_map.show_state(_state, _knowledge, [selected] as Array[int], _world)


func _click(at: Vector2, pressed := true) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = at
	_map._gui_input(event)


func test_the_corner_map_is_framed_on_units_and_goals() -> void:
	var frame := _map.frame()
	assert_true(_bounds.encloses(frame.grow(-0.01)) and frame.size.x < _bounds.size.x)
	for unit in _state.living_units():
		var at := _world(unit.position)
		assert_true(frame.has_point(Vector2(at.x, at.z)))
	assert_eq(_map._shown_size(), BattleMinimap.SMALL)
	_state.set_objectives(Fixtures.objectives(0, [Vector2i(-15, 0)], [1], []))
	_show()
	assert_true(_map.frame().position.x < frame.position.x, "a goal far away widens it")


func test_the_big_map_shows_everything_and_the_key_brings_the_frame_back() -> void:
	var frame := _map.frame()
	_map.toggle_big()
	assert_eq(_map.frame(), _bounds)
	assert_eq(_map._shown_size().x, BattleMinimap.BIG_WIDTH)
	_click(_map.button_rect().get_center())
	assert_eq(_map.frame(), frame)


func test_nothing_is_drawn_again_without_a_change() -> void:
	var before := _map.redraws()
	_show()
	_map.set_camera(_bounds.get_center(), 0.3, 12.0, 0.9, 40.0, 0.4, 1.6)
	_map.set_camera(_bounds.get_center(), 0.9, 5.0, 0.9, 40.0, 0.4, 1.6)
	assert_eq(_map.redraws(), before, "neither land nor units for the camera")
	_state.units_of(0)[1].position += Vector2(30, 0)
	_show()
	assert_eq(_map.redraws(), before + Vector2i(0, 1), "a small step keeps the land")
	_map.select([_state.units_of(0)[0].id] as Array[int])
	_map.select([_state.units_of(0)[0].id] as Array[int])
	assert_eq(_map.redraws(), before + Vector2i(0, 2))


func test_a_hidden_enemy_is_not_on_the_map_and_does_not_move_the_frame() -> void:
	var enemy := _state.units_of(1)[0]
	assert_true(_map.unit_point(enemy.id) != Vector2(-1, -1))
	_knowledge.enemy_hidden = true
	enemy.position = Fixtures.at(Vector2i(-18, 0))
	var other := BattleMinimap.new()
	other.setup_map(_grid, LandCover.from_grid(_grid), _bounds)
	other.show_state(_state, _knowledge, [] as Array[int], _world)
	var frame := other.frame()
	assert_eq(other.unit_point(enemy.id), Vector2(-1, -1))
	enemy.position = Fixtures.at(Vector2i(18, 0))
	other.show_state(_state, _knowledge, [] as Array[int], _world)
	assert_eq(other.frame(), frame)
	assert_eq(other.redraws().y, other.redraws().y)
	other.free()


func test_a_click_on_a_unit_takes_it_and_on_the_ground_moves_the_camera() -> void:
	var units: Array[int] = []
	var places: Array = []
	_map.unit_chosen.connect(func(id: int) -> void: units.append(id))
	_map.navigate.connect(func(world: Vector2, live: bool) -> void: places.append([world, live]))
	var own := _state.units_of(0)[0]
	_click(_map.unit_point(own.id) + Vector2(3, 0))
	assert_eq([units, places.size()], [[own.id] as Array[int], 0])
	var ground := Vector2(40, 150)
	_click(ground)
	assert_eq(places.size(), 1)
	assert_true(_map.map_point(places[0][0]).distance_to(ground) < 0.5)
	assert_false(places[0][1], "a click eases")
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(60, 150)
	_map._gui_input(motion)
	assert_true(places[1][1], "a drag is live")
	_click(ground, false)
	_map._gui_input(motion)
	assert_eq(places.size(), 2, "no navigation after the release")


func test_wheel_zooms_and_north_turns_the_view() -> void:
	var notches: Array[float] = []
	var north := [false]
	_map.zoom_notch.connect(func(n: float) -> void: notches.append(n))
	_map.north_pressed.connect(func() -> void: north[0] = true)
	for button: MouseButton in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var wheel := InputEventMouseButton.new()
		wheel.button_index = button
		wheel.pressed = true
		wheel.position = Vector2(100, 100)
		_map._gui_input(wheel)
	assert_eq(notches, [-1.0, 1.0] as Array[float])
	_click(BattleMinimap.NORTH.get_center())
	assert_true(north[0])


func test_outline_of_the_deployment_area() -> void:
	_map.set_outline(PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN]))
	assert_true(_map.has_outline())
	_map.set_outline(PackedVector2Array())
	assert_false(_map.has_outline())


func test_roads_and_buildings_are_baked_into_one_picture() -> void:
	var k := MapScale.metres_per_unit
	var roads := RoadGeometry.new()
	roads.run_way_ids = PackedInt64Array([1])
	roads.run_starts = PackedInt32Array([0])
	roads.run_sizes = PackedInt32Array([2])
	roads.run_classes = PackedInt32Array([1])
	roads.run_surfaces = PackedInt32Array([0])
	roads.run_widths = PackedFloat32Array([6.0])
	roads.run_width_sources = PackedByteArray([0])
	roads.run_flags = PackedInt32Array([0])
	roads.run_layers = PackedInt32Array([0])
	roads.run_points = PackedVector2Array(
		[Vector2(_bounds.position.x * k, 0.0), Vector2(_bounds.end.x * k, 0.0)]
	)
	var low := _bounds.get_center() * k + Vector2(200, 900)
	var ring := Fixtures.rect_ring(low, low + Vector2(150, 150))
	var houses := Fixtures.building_geometry([[ring]])
	var size := BattleMinimapBake.size_for(_bounds)
	var pixels := BattleMinimapBake.draw(roads, houses, null, _bounds, size)
	var image := Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, pixels)
	var row := int(size.y * -_bounds.position.y / _bounds.size.y)
	for x: int in [10, size.x / 2, size.x - 10]:
		assert_true(image.get_pixel(x, row).a > 0.9, "road at %d" % x)
	var at := ((low + Vector2(75, 75)) / k - _bounds.position) / _bounds.size * Vector2(size)
	assert_true(image.get_pixelv(Vector2i(at)).is_equal_approx(BattleMinimapBake.BUILDING))
	assert_eq(image.get_pixel(5, 5).a, 0.0)
