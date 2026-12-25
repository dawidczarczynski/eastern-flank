extends TestCase
## The graphics study's switch (TASK-317a, tools/look_study.gd) and the shipped look it must leave
## alone: the values of the default look are pinned here.

const LookStudy := preload("res://tools/look_study.gd")


func after_each() -> void:
	LookStudy.reset()


func test_default_look_is_pinned() -> void:
	LookPreset.reset()
	assert_eq(
		LookPreset.sun(),
		{
			"elevation_deg": 24.0,
			"azimuth_deg": -127.893,
			"color": Color("#ffdcb8"),
			"energy": 1.6,
			"angular_distance": 0.3,
			"shadow_blur": 0.8,
			"shadow_bias": 0.03,
			"shadow_normal_bias": 1.0,
			"ambient_energy": 0.44,
		}
	)
	assert_eq(
		LookPreset.grade(ColorGrade.DEFAULT),
		{
			"saturation": 1.05,
			"contrast": 1.3,
			"shadow_tint": Color("#1c2b3d"),
			"shadow_weight": 0.11,
			"highlight_tint": Color("#ffeacc"),
			"highlight_weight": 0.08,
			"green_shift": -0.01,
		}
	)
	assert_eq(
		LookPreset.clouds(),
		{"strength": 0.55, "scale_m": 2600.0, "speed_m": 22.0, "height_m": 2000.0}
	)
	assert_eq(
		LookPreset.air(),
		{
			"begin_m": 700.0,
			"end_m": 9000.0,
			"curve": 1.0,
			"color": Color("#c2d0dc"),
			"energy": 1.0,
			"sun_scatter": 0.18,
			"aerial_perspective": 0.4,
			"sky_affect": 0.35,
		}
	)


func test_study_values_win_and_reset_clears_them() -> void:
	var before := LookPreset.sun()
	LookPreset.set_study({"sun": {"elevation_deg": 12.0}, "air": {"begin_m": 100.0}})
	assert_eq(LookPreset.sun()["elevation_deg"], 12.0)
	assert_eq(LookPreset.sun()["energy"], before["energy"], "the rest stays")
	assert_eq(LookPreset.air()["begin_m"], 100.0)
	LookPreset.reset()
	assert_eq(LookPreset.sun(), before)
	assert_eq(LookPreset.air(), LookPreset.REAL_SIZE_AIR)


func test_unknown_name_gives_the_default() -> void:
	assert_eq(LookStudy.resolve("no_such_look"), {})
	assert_eq(LookStudy.resolve("off_rows+no_such_look"), {}, "one unknown part drops the whole")
	assert_eq(LookStudy.resolve(""), {})


func test_every_study_resolves_and_its_shader_edits_match() -> void:
	for study_name: String in LookStudy.PARTS.keys() + LookStudy.LOOKS.keys():
		var values := LookStudy.resolve(study_name)
		assert_true(not values.is_empty(), study_name)
		var codes := {}
		for edit: Array in values.get("shader_edits", []):
			var path: String = edit[0]
			if not codes.has(path):
				codes[path] = FileAccess.get_file_as_string(path)
			assert_true(
				(codes[path] as String).contains(edit[1]),
				"%s: '%s' is not in %s" % [study_name, edit[1], path]
			)
			codes[path] = (codes[path] as String).replace(edit[1], edit[2])


func test_uniform_defaults_are_replaced() -> void:
	var code := "uniform vec4 sky : source_color = vec4(0.1, 0.2, 0.3, 1.0);\nuniform float k = 0.4;\n"
	assert_eq(LookStudy.with_default(code, "k", "0.7"), code.replace("k = 0.4", "k = 0.7"))
	assert_true(
		LookStudy.with_default(code, "sky", "vec4(1.0)").contains("source_color = vec4(1.0);")
	)
	assert_eq(LookStudy.with_default(code, "missing", "1.0"), "")


## The look that touches crops, town, tracks, water and shader uniforms: every shared resource it
## changes gets its shipped value back.
func test_a_whole_look_applies_and_reset_puts_the_shipped_values_back() -> void:
	var catalog := CropCatalog.load_default()
	var town := load("res://data/map/town_look.tres") as TownLookSettings
	var water := load("res://data/map/water_look.tres") as WaterLookSettings
	var shader := load(LookStudy.WATER) as Resource
	var terrain := load(LookStudy.TERRAIN) as Resource
	var read := func() -> Array:
		var tones: Array = catalog.kinds.map(
			func(kind: Resource) -> Array: return [kind.get("colour"), kind.get("stripe_contrast")]
		)
		return [
			tones,
			town.colours,
			water.lake_deep,
			(shader.get("code") as String).md5_text(),
			(terrain.get("code") as String).md5_text(),
			LookPreset.sun(),
			TerrainTextures.cache_dir,
		]
	var before: Array = read.call()
	LookStudy.apply(LookStudy.resolve("rain"))
	var applied: Array = read.call()
	for i in before.size() - 1:
		assert_true(applied[i] != before[i], "value %d changes" % i)
	LookStudy.reset()
	assert_eq(read.call(), before)
