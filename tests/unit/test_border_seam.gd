extends TestCase
## The border seam measurement (TASK-228, tools/border_seam.gd).

const BorderSeam := preload("res://tools/border_seam.gd")


func _block(radius: int) -> Array[Vector2i]:
	var coords: Array[Vector2i] = []
	for q in range(-radius, radius + 1):
		for r in range(-radius, radius + 1):
			if absi(q + r) <= radius:
				coords.append(Vector2i(q, r))
	return coords


func test_single_hex_is_one_closed_loop_of_six_edges() -> void:
	var loops := BorderSeam.boundary_loops([Vector2i.ZERO], 1.0)
	assert_eq(loops.size(), 1)
	var loop: Array = loops[0]
	assert_eq(loop.size(), 6)
	for i in 6:
		var e: Dictionary = loop[i]
		var next: Dictionary = loop[(i + 1) % 6]
		assert_near((e["b"] as Vector2).distance_to(next["a"]), 0.0, 0.0001)
		assert_near((e["a"] as Vector2).distance_to(e["b"]), 1.0, 0.0001)
		# the outward normal points away from the hex centre
		var mid: Vector2 = ((e["a"] as Vector2) + (e["b"] as Vector2)) * 0.5
		assert_near(mid.normalized().dot(e["out"]), 1.0, 0.0001)


func test_hexagon_of_radius_two_has_thirty_edges_in_one_loop() -> void:
	var loops := BorderSeam.boundary_loops(_block(2), 1.0)
	assert_eq(loops.size(), 1)
	assert_eq((loops[0] as Array).size(), 30)


func test_a_hole_is_a_second_loop() -> void:
	var coords := _block(2)
	coords.erase(Vector2i.ZERO)
	var loops := BorderSeam.boundary_loops(coords, 1.0)
	assert_eq(loops.size(), 2)


func _image(inside: Color, outside: Color) -> Image:
	# the border is the vertical line x = 200, the inside is on the left
	var image := Image.create(400, 400, false, Image.FORMAT_RGB8)
	image.fill_rect(Rect2i(0, 0, 200, 400), inside)
	image.fill_rect(Rect2i(200, 0, 200, 400), outside)
	return image


func _vertical_border() -> Array:
	return [[{"a": Vector2(200, 100), "b": Vector2(200, 300), "o": Vector2(1, 0)}]]


func test_equal_sides_pass() -> void:
	var result := BorderSeam.measure(
		_image(Color(0.3, 0.4, 0.2), Color(0.3, 0.4, 0.2)), _vertical_border()
	)
	assert_true(bool(result["measured"]))
	assert_near(float(result["luma_diff"]), 0.0, 0.001)
	assert_true(bool(result["pass"]))


func test_a_step_is_reported_with_its_size() -> void:
	var result := BorderSeam.measure(
		_image(Color(0.2, 0.2, 0.2), Color(0.3, 0.3, 0.3)), _vertical_border()
	)
	assert_near(float(result["luma_diff"]), 1.0 / 3.0, 0.01)
	assert_near(float(result["in_luma"]), 0.2, 0.01)
	assert_near(float(result["out_luma"]), 0.3, 0.01)
	assert_false(bool(result["pass"]))
	assert_false((result["worst"] as Dictionary).is_empty())


func test_nine_percent_passes_eleven_percent_fails() -> void:
	var ok := BorderSeam.measure(
		_image(Color(0.30, 0.31, 0.30), Color(0.275, 0.285, 0.275)), _vertical_border()
	)
	assert_true(bool(ok["pass"]))
	var bad := BorderSeam.measure(
		_image(Color(0.30, 0.31, 0.30), Color(0.265, 0.275, 0.265)), _vertical_border()
	)
	assert_false(bool(bad["pass"]))


func test_a_step_within_the_natural_contrast_passes() -> void:
	# TASK-300 east 5: 11.3 % next to a landscape that differs 6.2 % on its own.
	assert_true(BorderSeam.passes(0.113, 0.062))
	assert_true(BorderSeam.passes(0.09, -1.0))


func test_a_step_well_over_the_natural_contrast_fails() -> void:
	assert_false(BorderSeam.passes(0.18, 0.05))
	assert_false(BorderSeam.passes(0.113, -1.0))


func test_hue_difference_is_measured() -> void:
	var result := BorderSeam.measure(
		_image(Color(0.6, 0.3, 0.1), Color(0.1, 0.3, 0.6)), _vertical_border()
	)
	assert_true(float(result["hue_diff_deg"]) > 90.0)


func test_strips_leaving_the_picture_are_skipped() -> void:
	var edge := [[{"a": Vector2(10, 100), "b": Vector2(10, 300), "o": Vector2(1, 0)}]]
	var result := BorderSeam.measure(_image(Color(0.3, 0.35, 0.2), Color(0.3, 0.35, 0.2)), edge)
	assert_false(bool(result["measured"]))


func test_hidden_edge_breaks_the_windows() -> void:
	var loop := [
		{"a": Vector2(200, 100), "b": Vector2(200, 160), "o": Vector2(1, 0)},
		null,
		{"a": Vector2(200, 200), "b": Vector2(200, 260), "o": Vector2(1, 0)},
	]
	var result := BorderSeam.measure(_image(Color(0.3, 0.35, 0.2), Color(0.3, 0.35, 0.2)), [loop])
	assert_eq((result["windows"] as Array).size(), 2)


func test_rows_above_the_horizon_are_not_measured() -> void:
	var image := _image(Color(0.3, 0.4, 0.2), Color(0.3, 0.4, 0.2))
	image.fill_rect(Rect2i(0, 0, 400, 150), Color(0.6, 0.75, 0.95))
	var sky_edge := [[{"a": Vector2(200, 80), "b": Vector2(200, 140), "o": Vector2(1, 0)}]]
	assert_false(bool(BorderSeam.measure(image, sky_edge)["measured"]))
	var ground_edge := [[{"a": Vector2(200, 180), "b": Vector2(200, 300), "o": Vector2(1, 0)}]]
	assert_true(bool(BorderSeam.measure(image, ground_edge)["measured"]))


func assert_near(actual: float, expected: float, tolerance: float, message := "") -> void:
	assert_true(absf(actual - expected) <= tolerance, "%s: %f vs %f" % [message, actual, expected])
