extends TestCase


func _near(a: float, b: float, eps := 0.01) -> bool:
	return absf(a - b) <= eps


func test_centre_value_sits_at_the_centre() -> void:
	assert_true(_near(ZoomScale.y_of(3460.0, 3460.0, 150.0), 150.0))


func test_one_decade_is_150_px_and_larger_values_are_higher() -> void:
	assert_true(_near(ZoomScale.y_of(1000.0, 100.0, 150.0), 0.0))
	assert_true(_near(ZoomScale.y_of(10.0, 100.0, 150.0), 300.0))


func test_every_wheel_notch_moves_the_tape_the_same() -> void:
	var a := ZoomScale.y_of(100.0, 1000.0, 0.0) - ZoomScale.y_of(125.0, 1000.0, 0.0)
	var b := ZoomScale.y_of(4000.0, 1000.0, 0.0) - ZoomScale.y_of(5000.0, 1000.0, 0.0)
	assert_true(_near(a, b), "%f vs %f" % [a, b])


func test_ticks_cover_only_the_range() -> void:
	var ticks := ZoomScale.ticks(26.0, 6640.0)
	var values: Array[float] = []
	for tick: Dictionary in ticks:
		values.append(tick["metres"])
	assert_false(values.has(20.0))
	assert_true(values.has(30.0))
	assert_true(values.has(6000.0))
	assert_false(values.has(7000.0))


func test_majors_are_labelled() -> void:
	var labels := {}
	for tick: Dictionary in ZoomScale.ticks(10.0, 10000.0):
		if tick["major"]:
			labels[tick["metres"]] = tick["label"]
	assert_eq(labels.get(25.0), "25")
	assert_eq(labels.get(500.0), "500")
	assert_eq(labels.get(1000.0), "1k")
	assert_eq(labels.get(2500.0), "2.5k")
	assert_eq(labels.get(5000.0), "5k")
	assert_eq(labels.size(), 10)  # 25 50 100 250 500 1k 2.5k 5k 10k + 10


func test_minor_tick_is_not_labelled() -> void:
	for tick: Dictionary in ZoomScale.ticks(26.0, 6640.0):
		if tick["metres"] == 300.0:
			assert_false(tick["major"])
			assert_eq(tick["label"], "")
			return
	assert_true(false, "no 300 m tick")


func test_format_metres_and_kilometres() -> void:
	assert_eq(ZoomScale.format(26.0), PackedStringArray(["26", "m"]))
	assert_eq(ZoomScale.format(480.4), PackedStringArray(["480", "m"]))
	assert_eq(ZoomScale.format(999.6), PackedStringArray(["1.00", "km"]))
	assert_eq(ZoomScale.format(3463.0), PackedStringArray(["3.46", "km"]))
	assert_eq(ZoomScale.format(12345.0), PackedStringArray(["12.3", "km"]))


func test_limit_tag() -> void:
	assert_eq(ZoomScale.limit(26.0, 26.0, 6640.0), &"min")
	assert_eq(ZoomScale.limit(6640.0, 26.0, 6640.0), &"max")
	assert_eq(ZoomScale.limit(1000.0, 26.0, 6640.0), &"")


func test_idle_alpha_fades_after_the_hold() -> void:
	assert_eq(ZoomScale.idle_alpha(0.0), 1.0)
	assert_eq(ZoomScale.idle_alpha(1.5), 1.0)
	assert_true(_near(ZoomScale.idle_alpha(1.65), 0.775))
	assert_true(_near(ZoomScale.idle_alpha(9.0), 0.55))


func test_hex_across_is_250_m_on_the_default_map() -> void:
	assert_true(_near(ZoomScale.hex_metres(MapScale.DEFAULT_METRES_PER_UNIT), 250.0))


func test_strip_x_is_horizontal_log_scale() -> void:
	assert_true(_near(ZoomScale.x_of(3460.0, 3460.0, 150.0), 150.0))
	assert_true(_near(ZoomScale.x_of(1000.0, 100.0, 0.0), ZoomScale.STRIP_PX_PER_DECADE))
	assert_true(ZoomScale.x_of(10.0, 100.0, 0.0) < 0.0)
