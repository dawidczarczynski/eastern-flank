extends TestCase
## VegetationRing, the edge of the near vegetation rings (TASK-249): the crops and the near grass
## sink and blend over a 30-60 m band (no hash dropping), a low-frequency noise moves the band by at
## most +-10 m, the far grass band grows in as the core sinks, the quality scales the ring, the
## include carries the same expression, and the shaders that use it parse.

const INCLUDE := "res://assets/shaders/vegetation_ring.gdshaderinc"
const SEED := 20240518
## Fixed values of the noisy factor: [x m, z m, distance m, height factor] (the reference's own
## output, fixed once; the shader gives the same up to float precision).
const FIXED := [
	[100.0, 200.0, 45.0, 0.338091],
	[-310.5, 42.25, 52.0, 0.131352],
	[1234.0, -876.0, 36.0, 0.949872],
	[7.0, 7.0, 25.0, 1.0],
]


static func _noise_free() -> VegetationRing:
	return VegetationRing.new(SEED, 30.0, 60.0, 0.0, 40.0)


static func _high() -> VegetationRing:
	return VegetationRing.of(
		"crop", LookPreset.vegetation(), GraphicsQuality.features(GraphicsQuality.Level.HIGH), SEED
	)


func test_the_noise_free_factor_is_full_to_30_m_and_none_from_60_m() -> void:
	var ring := _noise_free()
	var p := Vector2(12.0, 34.0)
	for d in [0.0, 10.0, 29.9, 30.0]:
		assert_eq(ring.height_factor(d, p), 1.0, "full at %.1f m" % d)
	for d in [60.0, 60.1, 75.0, 200.0]:
		assert_eq(ring.height_factor(d, p), 0.0, "none at %.1f m" % d)
	assert_true(absf(ring.height_factor(45.0, p) - 0.5) < 1.0e-6, "half at 45 m")
	var last := 1.0
	for i in 401:
		var d := 25.0 + i * 0.1
		var k := ring.height_factor(d, p)
		assert_true(k <= last + 1.0e-9, "non-increasing at %.1f m" % d)
		last = k


func test_the_blend_is_the_counterpart_of_the_height() -> void:
	var ring := _noise_free()
	var p := Vector2(-5.0, 8.0)
	assert_eq(ring.blend(30.0, p), 0.0)
	assert_eq(ring.blend(20.0, p), 0.0)
	assert_eq(ring.blend(60.0, p), 1.0)
	assert_eq(ring.blend(80.0, p), 1.0)
	for d in [31.0, 40.0, 45.0, 55.0]:
		assert_true(absf(ring.blend(d, p) + ring.height_factor(d, p) - 1.0) < 1.0e-9)


func test_the_look_values_give_the_30_to_60_m_band_with_a_noise_under_10_m() -> void:
	var ring := _high()
	assert_eq(ring.to_m, 60.0, "HIGH ring end")
	assert_eq(ring.from_m, 30.0, "band start")
	assert_true(ring.noise_m > 0.0 and ring.noise_m <= 10.0, "noise %.1f m" % ring.noise_m)
	var grass := VegetationRing.of(
		"grass", LookPreset.vegetation(), GraphicsQuality.features(GraphicsQuality.Level.HIGH), SEED
	)
	assert_eq(grass.to_m, 60.0, "grass ring end")
	assert_eq(grass.from_m, 30.0, "grass band start")


func test_the_noise_moves_the_band_at_most_10_m_and_breaks_the_circle() -> void:
	var ring := _high()
	var factors := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 400:
		var p := Vector2(rng.randf_range(-3000.0, 3000.0), rng.randf_range(-3000.0, 3000.0))
		var s := ring.shift_m(p)
		assert_true(absf(s) <= 10.0, "shift %.2f m" % s)
		# The band's edges stay within 20-70 m.
		assert_eq(ring.height_factor(20.0, p), 1.0, "full at 20 m")
		assert_eq(ring.height_factor(70.0, p), 0.0, "none at 70 m")
		factors[snappedf(ring.height_factor(45.0, p), 0.01)] = true
	assert_true(factors.size() >= 8, "%d different factors at 45 m" % factors.size())
	# Two points the same distance from the camera.
	var a := ring.height_factor(45.0, Vector2(0.0, 0.0))
	var b := ring.height_factor(45.0, Vector2(80.0, 60.0))
	assert_true(absf(a - b) > 0.01, "%.3f vs %.3f" % [a, b])


