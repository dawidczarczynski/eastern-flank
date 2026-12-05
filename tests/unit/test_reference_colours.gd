extends TestCase
## Colour statistics of reference photo regions (TASK-250a, tools/reference_colours.gd).

const ReferenceColours := preload("res://tools/reference_colours.gd")


func _image(size: Vector2i, colour: Color) -> Image:
	var image := Image.create(size.x, size.y, false, Image.FORMAT_RGB8)
	image.fill(colour)
	return image


func test_a_flat_region_has_its_own_hsv_at_every_percentile() -> void:
	var colour := Color(0.6, 0.5, 0.2)
	var stats := ReferenceColours.region_stats(_image(Vector2i(40, 30), colour), Rect2(0, 0, 1, 1))
	for key in ["h", "s", "v"]:
		var expected: float = {"h": colour.h, "s": colour.s, "v": colour.v}[key]
		for p in ["p10", "p50", "p90"]:
			_near((stats[key] as Dictionary)[p], expected, 0.01, "%s %s" % [key, p])
	_near((stats["mean"] as Color).r, 0.6, 0.01)
	assert_eq(stats["pixels"], 40 * 30)


func test_the_rect_is_a_fraction_of_the_image_and_only_its_pixels_count() -> void:
	var image := _image(Vector2i(100, 100), Color(0.2, 0.6, 0.2))
	image.fill_rect(Rect2i(50, 0, 50, 100), Color(0.8, 0.2, 0.2))
	var right := ReferenceColours.region_stats(image, Rect2(0.5, 0.0, 0.5, 1.0))
	assert_eq(right["pixels"], 50 * 100)
	_near((right["h"] as Dictionary)["p50"], 0.0, 0.01, "red half only")


func test_percentiles_split_a_mixed_region() -> void:
	# 80 % dark, 20 % bright pixels: p10 and p50 see the dark value, p90 the bright one.
	var image := _image(Vector2i(10, 10), Color(0.2, 0.2, 0.2))
	image.fill_rect(Rect2i(0, 0, 10, 2), Color(0.9, 0.9, 0.9))
	var stats := ReferenceColours.region_stats(image, Rect2(0, 0, 1, 1))
	var v: Dictionary = stats["v"]
	_near(v["p10"], 0.2, 0.01)
	_near(v["p50"], 0.2, 0.01)
	_near(v["p90"], 0.9, 0.01)


func test_hue_of_reds_wraps_around_zero_without_averaging_to_cyan() -> void:
	# Half the pixels at hue 0.98, half at 0.02: the hue statistics stay next to red.
	var image := _image(Vector2i(10, 10), Color.from_hsv(0.98, 0.6, 0.6))
	image.fill_rect(Rect2i(0, 0, 5, 10), Color.from_hsv(0.02, 0.6, 0.6))
	var h: Dictionary = ReferenceColours.region_stats(image, Rect2(0, 0, 1, 1))["h"]
	for p in ["p10", "p50", "p90"]:
		assert_true(
			ReferenceColours.hue_distance(h[p], 0.0) < 0.05, "%s at %.3f stays red" % [p, h[p]]
		)


func test_kind_ranges_merge_the_regions_of_a_kind() -> void:
	var a := {"kind": "wheat", "h": {"p10": 0.1, "p50": 0.11, "p90": 0.12}}
	a["s"] = {"p10": 0.4, "p50": 0.5, "p90": 0.6}
	a["v"] = {"p10": 0.5, "p50": 0.6, "p90": 0.7}
	var b := {"kind": "wheat", "h": {"p10": 0.12, "p50": 0.13, "p90": 0.14}}
	b["s"] = {"p10": 0.3, "p50": 0.35, "p90": 0.45}
	b["v"] = {"p10": 0.4, "p50": 0.5, "p90": 0.8}
	var ranges := ReferenceColours.kind_ranges([a, b])
	var wheat: Dictionary = ranges["wheat"]
	_near(wheat["h_min"], 0.1, 1e-6)
	_near(wheat["h_max"], 0.14, 1e-6)
	_near(wheat["s_min"], 0.3, 1e-6)
	_near(wheat["s_max"], 0.6, 1e-6)
	_near(wheat["v_min"], 0.4, 1e-6)
	_near(wheat["v_max"], 0.8, 1e-6)
	assert_eq(wheat["regions"], 2)


func test_hue_in_range_handles_the_wrap() -> void:
	assert_true(ReferenceColours.hue_in_range(0.99, 0.95, 0.05))
	assert_true(ReferenceColours.hue_in_range(0.01, 0.95, 0.05))
	assert_false(ReferenceColours.hue_in_range(0.5, 0.95, 0.05))
	assert_true(ReferenceColours.hue_in_range(0.2, 0.1, 0.3))
	assert_false(ReferenceColours.hue_in_range(0.35, 0.1, 0.3))


func _near(actual: float, expected: float, epsilon: float, message := "") -> void:
	assert_true(
		absf(actual - expected) <= epsilon,
		"%s: %.4f, expected %.4f +- %.4f" % [message, actual, expected, epsilon]
	)
