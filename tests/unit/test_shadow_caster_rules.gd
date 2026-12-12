extends TestCase
## TASK-241: the shadow caster rules of the heavy vegetation layers – the data per layer
## (GraphicsQuality `shadow_casters`), Godot's two cascades as ShadowCasterRules models them, and
## the GDScript reference of shadow_caster_skipped (assets/shaders/shadow_caster.gdshaderinc).

const INCLUDE := "res://assets/shaders/shadow_caster.gdshaderinc"
## Shader -> the layer global it names (#define SHADOW_CASTER_LAYER).
const SHADERS := {
	"res://assets/shaders/shrub_compacted.gdshader": &"shadow_caster_shrubs",
	"res://assets/shaders/forest_tree.gdshader": &"shadow_caster_full_trees",
	"res://assets/shaders/forest_impostor.gdshader": &"shadow_caster_forest_impostors",
	"res://assets/shaders/foliage.gdshader": &"shadow_caster_map_trees",
	"res://assets/shaders/foliage_solid.gdshader": &"shadow_caster_map_trees",
	"res://assets/shaders/tree_impostor.gdshader": &"shadow_caster_map_trees",
	"res://assets/shaders/building_body.gdshaderinc": &"shadow_caster_buildings",
}
## The battle camera's vertical field of view (CameraRig) is irrelevant to the ordering; a few.
const FOVS: Array[float] = [30.0, 50.0, 70.0]
const ASPECTS: Array[float] = [1.33, 1.78, 2.4]


func after_each() -> void:
	MapScale.reset()


static func _text(path: String) -> String:
	return FileAccess.get_file_as_string(path)


func test_every_layer_has_a_rule_in_the_quality_data() -> void:
	for level in [GraphicsQuality.Level.LOW, GraphicsQuality.Level.HIGH]:
		var rules: Dictionary = GraphicsQuality.features(level)["shadow_casters"]
		for layer: StringName in ShadowCasterRules.LAYERS:
			assert_true(rules.has(layer), "rule for %s" % layer)
			var rule: Vector3 = rules[layer]
			assert_true(rule.x >= 0.0 and rule.y >= 0.0 and rule.z > 0.0, "%s: %s" % [layer, rule])


func test_height_bounds_cover_the_tallest_casters() -> void:
	var rules: Dictionary = GraphicsQuality.features(GraphicsQuality.Level.HIGH)["shadow_casters"]
	var shrub := 0.0
	for range_m in ShrubRules.KIND_HEIGHT_M:
		shrub = maxf(shrub, range_m.y)
	assert_true((rules[&"shrubs"] as Vector3).z >= shrub, "shrub bound >= %.1f m" % shrub)
	var tallest := 0.0
	for species in [&"pine", &"spruce", &"birch", &"oak", &"alder"]:
		tallest = maxf(tallest, float(VisualScale.TRUE_HEIGHTS_M[species]))
	# The forest's largest scale x height variation x the impostor picture's top (1.25 - 0.12).
	var tree := tallest * (ForestFill.SCALE_MIN + ForestFill.SCALE_RANGE) * 1.2 * 1.13
	for layer in [&"full_trees", &"forest_impostors", &"map_trees"]:
		assert_true((rules[layer] as Vector3).z >= tree, "%s bound >= %.1f m" % [layer, tree])


func test_shaders_name_their_layer_and_use_the_rule() -> void:
	var globals: Array = ShadowCasterRules.LAYERS.values()
	for path: String in SHADERS:
		var text := _text(path)
		var layer: StringName = SHADERS[path]
		assert_true(globals.has(layer), "%s is a registered layer" % layer)
		assert_true(text.contains("#define SHADOW_CASTER_LAYER %s" % layer), path)
	var body := _text("res://assets/shaders/foliage_body.gdshaderinc")
	for text in [body, _text("res://assets/shaders/forest_impostor.gdshader")]:
		assert_true(text.contains("shadow_caster_skipped("), "the vertex shader calls the rule")
	# The impostor bake draws no shadow and has no layer.
	assert_false(
		_text("res://assets/shaders/foliage_bake.gdshader").contains("SHADOW_CASTER_LAYER")
	)


