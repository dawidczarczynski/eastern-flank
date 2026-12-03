extends TestCase
## TASK-233: the pure selection rules of the pooled wreck smoke, fire lights and motion dust.


func _near(id: int, distance: float, in_view := true) -> Dictionary:
	return {"id": id, "distance": distance, "in_view": in_view}


func _lit(id: int, distance: float, age := 0.0) -> Dictionary:
	return {"id": id, "distance": distance, "age": age}


func test_nearest_in_view_win_the_emitters() -> void:
	var list: Array[Dictionary] = [_near(1, 9.0), _near(2, 3.0), _near(3, 6.0), _near(4, 1.0)]
	assert_eq(FxBudget.pick_nearest(list, 2, 50.0), [4, 2] as Array[int])


func test_out_of_view_or_too_far_get_no_emitter() -> void:
	var list: Array[Dictionary] = [_near(1, 1.0, false), _near(2, 60.0), _near(3, 20.0)]
	assert_eq(FxBudget.pick_nearest(list, 5, 30.0), [3] as Array[int])


func test_count_zero_picks_nothing() -> void:
	var list: Array[Dictionary] = [_near(1, 1.0)]
	assert_eq(FxBudget.pick_nearest(list, 0, 30.0).size(), 0)


func test_holder_keeps_its_slot_against_an_almost_equal_rival() -> void:
	var list: Array[Dictionary] = [_near(1, 10.0), _near(2, 9.5)]
	assert_eq(FxBudget.pick_nearest(list, 1, 50.0, [1]), [1] as Array[int])
	assert_eq(FxBudget.pick_nearest(list, 1, 50.0, []), [2] as Array[int])


func test_clearly_nearer_rival_takes_the_slot_from_the_holder() -> void:
	var list: Array[Dictionary] = [_near(1, 10.0), _near(2, 3.0)]
	assert_eq(FxBudget.pick_nearest(list, 1, 50.0, [1]), [2] as Array[int])


func test_ties_resolve_by_id() -> void:
	var list: Array[Dictionary] = [_near(7, 4.0), _near(3, 4.0)]
	assert_eq(FxBudget.pick_nearest(list, 1, 50.0), [3] as Array[int])


func test_lights_are_capped_and_nearest_first() -> void:
	var list: Array[Dictionary] = []
	for i in 20:
		list.append(_lit(i, 1.0 + i))
	var picked := FxBudget.pick_lights(list, 8, 100.0)
	assert_eq(picked.size(), 8)
	assert_eq(picked[0], 0)
	assert_eq(picked[7], 7)


func test_young_blaze_beats_an_older_one_at_the_same_distance() -> void:
	var list: Array[Dictionary] = [_lit(1, 5.0, 30.0), _lit(2, 5.0, 1.0)]
	assert_eq(FxBudget.pick_lights(list, 1, 100.0), [2] as Array[int])


func test_lights_beyond_range_are_never_picked() -> void:
	var list: Array[Dictionary] = [_lit(1, 40.0), _lit(2, 10.0)]
	assert_eq(FxBudget.pick_lights(list, 8, 25.0), [2] as Array[int])


func test_fade_takes_at_least_half_a_second() -> void:
	var share := 0.0
	var steps := 0
	while share < 1.0:
		share = FxBudget.fade_toward(share, 1.0, 1.0 / 60.0)
		steps += 1
	assert_true(steps / 60.0 >= 0.5)
	assert_eq(FxBudget.fade_toward(1.0, 0.0, 10.0), 0.0)


func test_motion_needs_movement_and_range() -> void:
	assert_true(FxBudget.motion_allowed(true, 10.0, 30.0))
	assert_false(FxBudget.motion_allowed(false, 10.0, 30.0))
	assert_false(FxBudget.motion_allowed(true, 31.0, 30.0))


func test_limits_come_from_quality_data_with_defaults() -> void:
	assert_eq(FxBudget.limit({}, "fire_lights_max"), 8)
	assert_eq(FxBudget.limit({"fire_lights_max": 2}, "fire_lights_max"), 2)
	for level in [GraphicsQuality.Level.HIGH, GraphicsQuality.Level.LOW]:
		assert_true(GraphicsQuality.features(level).has("fire_lights_max"))
