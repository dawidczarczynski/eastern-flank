extends TestCase
## BattleMinimap (TASK-280): feeding, input -> signals, collapse. Drawing is checked by screenshot.

const Fixtures := preload("res://tests/fixtures.gd")

var _map: BattleMinimap
var _grid: HexGrid
var _bounds: Rect2


func before_each() -> void:
	_grid = Fixtures.plains_grid(3)
	var centers: Array[Vector3] = []
	for c in _grid.coords():
		centers.append(Hex.to_world(c, 1.0))
	_bounds = CameraMath.map_bounds(centers, 1.0)
	_map = BattleMinimap.new()
	_map.setup_map(_grid, LandCover.from_grid(_grid), _bounds, 1.0, 0)


func after_each() -> void:
	_map.free()


func _click(at: Vector2, pressed := true) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = at
	return e


func _map_point(fx: float, fy: float) -> Vector2:
	var box := _map._map_box()
	var area := _map.area()
	return box.position + area.position + area.size * Vector2(fx, fy)


func test_bake_is_fast_and_sized_to_the_letterbox() -> void:
	assert_true(_map.bake_ms() < 50.0)
	var area := _map.area()
	assert_true(area.size.x <= BattleMinimap.MAP_SIZE.x and area.size.y <= BattleMinimap.MAP_SIZE.y)
	assert_true(absf(area.size.x / area.size.y - _bounds.size.x / _bounds.size.y) < 0.02)


func test_click_on_the_map_emits_a_clamped_target() -> void:
	var got: Array = []
	_map.navigate.connect(func(world: Vector2, live: bool) -> void: got.append([world, live]))
	_map._gui_input(_click(_map_point(0.5, 0.5)))
	assert_eq(got.size(), 1)
	assert_true((got[0][0] as Vector2).distance_to(_bounds.get_center()) < 0.5)
	assert_false(got[0][1], "a click eases")
	var motion := InputEventMouseMotion.new()
	motion.position = _map_point(0.0, 0.0)
	_map._gui_input(motion)
	assert_eq(got.size(), 2)
	assert_true(got[1][1], "a drag is live")
	assert_true(_bounds.grow(-CameraRig.CLAMP_MARGIN + 0.01).has_point(got[1][0]))
	_map._gui_input(_click(_map_point(0.5, 0.5), false))
	_map._gui_input(motion)
	assert_eq(got.size(), 2, "no navigation after the release")


func test_wheel_zooms_one_notch_and_right_button_does_nothing() -> void:
	var notches: Array[float] = []
	_map.zoom_notch.connect(func(n: float) -> void: notches.append(n))
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = _map_point(0.5, 0.5)
	_map._gui_input(wheel)
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	_map._gui_input(wheel)
	assert_eq(notches, [-1.0, 1.0])
	var right := _click(_map_point(0.5, 0.5))
	right.button_index = MOUSE_BUTTON_RIGHT
	var fired := [0]
	_map.navigate.connect(func(_w: Vector2, _l: bool) -> void: fired[0] += 1)
	_map._gui_input(right)
	assert_eq(fired[0], 0)


func test_end_caps_zoom_and_disable_at_the_limits() -> void:
	var notches: Array[float] = []
	_map.zoom_notch.connect(func(n: float) -> void: notches.append(n))
	_map.set_zoom_view(1000.0, 500.0, 26.0, 6640.0, 250.0)
	_map._gui_input(_click(_map._plus_rect().get_center()))
	_map._gui_input(_click(_map._minus_rect().get_center()))
	assert_eq(notches, [-1.0, 1.0])
	_map.set_zoom_view(26.0, 10.0, 26.0, 6640.0, 250.0)
	_map._gui_input(_click(_map._plus_rect().get_center()))
	assert_eq(notches.size(), 2, "+ is disabled at MIN")
	_map.set_zoom_view(6640.0, 3000.0, 26.0, 6640.0, 250.0)
	_map._gui_input(_click(_map._minus_rect().get_center()))
	assert_eq(notches.size(), 2, "- is disabled at MAX")


