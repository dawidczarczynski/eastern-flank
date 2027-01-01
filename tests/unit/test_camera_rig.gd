extends TestCase

var _rig: CameraRig


func before_each() -> void:
	_rig = CameraRig.new()


func after_each() -> void:
	_rig.free()


func _wheel(button: MouseButton, ctrl: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	event.ctrl_pressed = ctrl
	_rig._unhandled_input(event)


func test_ctrl_wheel_tilts_without_zooming() -> void:
	var distance := _rig.distance()
	_wheel(MOUSE_BUTTON_WHEEL_UP, true)
	assert_true(_rig.pitch_offset() < 0.0, "wheel up tilts to the horizon")
	assert_eq(_rig.distance(), distance)
	_wheel(MOUSE_BUTTON_WHEEL_DOWN, true)
	_wheel(MOUSE_BUTTON_WHEEL_DOWN, true)
	assert_true(_rig.pitch_offset() > 0.0, "wheel down tilts to top-down")
	assert_eq(_rig.distance(), distance)


func test_plain_wheel_zooms_without_tilting() -> void:
	var distance := _rig.distance()
	_wheel(MOUSE_BUTTON_WHEEL_UP, false)
	assert_true(_rig.distance() < distance, "wheel up zooms in")
	assert_eq(_rig.pitch_offset(), 0.0)


func test_tilt_is_clamped() -> void:
	for i in 50:
		_wheel(MOUSE_BUTTON_WHEEL_UP, true)
	assert_eq(_rig.pitch_offset(), -CameraMath.PITCH_OFFSET_LIMIT)


func test_home_resets_the_offset_smoothly() -> void:
	for i in 4:
		_wheel(MOUSE_BUTTON_WHEEL_DOWN, true)
	var start := _rig.pitch_offset()
	var key := InputEventKey.new()
	key.keycode = KEY_HOME
	key.pressed = true
	_rig._unhandled_input(key)
	_rig._process(0.02)
	assert_true(_rig.pitch_offset() > 0.0 and _rig.pitch_offset() < start, "easing, not a jump")
	for i in 20:
		_rig._process(0.02)
	assert_eq(_rig.pitch_offset(), 0.0)


func _elevation() -> float:
	var offset := _rig._clear_offset(Vector3.UP * CameraRig.TARGET_HEIGHT)
	return asin(offset.y / offset.length())


func test_negative_offset_lowers_the_camera_with_a_ground_query() -> void:
	_rig.set_ground_query(func(_x: float, _z: float) -> float: return 0.0)
	_rig.set_view(Vector2.ZERO, 0.0, 12.0)
	var base := _elevation()
	_rig.set_pitch_offset(-0.3)
	assert_true(_elevation() < base - 0.2, "lower than %s: %s" % [base, _elevation()])
	_rig.set_pitch_offset(0.3)
	assert_true(_elevation() > base + 0.2, "higher")


func test_home_is_cancelled_by_other_tilt_input() -> void:
	for i in 4:
		_wheel(MOUSE_BUTTON_WHEEL_DOWN, true)
	_home(false)
	_rig._process(0.02)
	var mid := _rig.pitch_offset()
	_wheel(MOUSE_BUTTON_WHEEL_UP, true)
	var after_wheel := _rig.pitch_offset()
	_rig._process(0.1)
	assert_eq(_rig.pitch_offset(), after_wheel, "no further easing")
	assert_true(after_wheel < mid)


func test_home_echo_is_ignored() -> void:
	_wheel(MOUSE_BUTTON_WHEEL_DOWN, true)
	var before := _rig.pitch_offset()
	_home(true)
	_rig._process(0.05)
	assert_eq(_rig.pitch_offset(), before)


func test_middle_drag_stops_when_the_release_was_lost() -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_MIDDLE
	press.pressed = true
	_rig._unhandled_input(press)
	# The real Input state says the middle button is not held, so the motion must not tilt.
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(0, 20)
	_rig._unhandled_input(motion)
	assert_eq(_rig.pitch_offset(), 0.0)


func _home(echo: bool) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_HOME
	key.pressed = true
	key.echo = echo
	_rig._unhandled_input(key)


func test_min_distance_override_lets_set_view_go_closer() -> void:
	_rig.set_view(Vector2.ZERO, 0.0, 0.1)
	assert_eq(_rig.distance(), CameraMath.MIN_DISTANCE, "clamped without the override")
	_rig.set_min_distance_override(0.08)
	_rig.set_view(Vector2.ZERO, 0.0, 0.1)
	assert_eq(_rig.distance(), 0.1)
	_rig.set_view(Vector2.ZERO, 0.0, 0.05)
	assert_eq(_rig.distance(), 0.08)


func test_wheel_zooms_in_from_the_default_to_the_minimum() -> void:
	assert_eq(_rig.distance(), CameraRig.DEFAULT_DISTANCE)
	var notches := 0
	while _rig.distance() > CameraMath.MIN_DISTANCE and notches < 100:
		_wheel(MOUSE_BUTTON_WHEEL_UP, false)
		notches += 1
	assert_eq(_rig.distance(), CameraMath.MIN_DISTANCE)
	assert_true(notches <= 23, "%d notches from the default" % notches)  # 24 -> 25 m


# TASK-227: the camera position stays within the backdrop ring, even at the widest zoom looking
# inwards from a corner and with the tilt at the horizon.
func test_camera_position_stays_over_the_ring_at_the_widest_zoom() -> void:
	var bounds := Rect2(0, 0, 50, 36)
	_rig.set_bounds(bounds)
	var grown := bounds.grow(CameraRig.POSITION_REACH + 0.01)
	_rig.set_pitch_offset(-0.3)
	for i in 8:
		var yaw := TAU * float(i) / 8.0
		_rig.set_view(Vector2(50, 36), yaw, CameraMath.MAX_DISTANCE)
		var offset := _rig._clear_offset(Vector3.UP * CameraRig.TARGET_HEIGHT)
		var cam := _rig.target() + Vector2(offset.x, offset.z)
		assert_true(grown.has_point(cam), "camera %s outside %s at yaw %s" % [cam, grown, yaw])


func _mouse(button: MouseButton, pressed: bool, at: Vector2, shift := false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.shift_pressed = shift
	event.position = at
	_rig._unhandled_input(event)


func _motion(at: Vector2, relative: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.relative = relative
	_rig._unhandled_input(event)


## TASK-082: a RMB press-release under the drag threshold is a click (the orders menu opens on
## it); beyond the threshold it rotates the camera and no click follows.
func test_rmb_click_versus_drag() -> void:
	var clicks: Array[MouseButton] = []
	_rig.clicked.connect(func(_at: Vector2, button: MouseButton) -> void: clicks.append(button))
	var yaw := _rig.yaw()
	_mouse(MOUSE_BUTTON_RIGHT, true, Vector2(400, 300))
	_motion(Vector2(402, 301), Vector2(2, 1))  # within the threshold
	_mouse(MOUSE_BUTTON_RIGHT, false, Vector2(402, 301))
	assert_eq(clicks, [MOUSE_BUTTON_RIGHT] as Array[MouseButton])
	assert_eq(_rig.yaw(), yaw)
	_mouse(MOUSE_BUTTON_RIGHT, true, Vector2(400, 300))
	_motion(Vector2(440, 300), Vector2(40, 0))  # a drag
	assert_true(_rig.is_dragging())
	_mouse(MOUSE_BUTTON_RIGHT, false, Vector2(440, 300))
	assert_eq(clicks.size(), 1, "a drag is no click")
	assert_true(_rig.yaw() != yaw, "the drag rotated the camera")


## With a unit in hand (deployment) the plain buttons move and turn the map as always.
func test_plain_drags_stay_the_camera_s_while_a_tool_waits() -> void:
	var clicks: Array[MouseButton] = []
	_rig.clicked.connect(func(_at: Vector2, b: MouseButton) -> void: clicks.append(b))
	var tool := [0]
	_rig.tool_pressed.connect(func(_at: Vector2) -> void: tool[0] += 1)
	_rig.left_is_tool = true
	var before := _rig.position
	var yaw := _rig.yaw()
	_mouse(MOUSE_BUTTON_LEFT, true, Vector2(400, 300))
	_motion(Vector2(440, 300), Vector2(40, 0))
	_mouse(MOUSE_BUTTON_LEFT, false, Vector2(440, 300))
	assert_true(_rig.position.distance_to(before) > 0.0, "left moves the map")
	assert_eq(_rig.yaw(), yaw)
	_mouse(MOUSE_BUTTON_RIGHT, true, Vector2(400, 300))
	_motion(Vector2(440, 300), Vector2(40, 0))
	_mouse(MOUSE_BUTTON_RIGHT, false, Vector2(440, 300))
	assert_true(_rig.yaw() != yaw, "right turns it")
	assert_eq(clicks.size(), 0, "drags are no clicks")
	assert_eq(tool[0], 0, "no Shift: not the tool's")


## The deployment screen turns a unit with Shift and a held left button (TASK-210): the camera stays
## put and reports the button as a tool, the right button still clicks.
func test_the_left_button_can_belong_to_a_tool() -> void:
	var log: Array[String] = []
	_rig.tool_pressed.connect(func(at: Vector2) -> void: log.append("press %d" % at.x))
	_rig.tool_released.connect(func(at: Vector2) -> void: log.append("release %d" % at.x))
	_rig.clicked.connect(func(_at: Vector2, b: MouseButton) -> void: log.append("click %d" % b))
	_rig.left_is_tool = true
	var before := _rig.position
	_mouse(MOUSE_BUTTON_LEFT, true, Vector2(10, 0), true)
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(90, 0)
	motion.relative = Vector2(80, 0)
	_rig._unhandled_input(motion)
	_mouse(MOUSE_BUTTON_LEFT, false, Vector2(90, 0))
	_mouse(MOUSE_BUTTON_RIGHT, true, Vector2(90, 0))
	_mouse(MOUSE_BUTTON_RIGHT, false, Vector2(90, 0))
	assert_eq(log, ["press 10", "release 90", "click %d" % MOUSE_BUTTON_RIGHT] as Array[String])
	assert_eq(_rig.position, before)