func test_the_factor_is_continuous_in_the_distance() -> void:
	var ring := _high()
	for p: Vector2 in [Vector2(0.0, 0.0), Vector2(311.0, -77.0), Vector2(-1500.0, 2200.0)]:
		for i in 700:
			var d := 10.0 + i * 0.1
			var step := absf(ring.height_factor(d + 0.1, p) - ring.height_factor(d, p))
			assert_true(step < 0.02, "step %.4f at %.1f m" % [step, d])


func test_fixed_points_give_fixed_factors() -> void:
	var ring := _high()
	for f: Array in FIXED:
		var k := ring.height_factor(f[2], Vector2(f[0], f[1]))
		assert_true(absf(k - float(f[3])) < 1.0e-5, "%s: %.6f" % [str(f), k])


func test_the_far_band_grows_in_as_the_core_sinks() -> void:
	var ring := _high()
	for p: Vector2 in [Vector2(5.0, 5.0), Vector2(-420.0, 310.0)]:
		for i in 900:
			var d := i * 0.1
			var core := ring.height_factor(d, p)
			var far := ring.far_factor(d, p)
			assert_true(absf(core + far - 1.0) < 1.0e-9, "sum at %.1f m" % d)
			assert_true(core > 0.0 or far > 0.0, "a layer stands at %.1f m" % d)


func test_lower_quality_scales_the_ring_and_the_band_together() -> void:
	var values := LookPreset.vegetation()
	var high := VegetationRing.of(
		"crop", values, GraphicsQuality.features(GraphicsQuality.Level.HIGH), SEED
	)
	var low := VegetationRing.of(
		"crop", values, GraphicsQuality.features(GraphicsQuality.Level.LOW), SEED
	)
	var k := ChunkRings.load_default().low_quality_factor
	assert_eq(high.to_m, 60.0)
	assert_true(absf(low.to_m - 60.0 * k) < 1.0e-6, "LOW end %.2f" % low.to_m)
	assert_true(absf(low.from_m / low.to_m - high.from_m / high.to_m) < 1.0e-6, "same share")
	assert_true(absf(low.noise_m - high.noise_m * k) < 1.0e-6, "noise scales")
	assert_true(absf(low.reach_m() - high.reach_m() * k) < 1.0e-6, "reach scales")


func test_the_include_carries_the_salt_and_the_expression() -> void:
	var text := FileAccess.get_file_as_string(INCLUDE)
	assert_true(text.contains("const uint RING_NOISE_SALT = %du;" % VegetationRing.NOISE_SALT))
	assert_true(text.contains("return (veg_value_noise(seed_value, p_m, ring.w, RING_NOISE_SALT)"))
	assert_true(text.contains("- 0.5) * 2.0 * ring.z;"))
	assert_true(text.contains("return 1.0 - smoothstep(ring.x + s, ring.y + s, distance_m);"))
	assert_true(text.contains("if (distance_m <= ring.x - ring.z) {"))
	assert_eq(_high().uniform(), Vector4(30.0, 60.0, _high().noise_m, _high().wavelength_m))


## The shaders that use the ring parse (a shader that does not compile lists no uniform).
func test_the_ring_shaders_parse() -> void:
	var expected := {
		"res://assets/shaders/crop_plants.gdshader": ["crop_ring", "ground_canopy", "card"],
		"res://assets/shaders/crop_compacted.gdshader": ["crop_ring", "ground_plant", "card"],
		"res://assets/shaders/grass_gpu.gdshader": ["grass_ring", "grass_tone_ramp_m", "card"],
		"res://assets/shaders/grass_compacted.gdshader": ["grass_ring", "far_band", "card"],
		"res://assets/shaders/terrain.gdshader": ["crop_canopy", "crop_canopy_ramp"],
	}
	for path: String in expected:
		var shader := load(path) as Shader
		assert_true(shader != null, path)
		if shader == null:
			continue
		var names: Array[String] = []
		for u: Dictionary in shader.get_shader_uniform_list():
			names.append(u["name"])
		for name: String in expected[path]:
			assert_true(names.has(name), "%s: %s" % [path.get_file(), name])