func test_round_controls_emit_their_signals() -> void:
	var fired: Array[String] = []
	_map.north_pressed.connect(func() -> void: fired.append("north"))
	_map.reset_pressed.connect(func() -> void: fired.append("reset"))
	var box := _map._map_box().position
	_map._gui_input(_click(box + _map._north_centre()))
	_map._gui_input(_click(box + _map._home_centre()))
	assert_eq(fired, ["north", "reset"])


func test_only_the_frame_takes_the_mouse() -> void:
	assert_eq(_map.mouse_filter, Control.MOUSE_FILTER_STOP)
	assert_true(_map._has_point(_map._map_box().get_center()))
	assert_true(_map._has_point(Vector2(5, 3)), "the amber header tab is the hide button")
	assert_false(_map._has_point(Vector2(BattleMinimap.WIDTH * 0.5, 3)))
	assert_false(_map._has_point(Vector2(BattleMinimap.WIDTH + 5.0, 100.0)))
	for child in _map.get_children():
		assert_eq((child as Control).mouse_filter, Control.MOUSE_FILTER_IGNORE)


func test_collapse_slides_the_block_out_to_the_right() -> void:
	var full := _map.block_size()
	assert_eq(_map.slide_progress(), 0.0)
	_map.toggle_collapsed()
	assert_true(_map.collapsed)
	assert_eq(_map.block_size(), full, "the block keeps its size, it only moves")
	_map.advance_slide(BattleMinimap.SLIDE_SECONDS * 0.5)
	var half := _map.slide_progress()
	assert_true(half > 0.5 and half < 1.0, "ease out: more than half way after half the time")
	_map.advance_slide(1.0)
	assert_eq(_map.slide_progress(), 1.0)
	assert_true(_map.offset_left >= 0.0, "fully past the right screen edge")
	_map.toggle_collapsed()
	_map.advance_slide(1.0)
	assert_eq(_map.slide_progress(), 0.0)
	assert_eq(_map.offset_right, -BattleMinimap.RIGHT)


func test_handle_takes_the_mouse_only_when_collapsed() -> void:
	var inside := _map.handle_rect().get_center()
	assert_false(_map._has_point(inside), "no handle while the block is out")
	_map.toggle_collapsed()
	_map.advance_slide(1.0)
	assert_true(_map._has_point(inside))
	assert_false(_map._has_point(_map._map_box().get_center()), "the hidden block takes nothing")
	assert_false(_map._has_point(inside + Vector2(-60, 0)))
	assert_eq(_map._item_at(inside), &"handle")


func test_handle_geometry_is_a_narrow_tab_at_the_edge_mid_height() -> void:
	var rect := _map.handle_rect()
	assert_eq(rect.size, BattleMinimap.HANDLE_SIZE)
	assert_eq(rect.end.x, 0.0, "the handle sits against the block's left side = the screen edge")
	assert_true(absf(rect.get_center().y - _map.block_size().y * 0.5) < 1.0)


func test_clicking_the_handle_or_hide_button_toggles() -> void:
	var hide := _map.hide_rect().get_center()
	assert_true(_map._has_point(hide), "the header's hide button takes the mouse")
	assert_eq(_map._item_at(hide), &"hide")
	_map._press(hide)
	assert_true(_map.collapsed)
	_map.advance_slide(1.0)
	_map._press(_map.handle_rect().get_center())
	assert_false(_map.collapsed)


func test_the_whole_amber_header_tab_hides_the_map() -> void:
	var rect := _map.hide_rect()
	assert_eq(rect.position, Vector2.ZERO, "the hide target starts at the tab's left edge")
	assert_true(rect.size.x > 80.0, "the whole MAP · ZOOM tab is the target, not a tiny glyph")
	assert_eq(_map._item_at(Vector2(4, rect.size.y * 0.5)), &"hide", "the tab's left end hides too")
	assert_eq(_map._item_at(Vector2(_map.WIDTH - 4.0, 4.0)), &"", "the meta text is not a button")


