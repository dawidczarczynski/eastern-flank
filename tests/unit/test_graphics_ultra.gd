extends TestCase
## The ULTRA level (TASK-317b, ADR 0049): HIGH as it was, ULTRA on top of it.

const HIGH := GraphicsQuality.Level.HIGH
const ULTRA := GraphicsQuality.Level.ULTRA


func assert_almost_eq(actual: float, expected: float, tolerance: float, message := "") -> void:
	assert_true(absf(actual - expected) <= tolerance, "%s: %s != %s" % [message, actual, expected])


## HIGH as recorded before ULTRA came: a change here changes the shipped picture or its cost.
static func shipped_high() -> Dictionary:
	return {
		"aa": &"fsr2_quality",
		"backdrop_scatter": true,
		"clouds": true,
		"color_grade": true,
		"crop_rows_max_m": 0.0,
		"decals_max": 64,
		"dynamic_resolution": false,
		"fabric": true,
		"far_shadow": true,
		"far_shadow_ring_texel_m": 16.0,
		"far_shadow_texel_m": 4.0,
		"fire_light_range": 25.0,
		"fire_lights_max": 8,
		"foliage": true,
		"fx_lights": true,
		"glow": true,
		"gpu_crops": true,
		"gpu_crops_far": true,
		"gpu_grass": true,
		"gpu_grass_far": true,
		"motion_fx_range": 30.0,
		"motion_fx_sets": 6,
		"msaa_3d": 0,
		"particles": true,
		"portrait_msaa": 2,
		"render_scale": 0.67,
		"ring_water": true,
		"river_flow": true,
		"scaling_3d_mode": 2,
		"screen_space_aa": 0,
		"shadow_atlas_size": 4096,
		"shadow_casters":
		{
			&"buildings": Vector3(1000000000, 1000000000, 45),
			&"forest_impostors": Vector3(1000000000, 1000000000, 50),
			&"full_trees": Vector3(1000000000, 1000000000, 50),
			&"map_trees": Vector3(1000000000, 1000000000, 50),
			&"shrubs": Vector3(1000000000, 1000000000, 15),
			&"town_walls": Vector3(250, 0, 2.5)
		},
		"shadow_max_distance": 80.0,
		"shadow_max_distance_true_m": 14000.0,
		"shadow_near_distance_true_m": 1500.0,
		"shadow_near_fade_start_true": 0.65,
		"shadow_near_split_true": 0.25,
		"shadow_splits_true": Vector3(0.04, 0.12, 0.35),
		"shadows": true,
		"shrub_range_m": 600.0,
		"sky_process_mode": 1,
		"sky_radiance_size": 3,
		"small_chunk_rings": false,
		"ssao": true,
		"ssil": true,
		"ssr": true,
		"terrain_anti_tiling": true,
		"terrain_bed_inset_m": 2.0,
		"terrain_detail": true,
		"terrain_lod": true,
		"terrain_macro": true,
		"terrain_macro_band_m": Vector2(450, 600),
		"terrain_macro_phase": 0.6,
		"terrain_macro_strip_texels": 152,
		"terrain_macro_texel_m": PackedFloat32Array([2, 4]),
		"terrain_macro_tier_slots": PackedInt32Array([32]),
		"terrain_macro_vram_mb": 128.0,
		"terrain_texture_size": 1024,
		"terrain_triplanar": true,
		"town_fences_small": true,
		"town_furniture_small": true,
		"use_taa": false,
		"water_reflections": true,
		"wind": true,
		"wreck_billboard_range": 90.0,
		"wreck_billboards_max": 24,
		"wreck_smoke_emitters": 8,
		"wreck_smoke_range": 30.0
	}


func test_high_is_what_it_was() -> void:
	var high := GraphicsQuality.features(HIGH)
	var shipped := shipped_high()
	assert_eq(high.size(), shipped.size(), "no key more or less")
	for key: String in shipped:
		assert_eq(high.get(key), shipped[key], key)


func test_ultra_has_every_high_key_and_effect() -> void:
	var high := GraphicsQuality.features(HIGH)
	var ultra := GraphicsQuality.features(ULTRA)
	for key: String in high:
		assert_true(ultra.has(key), key)
		if high[key] is bool and high[key] and key != "small_chunk_rings":
			assert_eq(ultra[key], true, key)
	assert_true(ultra["shadow_atlas_size"] >= high["shadow_atlas_size"])


func test_level_names() -> void:
	assert_eq(GraphicsQuality.level_name(GraphicsQuality.Level.LOW), "LOW")
	assert_eq(GraphicsQuality.level_name(HIGH), "HIGH")
	assert_eq(GraphicsQuality.level_name(ULTRA), "ULTRA")


func test_detect_never_picks_ultra() -> void:
	for method: String in ["forward_plus", "mobile", "gl_compatibility"]:
		for adapter: String in ["NVIDIA GeForce RTX 5090", "Radeon RX 580 Series", "llvmpipe", ""]:
			assert_true(GraphicsQuality.detect(method, adapter) != ULTRA, method + " " + adapter)


func test_occlusion_and_bounce_ranges_are_metres() -> void:
	var ultra := GraphicsQuality.features(ULTRA)
	assert_true(ultra["ssao_radius_m"] >= 1.0 and ultra["ssao_radius_m"] <= 5.0)
	var env := Environment.new()
	GraphicsQuality.apply_environment(env, ultra)
	assert_almost_eq(env.ssao_radius, ultra["ssao_radius_m"] / MapScale.metres_per_unit, 1e-5)
	assert_almost_eq(env.ssil_radius, ultra["ssil_radius_m"] / MapScale.metres_per_unit, 1e-5)
	var shipped := Environment.new()
	var before := shipped.ssao_radius
	GraphicsQuality.apply_environment(shipped, GraphicsQuality.features(HIGH))
	assert_eq(shipped.ssao_radius, before, "HIGH keeps the environment's own radius")


func test_the_near_shadows_have_four_cascades() -> void:
	var sun := DirectionalLight3D.new()
	var ultra := GraphicsQuality.features(ULTRA)
	GraphicsQuality.apply_sun(sun, ultra, true)
	assert_eq(sun.directional_shadow_mode, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
	var splits: Vector3 = ultra["shadow_near_splits_true"]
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
	TerrainGround.set_water_footprint_cap(material, GraphicsQuality.features(HIGH))
	assert_eq(material.get_shader_parameter(&"water_footprint_cap_m"), null)
	TerrainGround.set_water_footprint_cap(material, GraphicsQuality.features(ULTRA))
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
