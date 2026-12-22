extends TestCase
## CameraMath key-pan speed curve (TASK-280b): slower than linear when close.


func test_key_pan_factor_is_one_from_the_reference_distance_outwards() -> void:
	assert_eq(CameraMath.key_pan_factor(CameraMath.KEY_PAN_REF_DISTANCE), 1.0)
	assert_eq(CameraMath.key_pan_factor(CameraMath.MAX_DISTANCE), 1.0)
	assert_eq(CameraMath.key_pan_factor(CameraMath.KEY_PAN_REF_DISTANCE * 3.0), 1.0)


func test_key_pan_factor_slows_down_when_close() -> void:
	var at_min := CameraMath.key_pan_factor(CameraMath.MIN_DISTANCE)
	assert_true(at_min > 0.25 and at_min < 0.36, "about a third of the linear speed at 25 m")
	var at_250 := CameraMath.key_pan_factor(250.0 / MapScale.DEFAULT_METRES_PER_UNIT)
	assert_true(at_250 > at_min and at_250 < 1.0)


func test_key_pan_speed_is_continuous_and_grows_with_distance() -> void:
	var ref := CameraMath.KEY_PAN_REF_DISTANCE
	var below := CameraMath.key_pan_speed(ref - 0.0001)
	var above := CameraMath.key_pan_speed(ref + 0.0001)
	assert_true(absf(above - below) < 0.001)
	var last := 0.0
	for i in range(1, 200):
		var d := CameraMath.MAX_DISTANCE * float(i) / 200.0
		var v := CameraMath.key_pan_speed(d)
		assert_true(v > last, "monotonic in the distance")
		last = v
