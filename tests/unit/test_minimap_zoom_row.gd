extends TestCase
## The zoom row above the battle minimap (TASK-360): the scale, the readout, buttons and dragging.

const CLOSEST := CameraMath.MIN_DISTANCE
const FARTHEST := CameraMath.MAX_DISTANCE

var _row: MinimapZoomRow
var _notches: Array[float] = []
var _asked: Array[float] = []


func before_each() -> void:
	_notches = []
	_asked = []
	_row = MinimapZoomRow.new()
	_row.zoom_notch.connect(func(n: float) -> void: _notches.append(n))
	_row.zoom_to.connect(func(d: float) -> void: _asked.append(d))
	_row.show_distance(MapScale.to_units(1900.0), CLOSEST, FARTHEST)


func after_each() -> void:
	_row.free()


func _mouse(at: Vector2, button := MOUSE_BUTTON_LEFT, pressed := true) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = at * HudSize.factor()
	_row._gui_input(event)


func _move(at: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at * HudSize.factor()
	_row._gui_input(event)


func test_the_line_runs_from_the_farthest_view_to_the_closest_in_equal_notches() -> void:
	assert_eq(ZoomScale.fraction(6500.0, 25.0, 6500.0), 0.0)
	assert_eq(ZoomScale.fraction(25.0, 25.0, 6500.0), 1.0)
	assert_eq(ZoomScale.fraction(9000.0, 25.0, 6500.0), 0.0)
	var near := ZoomScale.fraction(100.0, 25.0, 6500.0) - ZoomScale.fraction(125.0, 25.0, 6500.0)
	var far := ZoomScale.fraction(4000.0, 25.0, 6500.0) - ZoomScale.fraction(5000.0, 25.0, 6500.0)
	assert_true(near > 0.0 and absf(near - far) < 0.0001)
	var part := ZoomScale.fraction(640.0, 25.0, 6500.0)
	assert_true(absf(ZoomScale.distance_at(part, 25.0, 6500.0) - 640.0) < 0.1)


func test_the_distance_is_written_in_metres_then_kilometres() -> void:
	assert_eq(ZoomScale.text(25.0), "25 m")
	assert_eq(ZoomScale.text(640.4), "640 m")
	assert_eq(ZoomScale.text(999.0), "1.0 km")
	assert_eq(ZoomScale.text(6500.0), "6.5 km")
	assert_eq(_row.shown_text(), "1.9 km")


func test_buttons_and_wheel_zoom_one_notch() -> void:
	_mouse(MinimapZoomRow.FARTHER.get_center())
	_mouse(MinimapZoomRow.CLOSER.get_center())
	_mouse(Vector2(20, 10), MOUSE_BUTTON_WHEEL_UP)
	_mouse(Vector2(20, 10), MOUSE_BUTTON_WHEEL_DOWN)
	assert_eq(_notches, [1.0, -1.0, -1.0, 1.0] as Array[float])


func test_a_button_does_nothing_at_its_limit() -> void:
	_row.show_distance(CLOSEST, CLOSEST, FARTHEST)
	_mouse(MinimapZoomRow.CLOSER.get_center())
	assert_eq(_notches.size(), 0)
	_mouse(MinimapZoomRow.FARTHER.get_center())
	_row.show_distance(FARTHEST, CLOSEST, FARTHEST)
	_mouse(MinimapZoomRow.FARTHER.get_center())
	assert_eq(_notches, [1.0] as Array[float])


func test_click_and_drag_on_the_line_ask_for_a_distance() -> void:
	var y := MinimapZoomRow.LINE_Y
	var end := MinimapZoomRow.LINE_FROM + MinimapZoomRow.LINE_LENGTH
	_mouse(Vector2(MinimapZoomRow.LINE_FROM, y))
	_move(Vector2(end, y))
	_move(Vector2(end + 90.0, y))  # the mouse may leave the line while it drags
	assert_eq(_asked.size(), 3)
	assert_true(is_equal_approx(_asked[0], FARTHEST))
	assert_true(is_equal_approx(_asked[1], CLOSEST) and is_equal_approx(_asked[2], CLOSEST))
	_mouse(Vector2(end, y), MOUSE_BUTTON_LEFT, false)
	_move(Vector2(end, y))
	assert_eq(_asked.size(), 3, "no zoom after the release")


func test_it_is_drawn_again_only_when_the_distance_changes() -> void:
	var before := _row.redraws()
	_row.show_distance(MapScale.to_units(1900.0), CLOSEST, FARTHEST)
	assert_eq(_row.redraws(), before)
	_row.show_distance(MapScale.to_units(640.0), CLOSEST, FARTHEST)
	assert_eq(_row.redraws(), before + 1)


func test_the_row_keeps_to_the_right_edge_of_the_minimap() -> void:
	var map := BattleMinimap.new()
	map.apply_hud_size()
	var k := HudSize.factor()
	assert_eq(map.zoom_row.position, Vector2(0.0, -30.0) * k)
	assert_eq(map.zoom_row.size, MinimapZoomRow.SIZE * k)
	map.free()
