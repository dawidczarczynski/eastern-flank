extends TestCase
## The height profile of a railway (TASK-219b, RailProfile): smooth, no steeper than its class,
## within the band around the terrain, pinned where it must be.

const STEP := 10.0


func assert_near(actual: float, expected: float, within: float, message := "") -> void:
	assert_true(absf(actual - expected) <= within, "%f is not %f %s" % [actual, expected, message])


static func _filled(n: int, value: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	out.fill(value)
	return out


static func _along(n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for k in n:
		out.append(k * STEP)
	return out


func _solve(ground: PackedFloat32Array, grade: float, pins := {}) -> PackedFloat32Array:
	var n := ground.size()
	var lo := PackedFloat32Array()
	var hi := PackedFloat32Array()
	for k in n:
		lo.append(pins.get(k, ground[k] - 6.0))
		hi.append(pins.get(k, ground[k] + 6.0))
	return RailProfile.solve(_along(n), ground, _filled(n, grade), lo, hi, 80.0)


func _assert_grade(height: PackedFloat32Array, grade: float) -> void:
	for k in range(1, height.size()):
		assert_true(
			absf(height[k] - height[k - 1]) <= grade * STEP + 0.002,
			"%f at %d" % [(height[k] - height[k - 1]) / STEP, k]
		)


func test_flat_ground_is_followed() -> void:
	for h in _solve(_filled(60, 12.0), 0.025):
		assert_near(h, 12.0, 0.05)


## A hillside of 15 % (a rise of 10 m, then level).
func test_a_steep_hillside_keeps_the_grade_and_the_band() -> void:
	for grade: float in [0.025, 0.04]:
		var ground := PackedFloat32Array()
		for k in 120:
			ground.append(clampf((k - 60) * STEP * 0.15, 0.0, 10.0))
		var height := _solve(ground, grade)
		_assert_grade(height, grade)
		for k in ground.size():
			assert_true(absf(height[k] - ground[k]) <= 6.001, "%f" % (height[k] - ground[k]))


func test_a_dip_becomes_an_embankment_and_a_rise_a_cutting() -> void:
	var ground := PackedFloat32Array()
	for k in 200:
		var dip := 7.0 * exp(-pow((k - 60) / 4.0, 2.0))
		var rise := 7.0 * exp(-pow((k - 140) / 4.0, 2.0))
		ground.append(20.0 - dip + rise)
	var height := _solve(ground, 0.025)
	_assert_grade(height, 0.025)
	assert_true(height[60] - ground[60] > 3.0, "fill %f" % (height[60] - ground[60]))
	assert_true(ground[140] - height[140] > 2.0, "cut %f" % (ground[140] - height[140]))


func test_a_pin_is_met_within_the_grade() -> void:
	var height := _solve(_filled(100, 5.0), 0.025, {50: 9.0, 10: 5.0})
	assert_near(height[50], 9.0, 0.001)
	assert_near(height[10], 5.0, 0.001)
	_assert_grade(height, 0.025)


func test_too_steep_ground_keeps_the_band() -> void:
	var ground := PackedFloat32Array()
	for k in 100:
		ground.append(k * STEP * 0.15)
	var height := _solve(ground, 0.025)
	for k in ground.size():
		assert_true(absf(height[k] - ground[k]) <= 6.001)
