extends TestCase
## Before / after screenshots by tile luminance (TASK-235, tools/tile_compare.gd).

const TileCompare := preload("res://tools/tile_compare.gd")


func _flat(size: Vector2i, grey: float) -> Image:
	var image := Image.create(size.x, size.y, false, Image.FORMAT_RGB8)
	image.fill(Color(grey, grey, grey))
	return image


func test_identical_pictures_are_the_same() -> void:
	var image := _flat(Vector2i(130, 70), 0.4)
	var result := TileCompare.compare(image, image.duplicate())
	assert_true(result["ok"])
	assert_eq(result["max"], 0.0)
	assert_eq(result["tiles"], 3 * 2, "partial tiles at the right and bottom count")


func test_blur_within_a_tile_keeps_its_mean() -> void:
	# A fine checkerboard against its average grey: every pixel differs, no tile mean does.
	var sharp := Image.create(128, 128, false, Image.FORMAT_RGB8)
	for y in 128:
		for x in 128:
			var v := 1.0 if (x + y) % 2 == 0 else 0.0
			sharp.set_pixel(x, y, Color(v, v, v))
	var blurred := _flat(Vector2i(128, 128), 0.5)
	var result := TileCompare.compare(sharp, blurred)
	assert_true(result["ok"], TileCompare.describe(result))
	assert_true(float(result["max"]) < 0.005)


func test_a_brighter_region_is_found() -> void:
	var before := _flat(Vector2i(256, 128), 0.3)
	var after := before.duplicate() as Image
	after.fill_rect(Rect2i(128, 64, 64, 64), Color(0.33, 0.33, 0.33))
	var result := TileCompare.compare(before, after)
	assert_false(result["ok"])
	assert_eq(result["over"], 1)
	assert_eq(result["worst"], Vector2i(2, 1))
	assert_true(absf(float(result["max"]) - 0.03) < 0.005, "%s" % result["max"])
	var slight := before.duplicate() as Image
	slight.fill_rect(Rect2i(0, 0, 64, 64), Color(0.31, 0.31, 0.31))
	assert_true(TileCompare.compare(before, slight)["ok"], "1 % is within")


func test_luminance_weights_green_most() -> void:
	var red := _flat(Vector2i(64, 64), 0.0)
	red.fill(Color(1, 0, 0))
	var green := _flat(Vector2i(64, 64), 0.0)
	green.fill(Color(0, 1, 0))
	var means_red: PackedFloat32Array = TileCompare.tile_means(red)["means"]
	var means_green: PackedFloat32Array = TileCompare.tile_means(green)["means"]
	assert_true(absf(means_red[0] - 0.2126) < 1e-3)
	assert_true(absf(means_green[0] - 0.7152) < 1e-3)


func test_pictures_of_other_sizes_are_not_compared() -> void:
	var result := TileCompare.compare(_flat(Vector2i(64, 64), 0.1), _flat(Vector2i(32, 64), 0.1))
	assert_false(result["ok"])
	assert_true(String(result["error"]).contains("sizes differ"))