func test_clickable_parts_show_the_pointing_hand() -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = _map.hide_rect().get_center()
	_map._gui_input(motion)
	assert_eq(_map.mouse_default_cursor_shape, Control.CURSOR_POINTING_HAND, "header tab")
	motion.position = _map._map_box().get_center()
	_map._gui_input(motion)
	assert_eq(_map.mouse_default_cursor_shape, Control.CURSOR_POINTING_HAND, "map")
	motion.position = Vector2(BattleMinimap.WIDTH - 4.0, 4.0)
	_map._gui_input(motion)
	assert_eq(
		_map.mouse_default_cursor_shape, Control.CURSOR_ARROW, "the meta text is not clickable"
	)


func test_handle_label_is_translated() -> void:
	assert_eq(_map.handle_label(), tr("MAP").to_upper())


func test_camera_feed_builds_a_four_corner_footprint() -> void:
	_map.set_camera(_bounds.get_center(), 0.3, 12.0, 0.9, 40.0, 0.4, 1.6)
	assert_eq(_map.footprint_world().size(), 4)


func test_roads_are_rasterised_on_a_worker_and_applied() -> void:
	var roads := RoadGeometry.new()
	var a := Vector2(MapScale.metres_per_unit * _bounds.position.x, 0.0)
	var b := Vector2(MapScale.metres_per_unit * _bounds.end.x, 0.0)
	roads.run_way_ids = PackedInt64Array([1])
	roads.run_starts = PackedInt32Array([0])
	roads.run_sizes = PackedInt32Array([2])
	roads.run_classes = PackedInt32Array([1])
	roads.run_surfaces = PackedInt32Array([0])
	roads.run_widths = PackedFloat32Array([6.0])
	roads.run_width_sources = PackedByteArray([0])
	roads.run_flags = PackedInt32Array([0])
	roads.run_layers = PackedInt32Array([0])
	roads.run_points = PackedVector2Array([a, b])
	_grid.set_roads(roads)
	var map := BattleMinimap.new()
	map.setup_map(_grid, LandCover.from_grid(_grid), _bounds, 1.0, 0)
	var waited := 0
	while map._road_task >= 0 and waited < 200:
		OS.delay_msec(10)
		map._poll_roads()
		waited += 1
	assert_true(map._roads_rect.texture != null)
	var image := map._roads_rect.texture.get_image()
	var row := int(map.area().size.y * (0.0 - _bounds.position.y) / _bounds.size.y)
	var lit := 0
	for x in image.get_width():
		if image.get_pixel(x, row).a > 0.1:
			lit += 1
	assert_true(lit > image.get_width() / 2, "the road line is drawn across the map")
	map.free()


func _unit(id: int, owner: int, coord: Vector2i) -> Unit:
	return Unit.new(id, owner, Fixtures.infantry(), Fixtures.at(coord))


func _state(units: Array[Unit]) -> GameState:
	var state := Fixtures.battle(_grid)
	for u in units:
		state.units[u.id] = u
	return state


func test_a_new_hostile_unit_pulses_and_the_pulse_ends() -> void:
	var own := _unit(1, 0, Vector2i(0, 0))
	var foe := _unit(2, 1, Vector2i(1, 0))
	_map.set_units(_state([own, foe]), -1)
	assert_eq(_map.pulse_count(), 0, "the first population is not a contact")
	var extra := _unit(3, 1, Vector2i(0, 1))
	_map.set_units(_state([own, foe, extra]), -1)
	assert_eq(_map.pulse_count(), 1)
	_map._process(BattleMinimap.PULSE_SECONDS + 0.1)
	assert_eq(_map.pulse_count(), 0)


func test_unit_point_follows_the_unit_and_the_selection_is_kept() -> void:
	var own := _unit(1, 0, Vector2i(0, 0))
	_map.set_units(_state([own]), 1)
	var first := _map.unit_point(1)
	assert_true(first.x >= 0.0)
	assert_eq(_map._selected, 1)
	own.position = Fixtures.at(Vector2i(2, 0))
	_map.set_units(_state([own]), 1)
	assert_true(_map.unit_point(1).x > first.x, "the square moved east")
	assert_eq(_map.unit_point(99), Vector2(-1, -1))
