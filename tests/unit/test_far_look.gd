extends TestCase
## Far landscape light and haze pass (TASK-253a): more contrast, a lower ambient floor, stronger
## sun and fuller far colour under the `true` VisualScale preset only; `balanced` keeps its values.

const ColorGradeScript := preload("res://src/presentation/color_grade.gd")


func after_each() -> void:
	VisualScale.reset()


func test_true_look_has_more_contrast_than_balanced() -> void:
	var balanced := LookPreset.grade(ColorGradeScript.DEFAULT)
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var real := LookPreset.grade(ColorGradeScript.DEFAULT)
	assert_true(float(real["contrast"]) >= 1.25, "contrast %s" % real["contrast"])
	assert_true(float(real["contrast"]) > float(balanced["contrast"]))


func test_true_sun_deepens_the_shaded_side() -> void:
	var balanced := LookPreset.sun()
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var real := LookPreset.sun()
	assert_true(float(real["ambient_energy"]) < float(balanced["ambient_energy"]))
	assert_true(float(real["energy"]) > float(balanced["energy"]), "sunlit side brighter")
	assert_true(float(real["energy"]) / float(real["ambient_energy"]) >= 3.5, "sun / shade ratio")


func test_balanced_keeps_its_sun_and_grade() -> void:
	assert_eq(LookPreset.sun()["energy"], LookPreset.SUN_DEFAULT["energy"])
	assert_eq(LookPreset.sun()["ambient_energy"], LookPreset.SUN_DEFAULT["ambient_energy"])
	var grade := LookPreset.grade(ColorGradeScript.DEFAULT)
	assert_true(not is_equal_approx(float(grade["contrast"]), 1.3), "no real-size contrast")


func test_far_satellite_colour_is_fuller() -> void:
	# The Sentinel-2 layer that takes over from 300 m reads grey from afar: the far colour is
	# saturated and lifted (only the `true` preset draws the layer, TASK-192b).
	var satellite := LookPreset.satellite()
	assert_true(float(satellite["saturation"]) >= 1.2)
	assert_true(float(satellite["gain"]) > 1.0)
