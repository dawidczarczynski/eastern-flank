extends TestCase
## The PERFORMANCE quality level (TASK-343, ADR 0056): the full look with fewer light effects.

const ULTRA := GraphicsQuality.Level.ULTRA
const PERFORMANCE := GraphicsQuality.Level.PERFORMANCE
## Everything that may differ from the full look.
const CUTS: Array[String] = ["ssao", "ssil", "air_shafts", "shadow_near_splits_true"]


func test_only_the_light_effects_differ_from_the_full_look() -> void:
	var full := GraphicsQuality.features(ULTRA)
	var lighter := GraphicsQuality.features(PERFORMANCE)
	for key: String in full:
		if key in CUTS:
			assert_false(is_same(lighter.get(key), full[key]), key)
		else:
			assert_eq(lighter.get(key), full[key], key)
	for key: String in lighter:
		assert_true(full.has(key), "nothing of its own: " + key)


func test_it_can_be_asked_for_and_has_a_name() -> void:
	var args := PackedStringArray(["--quality=Performance"])
	assert_eq(GraphicsQuality.parse_override(args), PERFORMANCE)
	assert_eq(GraphicsQuality.level_name(PERFORMANCE), "PERFORMANCE")


func test_no_occlusion_and_no_bounced_light() -> void:
	var env := Environment.new()
	env.ssil_enabled = true
	GraphicsQuality.apply_environment(env, GraphicsQuality.features(PERFORMANCE))
	assert_false(env.ssao_enabled)
	assert_false(env.ssil_enabled, "one of them alone costs almost as much as both")


func test_the_near_shadows_have_two_cascades() -> void:
	var sun := DirectionalLight3D.new()
	GraphicsQuality.apply_sun(sun, GraphicsQuality.features(PERFORMANCE), true)
	assert_eq(sun.directional_shadow_mode, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS)
	sun.free()
