extends TestCase

const LOW := GraphicsQuality.Level.LOW
const HIGH := GraphicsQuality.Level.HIGH


func test_detect_gpu_is_high() -> void:
	assert_eq(GraphicsQuality.detect("forward_plus", "NVIDIA GeForce RTX 3060"), HIGH)


func test_detect_built_in_graphics_is_performance() -> void:
	var built_in := RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU
	assert_eq(
		GraphicsQuality.detect("forward_plus", "Intel(R) UHD Graphics 620", built_in),
		GraphicsQuality.Level.PERFORMANCE
	)
	assert_eq(GraphicsQuality.detect("gl_compatibility", "Intel(R) UHD", built_in), LOW)


func test_detect_software_adapters_are_low() -> void:
	assert_eq(GraphicsQuality.detect("forward_plus", "llvmpipe (LLVM 15.0.7, 256 bits)"), LOW)
	assert_eq(GraphicsQuality.detect("forward_plus", "Microsoft Basic Render Driver"), LOW)
	assert_eq(GraphicsQuality.detect("forward_plus", "SwiftShader Device"), LOW)
	assert_eq(GraphicsQuality.detect("forward_plus", "softpipe"), LOW)


func test_detect_compatibility_is_low() -> void:
	assert_eq(GraphicsQuality.detect("gl_compatibility", "NVIDIA GeForce RTX 3060"), LOW)


func test_parse_override() -> void:
	assert_eq(GraphicsQuality.parse_override(PackedStringArray(["--quality=low"])), LOW)
	assert_eq(GraphicsQuality.parse_override(PackedStringArray(["--quality=HIGH"])), HIGH)
	assert_eq(GraphicsQuality.parse_override(PackedStringArray(["--foo"])), -1)
	assert_eq(GraphicsQuality.parse_override(PackedStringArray(["--quality=ultra"])), HIGH)
	assert_eq(GraphicsQuality.parse_override(PackedStringArray(["--quality=Ultra"])), HIGH)
	assert_eq(GraphicsQuality.parse_override(PackedStringArray(["--quality=insane"])), -1)
	assert_eq(GraphicsQuality.parse_override(PackedStringArray()), -1)


func test_high_has_every_key_of_low() -> void:
	var low := GraphicsQuality.features(LOW)
	var high := GraphicsQuality.features(HIGH)
	for key: String in low:
		assert_true(high.has(key), key)


func test_features_values() -> void:
	var low := GraphicsQuality.features(LOW)
	var high := GraphicsQuality.features(HIGH)
	for key in [
		"ssao",
		"ssil",
		"ssr",
		"glow",
		"color_grade",
		"shadows",
		"foliage",
		"particles",
		"wind",
		"clouds",
		"backdrop_scatter",
		"terrain_anti_tiling",
		"terrain_triplanar"
	]:
		assert_eq(low[key], false, key)
		assert_eq(high[key], true, key)
	assert_eq(low["shadow_atlas_size"], 2048)
	assert_eq(high["shadow_atlas_size"], 4096)
	assert_eq(low["shadow_max_distance"], 40.0)
	assert_eq(high["shadow_max_distance"], 80.0)
	assert_eq(low["msaa_3d"], Viewport.MSAA_DISABLED)
	# HIGH is FSR2 quality (TASK-231): its own temporal AA, no MSAA, 3D at 0.67.
	assert_eq(high["msaa_3d"], Viewport.MSAA_DISABLED)
	assert_eq(low["terrain_texture_size"], 512)
	assert_eq(high["terrain_texture_size"], 1024)
	assert_eq(low["decals_max"], 16)
	assert_eq(high["decals_max"], 64)
	# The software rasteriser is geometry- and fill-bound: no foliage, no shadows, half resolution.
	assert_eq(low["render_scale"], 0.5)
	assert_eq(high["render_scale"], 0.67)


func test_high_msaa4_matches_project_settings() -> void:
	# project.godot keeps 4x MSAA for the scenes without a quality preset (menu, staff map).
	var msaa: int = ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d")
	assert_eq(GraphicsQuality.features(HIGH, &"msaa4")["msaa_3d"], msaa)


func test_apply_low_turns_effects_off() -> void:
	var env := Environment.new()
	env.ssao_enabled = true
	env.ssil_enabled = true
	env.ssr_enabled = true
	env.glow_enabled = true
	GraphicsQuality.apply_environment(env, GraphicsQuality.features(LOW))
	assert_false(env.ssao_enabled)
	assert_false(env.ssil_enabled)
	assert_false(env.ssr_enabled)
	assert_false(env.glow_enabled)


func test_sky_process_mode_per_level_without_mutating_shared_sky() -> void:
	var shared := Sky.new()
	shared.process_mode = Sky.PROCESS_MODE_AUTOMATIC
	var low_env := Environment.new()
	low_env.sky = shared
	GraphicsQuality.apply_environment(low_env, GraphicsQuality.features(LOW))
	assert_eq(low_env.sky.process_mode, Sky.PROCESS_MODE_INCREMENTAL)
	assert_eq(low_env.sky.radiance_size, Sky.RADIANCE_SIZE_64)
	var high_env := Environment.new()
	high_env.sky = shared
	GraphicsQuality.apply_environment(high_env, GraphicsQuality.features(HIGH))
	assert_eq(high_env.sky.process_mode, Sky.PROCESS_MODE_QUALITY)
	assert_eq(high_env.sky.radiance_size, Sky.RADIANCE_SIZE_256)
	assert_eq(shared.process_mode, Sky.PROCESS_MODE_AUTOMATIC, "the shared Sky stays untouched")


