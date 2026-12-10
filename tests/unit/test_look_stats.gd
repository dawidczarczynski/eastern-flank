extends TestCase
## Look numbers of a battle shot (TASK-253a, tools/look_stats.gd).

const LookStats := preload("res://tools/look_stats.gd")


func _flat(size: Vector2i, c: Color) -> Image:
	var image := Image.create(size.x, size.y, false, Image.FORMAT_RGB8)
	image.fill(c)
	return image


func test_flat_grey_has_no_contrast() -> void:
	var image := _flat(Vector2i(40, 30), Color(0.4, 0.4, 0.4))
	assert_near(LookStats.luma_std(image, Rect2i(0, 0, 40, 30)), 0.0, 0.0001)


func test_half_black_half_white_is_half_the_range() -> void:
	var image := _flat(Vector2i(40, 30), Color.BLACK)
	image.fill_rect(Rect2i(20, 0, 20, 30), Color.WHITE)
	assert_near(LookStats.luma_std(image, Rect2i(0, 0, 40, 30)), 0.5, 0.001)


func test_band_saturation_and_hue() -> void:
	var image := _flat(Vector2i(10, 10), Color(0.2, 0.6, 0.2))
	var b := LookStats.band(image, Rect2i(0, 0, 10, 10))
	assert_near(float(b["sat"]), 2.0 / 3.0, 0.01)
	assert_near(float(b["hue"]), 120.0, 1.0)
	var grey := LookStats.band(_flat(Vector2i(4, 4), Color(0.5, 0.5, 0.5)), Rect2i(0, 0, 4, 4))
	assert_eq(float(grey["hue"]), -1.0, "a grey area has no hue")


func test_rect_is_clipped_to_the_image() -> void:
	var image := _flat(Vector2i(8, 8), Color.WHITE)
	var b := LookStats.band(image, Rect2i(-4, -4, 100, 100))
	assert_near(float(b["luma"]), 1.0, 0.001)


func test_horizon_found_below_a_blue_sky() -> void:
	var image := _flat(Vector2i(1280, 720), Color("#4a6a2e"))
	image.fill_rect(Rect2i(0, 0, 1280, 200), Color("#a8c4e6"))
	var result := LookStats.shot(image)
	assert_eq(int(result["horizon"]), 200)
	assert_true(float((result["sky"] as Dictionary)["luma"]) > 0.6)
	assert_near(float((result["far"] as Dictionary)["std"]), 0.0, 0.0001)


func test_no_sky_puts_the_horizon_under_the_hud() -> void:
	var image := _flat(Vector2i(1280, 720), Color("#4a6a2e"))
	assert_eq(int(LookStats.shot(image)["horizon"]), LookStats.HUD_TOP)


func assert_near(actual: float, expected: float, tolerance: float, message := "") -> void:
	assert_true(absf(actual - expected) <= tolerance, "%s: %f vs %f" % [message, actual, expected])