## Covers only the cascade and reach decision: the shader's pass checks (orthographic projection,
## view not the main camera's) have no reference and cannot be tested headless.
func test_shader_and_reference_share_the_expressions() -> void:
	var text := _text(INCLUDE)
	for expression in [
		"float depth = dot(cam - origin, main_inv_view[2].xyz);",
		"if (2.0 / projection[0][0] < shadow_caster_cascade.y) {",
		(
			"return depth - rule.z * shadow_caster_cascade.z > shadow_caster_cascade.x"
			+ " || camera_distance >= shadow_caster_reach(rule.x, phase);"
		),
		(
			"return depth + rule.z * shadow_caster_cascade.w < shadow_caster_cascade.x"
			+ " || camera_distance >= shadow_caster_reach(rule.y, phase);"
		),
		"return reach * (1.0 + SHADOW_CASTER_BAND * (2.0 * phase - 1.0));",
		"const float SHADOW_CASTER_BAND = %s;" % ShadowCasterRules.BAND,
	]:
		assert_true(text.contains(expression), expression)
	assert_true(text.contains("global uniform vec4 %s;" % ShadowCasterRules.CASCADE_GLOBAL))


func test_cascade_threshold_lies_between_the_two_cascades() -> void:
	for fov in FOVS:
		for aspect in ASPECTS:
			for near in [0.001, 0.05]:
				var max_distance := 10.4
				var cascade := ShadowCasterRules.cascade_of(fov, aspect, near, max_distance, 0.25)
				var split: float = near + 0.25 * (max_distance - near)
				assert_true(absf(cascade.x - split) < 1.0e-5, "split depth")
				var first := 2.0 * ShadowCasterRules.slice_radius(fov, aspect, near, split)
				var second := 2.0 * ShadowCasterRules.slice_radius(fov, aspect, split, max_distance)
				assert_true(first * 1.2 < cascade.y, "first %.2f < %.2f" % [first, cascade.y])
				assert_true(cascade.y * 1.2 < second, "%.2f < second %.2f" % [cascade.y, second])


func test_slice_radius_of_a_known_frustum() -> void:
	# 90 degrees, square: the slice [1, 3] has corners (±d, ±d, -d); the centre is (0, 0, -2),
	# the farthest corner (3, 3, -3): sqrt(9 + 9 + 1).
	var radius := ShadowCasterRules.slice_radius(90.0, 1.0, 1.0, 3.0)
	assert_true(absf(radius - sqrt(19.0)) < 1.0e-4, "radius %f" % radius)


func test_reach_per_height_follows_the_camera_and_the_sun() -> void:
	var level := Vector3(0.0, 0.0, 1.0)
	var behind := Vector3(0.0, 1.0, 1.0).normalized()
	var ahead := Vector3(0.0, 1.0, -1.0).normalized()
	# A level camera looking along -z: the sun behind it throws the shadows away (farther by one
	# height at 45 degrees), the sun ahead towards it (nearer); the crown radius both ways.
	_near(ShadowCasterRules.reach_per_height(level, behind), Vector2(0.5, 1.5))
	_near(ShadowCasterRules.reach_per_height(level, ahead), Vector2(1.5, 0.5))
	# Looking 30 degrees down: the caster's top is nearer by half its height.
	var down := Vector3(0.0, sin(deg_to_rad(30.0)), cos(deg_to_rad(30.0)))
	var reach := ShadowCasterRules.reach_per_height(down, behind)
	_near(reach, Vector2(1.0, 0.5 + cos(deg_to_rad(30.0))))
	# A sun from the side: the shadow does not change the depth.
	_near(
		ShadowCasterRules.reach_per_height(level, Vector3(1.0, 1.0, 0.0).normalized()),
		Vector2(0.5, 0.5)
	)


func _near(actual: Vector2, expected: Vector2) -> void:
	assert_true(actual.distance_to(expected) < 1.0e-4, "%s != %s" % [actual, expected])


func test_layer_uniform_in_world_units() -> void:
	MapScale.metres_per_unit = 100.0
	var unlimited := ShadowCasterRules.UNLIMITED
	var value := ShadowCasterRules.layer_uniform(Vector3(unlimited, 300.0, 15.0))
	assert_eq(value.x, unlimited)
	assert_true(absf(value.y - 3.0) < 1.0e-6 and absf(value.z - 0.15) < 1.0e-6, str(value))
	assert_eq(ShadowCasterRules.layer_uniform(Vector3(0.0, 0.0, 15.0)).x, 0.0)


