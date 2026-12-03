extends TestCase
## TASK-231: the antialiasing / upscaling candidates of HIGH (GraphicsQuality.aa_settings), picked
## by --aa= or EF_AA; the default stays 4x MSAA and LOW is unchanged.

const LOW := GraphicsQuality.Level.LOW
const HIGH := GraphicsQuality.Level.HIGH


func test_parse_aa_reads_the_argument_then_the_environment() -> void:
	assert_eq(GraphicsQuality.parse_aa(PackedStringArray(), ""), &"")
	assert_eq(GraphicsQuality.parse_aa(PackedStringArray(), "TAA"), &"taa")
	assert_eq(
		GraphicsQuality.parse_aa(PackedStringArray(["--aa=fsr2_quality"]), "taa"), &"fsr2_quality"
	)
	assert_eq(GraphicsQuality.parse_aa(PackedStringArray(["--aa=bogus"]), ""), &"")
	assert_true(GraphicsQuality.parse_dynres(PackedStringArray(["--dynres"]), ""))
	assert_true(GraphicsQuality.parse_dynres(PackedStringArray(), "1"))
	assert_false(GraphicsQuality.parse_dynres(PackedStringArray(), ""))


func test_aa_modes_set_the_viewport_switches() -> void:
	var taa := GraphicsQuality.features(HIGH, &"taa")
	assert_eq(taa["msaa_3d"], Viewport.MSAA_DISABLED)
	assert_true(taa["use_taa"])
	assert_eq(taa["render_scale"], 1.0)
	var fsr := GraphicsQuality.features(HIGH, &"fsr2_quality")
	assert_eq(fsr["scaling_3d_mode"], Viewport.SCALING_3D_MODE_FSR2)
	assert_eq(fsr["render_scale"], 0.67)
	assert_false(fsr["use_taa"])
	assert_eq(fsr["msaa_3d"], Viewport.MSAA_DISABLED)
	assert_eq(GraphicsQuality.features(HIGH, &"fsr2_balanced")["render_scale"], 0.59)
	var fxaa := GraphicsQuality.features(HIGH, &"msaa2_fxaa")
	assert_eq(fxaa["msaa_3d"], Viewport.MSAA_2X)
	assert_eq(fxaa["screen_space_aa"], Viewport.SCREEN_SPACE_AA_FXAA)
	assert_eq(GraphicsQuality.features(HIGH)["aa"], &"fsr2_quality")  # the human's pick (TASK-231)


func test_low_ignores_the_aa_mode_and_dynamic_resolution() -> void:
	var low := GraphicsQuality.features(LOW, &"fsr2_quality", true)
	assert_eq(low["msaa_3d"], Viewport.MSAA_DISABLED)
	assert_false(low["use_taa"])
	assert_eq(low["scaling_3d_mode"], Viewport.SCALING_3D_MODE_BILINEAR)
	assert_eq(low["render_scale"], 0.5)
	assert_false(low["dynamic_resolution"])
	assert_true(GraphicsQuality.features(HIGH, &"msaa4", true)["dynamic_resolution"])


func test_apply_viewport_sets_temporal_aa_and_fsr2() -> void:
	var viewport := SubViewport.new()
	GraphicsQuality.apply_viewport(viewport, GraphicsQuality.features(HIGH, &"fsr2_balanced"))
	assert_eq(viewport.scaling_3d_mode, Viewport.SCALING_3D_MODE_FSR2)
	assert_true(is_equal_approx(viewport.scaling_3d_scale, 0.59))
	GraphicsQuality.apply_viewport(viewport, GraphicsQuality.features(HIGH, &"taa"))
	assert_true(viewport.use_taa)
	assert_eq(viewport.scaling_3d_mode, Viewport.SCALING_3D_MODE_BILINEAR)
	GraphicsQuality.apply_viewport(viewport, GraphicsQuality.features(LOW))
	assert_false(viewport.use_taa)
	assert_eq(viewport.screen_space_aa, Viewport.SCREEN_SPACE_AA_DISABLED)
	viewport.free()
