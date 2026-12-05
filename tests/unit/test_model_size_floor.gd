extends TestCase

const EPS := 0.001


func _near(actual: float, expected: float) -> void:
	assert_true(absf(actual - expected) < EPS, "expected %s, got %s" % [expected, actual])


## Pixels of `length` world units at `distance` with a 90° vertical FOV on a 720 px viewport.
func _pixels(length: float, distance: float) -> float:
	return length * 720.0 / (2.0 * distance)


func test_real_size_while_the_model_projects_big_enough() -> void:
	_near(ModelSizeFloor.boost(0.07, 0.5, 90.0, 720.0), 1.0)


func test_grows_to_the_pixel_floor_when_too_small() -> void:
	var b := ModelSizeFloor.boost(0.07, 2.0, 90.0, 720.0)
	assert_true(b > 1.0, "expected growth, got %s" % b)
	_near(_pixels(0.07 * b, 2.0), ModelSizeFloor.MIN_PIXELS)


func test_growth_is_capped_at_the_overview() -> void:
	_near(ModelSizeFloor.boost(0.07, 46.0, 90.0, 720.0), ModelSizeFloor.MAX_BOOST)


func test_degenerate_inputs_keep_real_size() -> void:
	_near(ModelSizeFloor.boost(0.0, 2.0, 90.0, 720.0), 1.0)
	_near(ModelSizeFloor.boost(0.07, 0.0, 90.0, 720.0), 1.0)


func test_length_is_the_longest_horizontal_side() -> void:
	_near(ModelSizeFloor.length_of(AABB(Vector3.ZERO, Vector3(0.03, 0.5, 0.07))), 0.07)
