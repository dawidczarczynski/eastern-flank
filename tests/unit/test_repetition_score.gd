extends TestCase
## The repetition score of ground textures (TASK-317a, tools/repetition_score.gd): a tiled pattern
## scores high at its own period, noise without a period scores low.

const RepetitionScore := preload("res://tools/repetition_score.gd")
const SIZE := 256


func _noise(size: int, seed_value: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var values := PackedFloat32Array()
	values.resize(size * size)
	for i in values.size():
		values[i] = rng.randf()
	return values


func test_tiled_noise_scores_high_at_its_period() -> void:
	var tile := _noise(32, 5)
	var luma := PackedFloat32Array()
	luma.resize(SIZE * SIZE)
	for y in SIZE:
		for x in SIZE:
			luma[y * SIZE + x] = tile[(y % 32) * 32 + x % 32]
	var result := RepetitionScore.score(luma)
	assert_true(result["r"] >= 0.8, "R %.3f" % result["r"])
	var lag: Vector2i = result["lag"]
	assert_eq(Vector2i(posmod(lag.x, 32), posmod(lag.y, 32)), Vector2i.ZERO, "lag %s" % lag)


func test_white_noise_scores_low() -> void:
	var result := RepetitionScore.score(_noise(SIZE, 7))
	assert_true(result["r"] <= 0.15, "R %.3f" % result["r"])


func test_flat_crop_scores_zero() -> void:
	var luma := PackedFloat32Array()
	luma.resize(SIZE * SIZE)
	luma.fill(0.4)
	assert_eq(RepetitionScore.score(luma)["r"], 0.0)


## A soft picture without a period: neighbouring pixels are alike, but nothing comes back.
func test_soft_gradients_have_a_shoulder_but_no_repetition() -> void:
	var luma := PackedFloat32Array()
	luma.resize(SIZE * SIZE)
	for y in SIZE:
		for x in SIZE:
			luma[y * SIZE + x] = (
				0.5 + 0.3 * exp(-0.002 * Vector2(x - 120, y - 140).length_squared())
			)
	var result := RepetitionScore.score(luma)
	assert_true(result["shoulder"] >= 0.5, "shoulder %.3f" % result["shoulder"])
	assert_true(result["r"] <= 0.2, "R %.3f" % result["r"])


## Field shapes without a pattern leave nothing after the division; a pattern on them stays.
func test_the_division_takes_field_shapes_out_and_leaves_the_pattern() -> void:
	var flat := PackedFloat32Array()
	flat.resize(SIZE * SIZE)
	var patterned := flat.duplicate()
	for y in SIZE:
		for x in SIZE:
			var field := 0.7 if (x / 90 + y / 70) % 2 == 0 else 0.3
			flat[y * SIZE + x] = field
			patterned[y * SIZE + x] = field * (1.1 if x % 20 < 10 else 0.9)
	var edges := RepetitionScore.high_pass(flat)
	assert_true(edges[89] - edges[90] > 0.3, "field edges count in the raw crop")
	var empty := RepetitionScore.without_field_shapes(flat, flat)
	assert_eq(RepetitionScore.score(empty)["rms"], 0.0)
	var result := RepetitionScore.score(RepetitionScore.without_field_shapes(patterned, flat))
	assert_true(result["r"] >= 0.8, "R %.3f" % result["r"])
	assert_eq(posmod((result["lag"] as Vector2i).x, 20), 0, "lag %s" % result["lag"])
	assert_eq(RepetitionScore.without_field_shapes(flat, _filled(0.0))[0], 0.7 / 0.02, "no / 0")


func _filled(value: float) -> PackedFloat32Array:
	var luma := PackedFloat32Array()
	luma.resize(SIZE * SIZE)
	luma.fill(value)
	return luma