## A camera at the origin, 20 units up, looking along -z, pitched 30 degrees down; the first
## cascade ends at view depth 10; a caster's reach is 0.2 x 3 = 0.6 units nearer, 0.2 x 2 = 0.4
## units farther.
func _camera() -> Transform3D:
	var basis := Basis(Vector3.RIGHT, deg_to_rad(-30.0))
	return Transform3D(basis, Vector3(0.0, 20.0, 0.0))


func _at_depth(camera: Transform3D, depth: float) -> Vector3:
	return camera.origin - camera.basis.z * depth


func test_reference_keeps_each_caster_in_the_cascade_its_shadow_reaches() -> void:
	var camera := _camera()
	var cascade := Vector4(10.0, 5.0, 3.0, 2.0)
	var unlimited := ShadowCasterRules.UNLIMITED
	var rule := Vector4(unlimited, unlimited, 0.2, 0.0)
	var first := 2.0
	var later := 9.0
	var near := _at_depth(camera, 4.0)
	var far := _at_depth(camera, 16.0)
	var edge := _at_depth(camera, 9.7)
	assert_false(
		ShadowCasterRules.skipped(near, 0.5, camera, first, cascade, rule), "near in first"
	)
	assert_true(
		ShadowCasterRules.skipped(near, 0.5, camera, later, cascade, rule), "near not in later"
	)
	assert_true(
		ShadowCasterRules.skipped(far, 0.5, camera, first, cascade, rule), "far not in first"
	)
	assert_false(ShadowCasterRules.skipped(far, 0.5, camera, later, cascade, rule), "far in later")
	# Within the reach of the split: in both.
	assert_false(
		ShadowCasterRules.skipped(edge, 0.5, camera, first, cascade, rule), "edge in first"
	)
	assert_false(
		ShadowCasterRules.skipped(edge, 0.5, camera, later, cascade, rule), "edge in later"
	)
	var beyond := _at_depth(camera, 10.0 + 0.59)
	assert_false(ShadowCasterRules.skipped(beyond, 0.5, camera, first, cascade, rule), "reach")
	beyond = _at_depth(camera, 10.0 + 0.61)
	assert_true(ShadowCasterRules.skipped(beyond, 0.5, camera, first, cascade, rule), "past reach")
	var before := _at_depth(camera, 10.0 - 0.39)
	assert_false(ShadowCasterRules.skipped(before, 0.5, camera, later, cascade, rule), "far reach")
	before = _at_depth(camera, 10.0 - 0.41)
	assert_true(
		ShadowCasterRules.skipped(before, 0.5, camera, later, cascade, rule), "past far reach"
	)


func test_reference_layer_reach_and_off() -> void:
	var camera := _camera()
	var cascade := Vector4(10.0, 5.0, 3.0, 2.0)
	var near := _at_depth(camera, 4.0)
	var distance := near.distance_to(camera.origin)
	var first_only := Vector4(ShadowCasterRules.UNLIMITED, 0.0, 0.2, 0.0)
	assert_false(ShadowCasterRules.skipped(near, 0.5, camera, 2.0, cascade, first_only))
	var short := Vector4(distance - 0.01, ShadowCasterRules.UNLIMITED, 0.2, 0.0)
	assert_true(
		ShadowCasterRules.skipped(near, 0.5, camera, 2.0, cascade, short), "beyond the reach"
	)
	# Rules off: nothing is skipped.
	var off := Vector4(10.0, 0.0, 3.0, 2.0)
	assert_false(ShadowCasterRules.skipped(near, 0.5, camera, 9.0, off, first_only))
	assert_false(ShadowCasterRules.skipped(_at_depth(camera, 16.0), 0.5, camera, 2.0, off, short))


func test_reach_hands_over_item_by_item() -> void:
	assert_eq(ShadowCasterRules.reach_of(100.0, 0.5), 100.0)
	assert_true(absf(ShadowCasterRules.reach_of(100.0, 0.0) - 90.0) < 1.0e-4)
	assert_true(absf(ShadowCasterRules.reach_of(100.0, 1.0) - 110.0) < 1.0e-4)
	var camera := _camera()
	var cascade := Vector4(10.0, 5.0, 3.0, 2.0)
	var near := _at_depth(camera, 4.0)
	var distance := near.distance_to(camera.origin)
	var rule := Vector4(distance, distance, 0.2, 0.0)
	assert_true(ShadowCasterRules.skipped(near, 0.4, camera, 2.0, cascade, rule), "early phase")
	assert_false(ShadowCasterRules.skipped(near, 0.6, camera, 2.0, cascade, rule), "late phase")
