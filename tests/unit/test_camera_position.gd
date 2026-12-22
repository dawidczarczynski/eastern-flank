extends TestCase

const EPS := 0.001


func _near(actual: float, expected: float) -> void:
	assert_true(absf(actual - expected) < EPS, "expected %s, got %s" % [expected, actual])


# TASK-227: the camera position stays over the backdrop ring.
func test_position_pitch_is_zero_when_the_camera_is_inside_the_reach() -> void:
	var bounds := Rect2(0, 0, 50, 36)
	_near(CameraMath.min_pitch_for_position(Vector2(25, 18), 0.0, 10.0, bounds, 16.0), 0.0)


func test_position_pitch_keeps_the_camera_inside_at_every_yaw() -> void:
	var bounds := Rect2(0, 0, 50, 36)
	var reach := 16.0
	var grown := bounds.grow(reach)
	for target in [Vector2(2, 2), Vector2(48, 34), Vector2(25, 18), Vector2(2, 34)]:
		for i in 16:
			var yaw := TAU * float(i) / 16.0
			for d in [24.0, 46.0, 60.0]:
				var p := CameraMath.min_pitch_for_position(target, yaw, d, bounds, reach)
				var off := CameraMath.camera_offset_at_pitch(yaw, d, maxf(p, 0.3))
				var cam: Vector2 = target + Vector2(off.x, off.z)
				assert_true(
					grown.grow(0.01).has_point(cam),
					"camera %s outside %s (yaw %s d %s)" % [cam, grown, yaw, d]
				)


func test_position_pitch_raises_only_as_much_as_needed() -> void:
	var bounds := Rect2(0, 0, 50, 36)
	# Target on the south-east corner (clamped 2 inside), camera 46 away at yaw -135 degrees.
	var target := Vector2(48, 34)
	var p := CameraMath.min_pitch_for_position(target, deg_to_rad(135.0), 46.0, bounds, 16.0)
	assert_true(p > 0.0)
	var off := CameraMath.camera_offset_at_pitch(deg_to_rad(135.0), 46.0, p)
	# The nearer of the two corner edges is exactly at the reach.
	var cam := target + Vector2(off.x, off.z)
	var over := maxf(cam.x - (50.0 + 16.0), cam.y - (36.0 + 16.0))
	_near(over, 0.0)
