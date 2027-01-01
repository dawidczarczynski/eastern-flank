extends TestCase
## CameraRig.ease_to / zoom_step (TASK-280): the minimap's glide.

var _rig: CameraRig


func before_each() -> void:
	_rig = CameraRig.new()
	_rig.set_bounds(Rect2(-100, -100, 200, 200))
	_rig.set_view(Vector2.ZERO, 0.7, 10.0)


func after_each() -> void:
	_rig.free()


func _run(seconds: float) -> void:
	var steps := roundi(seconds / 0.05)
	for i in steps:
		_rig._process(0.05)


func test_glide_reaches_the_target_keeping_yaw_and_distance() -> void:
	_rig.ease_to(Vector2(30, -20))
	assert_true(_rig.is_easing())
	_run(0.35)
	assert_true(_rig.target().distance_to(Vector2(30, -20)) < 0.001)
	assert_eq(_rig.yaw(), 0.7)
	assert_eq(_rig.distance(), 10.0)
	assert_false(_rig.is_easing())


func test_set_target_and_drag_cancel_a_glide() -> void:
	_rig.ease_to(Vector2(30, 0))
	_rig.set_target(Vector2(5, 5))
	_run(0.35)
	assert_eq(_rig.target(), Vector2(5, 5))
	_rig.ease_to(Vector2(30, 0))
	_rig._press_button = MOUSE_BUTTON_LEFT
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(50, 0)
	_rig._dragging = true
	_rig._on_mouse_motion(motion)
	assert_false(_rig.is_easing())


func test_key_rotation_during_a_glide_is_kept() -> void:
	_rig.ease_to(Vector2(30, 0))
	_run(0.1)
	var before := _rig.yaw()
	_rig._rotate_by_key(1.0, 0.1)
	_run(0.35)
	assert_true(_rig.yaw() > before, "the glide no longer overwrites the turn")
	assert_true(absf(_rig.yaw() - (before + CameraRig.KEY_ROTATE_SPEED * 0.1)) < 0.001)
	assert_true(_rig.target().distance_to(Vector2(30, 0)) < 0.001)


func test_glide_with_yaw_takes_the_shortest_turn() -> void:
	_rig.set_view(Vector2.ZERO, 6.0, 10.0)  # 6.0 rad is just short of a full turn
	_rig.ease_to(Vector2.ZERO, 0.0)
	_run(0.1)
	assert_true(_rig.yaw() > 6.0, "turns up through 2 pi, not back down")
	_run(0.35)
	assert_true(absf(wrapf(_rig.yaw(), -PI, PI)) < 0.001)


func test_set_distance_is_clamped() -> void:
	_rig.set_distance(5.0)
	assert_eq(_rig.distance(), 5.0)
	_rig.set_distance(0.0)
	assert_eq(_rig.distance(), CameraMath.MIN_DISTANCE)
	_rig.set_distance(1e6)
	assert_eq(_rig.distance(), CameraMath.MAX_DISTANCE)


func test_zoom_step_is_clamped() -> void:
	_rig.zoom_step(-1000.0)
	assert_eq(_rig.distance(), DevTunables.camera_min_distance())
	_rig.zoom_step(1000.0)
	assert_eq(_rig.distance(), DevTunables.camera_max_distance())


func test_reset_view_restores_the_start_pose() -> void:
	_rig.remember_start_view()
	_rig.set_view(Vector2(40, -30), 6.0, 40.0)  # 6.0 rad: the shortest way back turns up
	_rig.set_pitch_offset(0.2)
	_rig.reset_view()
	assert_true(_rig.is_easing())
	_run(0.1)
	assert_true(_rig.distance() < 40.0 and _rig.distance() > 10.0, "distance glides")
	_run(0.35)
	assert_true(_rig.target().distance_to(Vector2.ZERO) < 0.001)
	assert_true(absf(wrapf(_rig.yaw() - 0.7, -PI, PI)) < 0.001)
	assert_true(absf(_rig.distance() - 10.0) < 0.001)
	assert_true(absf(_rig.pitch_offset()) < 0.001)
	assert_false(_rig.is_easing())


func test_reset_view_without_a_start_view_only_resets_the_tilt() -> void:
	_rig.set_pitch_offset(0.2)
	_rig.set_view(Vector2(5, 5), 1.0, 20.0)
	_rig.reset_view()
	_run(1.5)
	assert_eq(_rig.pitch_offset(), 0.0)
	assert_eq(_rig.distance(), 20.0)


func test_zoom_cancels_the_distance_part_of_reset_view() -> void:
	_rig.remember_start_view()
	_rig.set_view(Vector2(40, 0), 0.7, 40.0)
	_rig.reset_view()
	_rig.zoom_step(1.0)
	var zoomed := _rig.distance()
	_run(0.35)
	assert_eq(_rig.distance(), zoomed)


func test_home_key_resets_the_view() -> void:
	_rig.remember_start_view()
	_rig.set_view(Vector2(40, 0), 0.7, 40.0)
	var ev := InputEventKey.new()
	ev.keycode = KEY_HOME
	ev.pressed = true
	_rig._unhandled_input(ev)
	_run(0.35)
	assert_true(absf(_rig.distance() - 10.0) < 0.001)
	assert_true(_rig.target().distance_to(Vector2.ZERO) < 0.001)
