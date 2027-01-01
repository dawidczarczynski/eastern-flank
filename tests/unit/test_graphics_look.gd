extends TestCase
## The look of HIGH (TASK-317b, ADR 0049, ADR 0056): its switches and what LOW does without.

const HIGH := GraphicsQuality.Level.HIGH
const LOW := GraphicsQuality.Level.LOW


func assert_almost_eq(actual: float, expected: float, tolerance: float, message := "") -> void:
	assert_true(absf(actual - expected) <= tolerance, "%s: %s != %s" % [message, actual, expected])


func test_low_has_nothing_of_the_look() -> void:
	var low := GraphicsQuality.features(GraphicsQuality.Level.LOW)
	for key: String in GraphicsQuality._look_features():
		assert_false(low.has(key), key)


func test_level_names() -> void:
	assert_eq(GraphicsQuality.level_name(GraphicsQuality.Level.LOW), "LOW")
	assert_eq(GraphicsQuality.level_name(HIGH), "HIGH")
	assert_eq(GraphicsQuality.level_name(GraphicsQuality.Level.PERFORMANCE), "PERFORMANCE")


func test_occlusion_and_bounce_ranges_are_metres() -> void:
	var look := GraphicsQuality.features(HIGH)
	assert_true(look["ssao_radius_m"] >= 1.0 and look["ssao_radius_m"] <= 5.0)
	var env := Environment.new()
	GraphicsQuality.apply_environment(env, look)
	assert_almost_eq(env.ssao_radius, look["ssao_radius_m"] / MapScale.metres_per_unit, 1e-5)
	assert_almost_eq(env.ssil_radius, look["ssil_radius_m"] / MapScale.metres_per_unit, 1e-5)
	var shipped := Environment.new()
	var before := shipped.ssao_radius
	GraphicsQuality.apply_environment(shipped, GraphicsQuality.features(LOW))
	assert_eq(shipped.ssao_radius, before, "LOW keeps the environment's own radius")


func test_the_near_shadows_have_four_cascades() -> void:
	var sun := DirectionalLight3D.new()
	var look := GraphicsQuality.features(HIGH)
	GraphicsQuality.apply_sun(sun, look, true)
	assert_eq(sun.directional_shadow_mode, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
	var splits: Vector3 = look["shadow_near_splits_true"]
	assert_almost_eq(sun.directional_shadow_split_1, splits.x, 1e-5)
	assert_almost_eq(sun.directional_shadow_split_2, splits.y, 1e-5)
	assert_almost_eq(sun.directional_shadow_split_3, splits.z, 1e-5)
	assert_true(splits.x < splits.y and splits.y < splits.z)
	sun.free()


func test_the_second_cascade_ends_at_its_own_split() -> void:
	var whole := ShadowCasterRules.cascade_of(50.0, 1.8, 0.05, 10.0, 0.06)
	var cut := ShadowCasterRules.cascade_of(50.0, 1.8, 0.05, 10.0, 0.06, 0.18)
	assert_eq(whole.x, cut.x, "the first cascade is the same")
	assert_true(cut.y < whole.y, "a shorter second cascade is a smaller one")


func test_the_water_footprint_cap_is_only_set_with_the_key() -> void:
	var material := ShaderMaterial.new()
	material.shader = load("res://assets/shaders/terrain.gdshader")
	TerrainGround.set_water_footprint_cap(material, GraphicsQuality.features(LOW))
	assert_eq(material.get_shader_parameter(&"water_footprint_cap_m"), null)
	TerrainGround.set_water_footprint_cap(material, GraphicsQuality.features(HIGH))
	var cap: float = material.get_shader_parameter(&"water_footprint_cap_m")
	assert_true(cap > 0.0 and cap * 1.25 < WaterField.RANGE_M, "inside what the field can tell")


func test_the_far_land_starts_at_the_edge_and_reaches_the_haze() -> void:
	var edge := Rect2(-10.0, -5.0, 60.0, 40.0)
	var mesh := FarLand.ring_mesh(edge, func(_x: float, _z: float) -> float: return 0.4)
	var box := mesh.get_aabb()
	assert_true(box.position.x <= edge.position.x - 199.0 and box.end.x >= edge.end.x + 199.0)
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var inside := edge.grow(-0.7)
	for v in vertices:
		if inside.has_point(Vector2(v.x, v.z)):
			assert_true(false, "nothing under the drawn world: %s" % v)
			return
	assert_eq(FarLand.outline_points(edge).size(), 4 * FarLand.SIDE)
