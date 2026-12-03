extends TestCase
## TASK-231: the optional dynamic resolution of HIGH – steps of 0.05, floor 0.67, only while the
## 1 s average frame is over 16.6 ms, climbing back with hysteresis.


func test_drops_one_step_while_over_budget() -> void:
	assert_eq(DynamicResolution.next_scale(1.0, 18.0, 1.0), 0.95)
	assert_eq(DynamicResolution.next_scale(0.95, 25.0, 1.0), 0.9)


func test_never_drops_below_the_floor() -> void:
	assert_eq(DynamicResolution.next_scale(0.7, 30.0, 1.0), 0.67)
	assert_eq(DynamicResolution.next_scale(0.67, 30.0, 1.0), 0.67)


func test_a_mode_below_the_floor_never_drops() -> void:
	assert_eq(DynamicResolution.next_scale(0.59, 30.0, 0.59), 0.59)


func test_holds_inside_the_hysteresis_band() -> void:
	# 15 ms at 0.9 would be ~18.5 ms at 0.95: over 90 % of the budget, so it stays.
	assert_eq(DynamicResolution.next_scale(0.9, 15.0, 1.0), 0.9)
	# Exactly at the budget is not over it.
	assert_eq(DynamicResolution.next_scale(0.9, 16.6, 1.0), 0.9)


func test_climbs_back_when_the_next_step_fits() -> void:
	assert_eq(DynamicResolution.next_scale(0.9, 10.0, 1.0), 0.95)
	assert_eq(DynamicResolution.next_scale(0.67, 10.0, 1.0), 0.72)


func test_never_climbs_above_the_mode_scale() -> void:
	assert_eq(DynamicResolution.next_scale(1.0, 5.0, 1.0), 1.0)
	assert_eq(DynamicResolution.next_scale(0.65, 5.0, 0.67), 0.67)


func test_steps_once_per_one_second_window() -> void:
	var dynres := DynamicResolution.new(1.0)
	for i in 59:
		assert_false(dynres.add_frame(20.0, 1.0 / 60.0), "frame %d" % i)
	assert_true(dynres.add_frame(20.0, 1.0 / 60.0))
	assert_eq(dynres.scale, 0.95)
	# One slow frame in an otherwise fast second does not drop the scale: the average (~12.5 ms)
	# leaves room for the next step, so it climbs back.
	for i in 59:
		dynres.add_frame(12.0, 1.0 / 60.0)
	assert_true(dynres.add_frame(40.0, 1.0 / 60.0))
	assert_eq(dynres.scale, 1.0)