func test_apply_high_enables_ssao_and_keeps_configured_effects() -> void:
	var env := Environment.new()
	env.ssil_enabled = true
	GraphicsQuality.apply_environment(env, GraphicsQuality.features(HIGH))
	assert_true(env.ssao_enabled)
	assert_true(env.ssil_enabled, "HIGH keeps what the resource configured")
	assert_false(env.ssr_enabled, "HIGH does not enable unconfigured effects")
	assert_false(env.glow_enabled)


func after_each() -> void:
	VisualScale.reset()


## TASK-201a: the `true` preset's far cascade is given in metres and reaches farther than the
## 80 units of HIGH; LOW keeps its setup (no shadows, 40 units).
func test_true_far_cascade_is_in_metres_and_longer() -> void:
	var high := GraphicsQuality.features(HIGH)
	var true_m: float = high["shadow_max_distance_true_m"]
	assert_true(
		MapScale.to_units(true_m) > high["shadow_max_distance"], "far cascade %s m" % true_m
	)
	var splits: Vector3 = high["shadow_splits_true"]
	assert_true(splits.x > 0.0 and splits.x < splits.y and splits.y < splits.z and splits.z < 1.0)
	assert_eq(GraphicsQuality.features(LOW)["shadow_max_distance_true_m"], 0.0)


func test_apply_sun_uses_the_metre_distance() -> void:
	var sun := DirectionalLight3D.new()
	var high := GraphicsQuality.features(HIGH)
	GraphicsQuality.apply_sun(sun, high)
	assert_true(
		is_equal_approx(
			sun.directional_shadow_max_distance,
			MapScale.to_units(high["shadow_max_distance_true_m"])
		)
	)
	var splits: Vector3 = high["shadow_splits_true"]
	assert_true(is_equal_approx(sun.directional_shadow_split_1, splits.x))
	assert_true(sun.shadow_enabled)
	GraphicsQuality.apply_sun(sun, GraphicsQuality.features(LOW))
	assert_false(sun.shadow_enabled)
	sun.free()


func test_apply_viewport_sets_msaa_and_render_scale() -> void:
	var viewport := SubViewport.new()
	GraphicsQuality.apply_viewport(viewport, GraphicsQuality.features(LOW))
	assert_eq(viewport.msaa_3d, Viewport.MSAA_DISABLED)
	assert_eq(viewport.scaling_3d_scale, 0.5)
	GraphicsQuality.apply_viewport(viewport, GraphicsQuality.features(HIGH))
	assert_eq(viewport.msaa_3d, Viewport.MSAA_DISABLED)
	assert_eq(viewport.scaling_3d_mode, Viewport.SCALING_3D_MODE_FSR2)
	assert_true(is_equal_approx(viewport.scaling_3d_scale, 0.67))
	viewport.free()


## TASK-085: LOW switches the uniform camo's fabric bump and sheen off (the AO mask stays).
func test_low_turns_the_uniform_fabric_off() -> void:
	var faction: FactionDefinition = load("res://data/factions/poland.tres")
	var uniform := ModelParts.faction_material(faction, &"uniform") as ShaderMaterial
	assert_false(GraphicsQuality.features(LOW)["fabric"])
	assert_true(GraphicsQuality.features(HIGH)["fabric"])
	GraphicsQuality.apply_materials(GraphicsQuality.features(LOW))
	assert_eq(uniform.get_shader_parameter(&"fabric"), 0.0)
	assert_true(uniform.get_shader_parameter(&"mask_ao") > 0.0)
	GraphicsQuality.apply_materials(GraphicsQuality.features(HIGH))
	assert_eq(uniform.get_shader_parameter(&"fabric"), ModelParts.CAMO_UNIFORM["fabric"])


## TASK-108c: the river's ripples drift on HIGH only; the river material follows the switch.
func test_river_flow_switch_drives_the_river_material() -> void:
	assert_true(GraphicsQuality.features(HIGH)["river_flow"])
	assert_false(GraphicsQuality.features(LOW)["river_flow"])
	var ground := ShaderMaterial.new()
	assert_true(
		FeatureRibbons.river_material(ground, true).get_shader_parameter(&"flow_speed") > 0.0
	)
	assert_eq(FeatureRibbons.river_material(ground, false).get_shader_parameter(&"flow_speed"), 0.0)


## TASK-330: the command line beats the player's choice in the settings, which beats detection.
func test_pick_prefers_arguments_then_the_players_choice() -> void:
	var none := PackedStringArray()
	var args := PackedStringArray(["--quality=high"])
	assert_eq(GraphicsQuality.pick(none, HIGH), HIGH)
	assert_eq(GraphicsQuality.pick(none, LOW), LOW)
	GraphicsQuality.player_choice = GraphicsQuality.Level.PERFORMANCE
	assert_eq(GraphicsQuality.pick(none, HIGH), GraphicsQuality.Level.PERFORMANCE)
	assert_eq(GraphicsQuality.pick(args, HIGH), HIGH)
	GraphicsQuality.player_choice = -1
