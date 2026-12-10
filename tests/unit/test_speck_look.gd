extends TestCase
## The far look of shrub and tree-line impostors (TASK-253b, SpeckLook): a lit top over a shaded
## underside, never darker than speck_min_luma, never smaller than ~2 px at 720p.

const INCLUDE := "res://assets/shaders/speck_look.gdshaderinc"
## The battle camera's vertical field of view (scenes/battle/battle.tscn) and a 720p frame.
const FOV_DEG := 40.0
const FRAME_PX := 720.0


func after_each() -> void:
	VisualScale.reset()
	MapScale.reset()


static func _luma(c: Color) -> float:
	return Vector3(c.r, c.g, c.b).dot(SpeckLook.LUMA)


static func _v() -> Dictionary:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	return LookPreset.vegetation()


func test_the_look_lights_the_top_over_the_underside() -> void:
	var v := _v()
	var top := float(v["speck_top"])
	var under := float(v["speck_under"])
	assert_true(top / under >= 1.5, "top / underside %.2f" % (top / under))
	assert_true(float(v["speck_min_luma"]) >= 0.06)
	var leaf := Color(0.12, 0.2, 0.06)
	var low := SpeckLook.albedo(leaf, 0.0, top, under, 0.0)
	var high := SpeckLook.albedo(leaf, 1.0, top, under, 0.0)
	assert_true(_luma(high) / _luma(low) >= 1.5, "the picture's top lighter")
	assert_eq(low.a, leaf.a)


func test_no_speck_pixel_is_darker_than_the_floor() -> void:
	var v := _v()
	var floor_luma := float(v["speck_min_luma"])
	for color in [
		Color.BLACK, Color(0.01, 0.02, 0.005), Color(0.05, 0.03, 0.02), Color(0.3, 0.4, 0.2)
	]:
		for share in [0.0, 0.5, 1.0]:
			var c := SpeckLook.albedo(
				color, share, float(v["speck_top"]), float(v["speck_under"]), floor_luma
			)
			assert_true(
				_luma(c) >= floor_luma - 1.0e-5, "%s at %.1f: %.4f" % [color, share, _luma(c)]
			)
	# A dark leaf keeps its hue: only lifted.
	var dark := SpeckLook.albedo(Color(0.01, 0.02, 0.005), 0.0, 1.0, 1.0, floor_luma)
	assert_true(dark.g > dark.r and dark.r > dark.b, "green stays green")
	# A bright one is left alone.
	var lit := SpeckLook.albedo(Color(0.3, 0.4, 0.2), 0.5, 1.0, 1.0, floor_luma)
	assert_true(lit.is_equal_approx(Color(0.3, 0.4, 0.2)))


func test_the_height_share_runs_from_the_base_to_the_top() -> void:
	assert_true(is_zero_approx(SpeckLook.height_share(1.0, 1.25, 0.12)), "the quad's bottom")
	assert_true(is_equal_approx(SpeckLook.height_share(1.0 - 0.12 / 1.25, 1.25, 0.12), 0.0))
	assert_true(is_equal_approx(SpeckLook.height_share(0.0, 1.25, 0.12), 1.0), "clamped at the top")


func test_no_item_is_smaller_than_two_pixels_at_1500_m_and_the_cover_is_kept() -> void:
	var v := _v()
	var min_angle := float(v["speck_min_angle"])
	var pixel := 2.0 * tan(deg_to_rad(FOV_DEG) * 0.5) / FRAME_PX
	var distance := MapScale.to_units(1500.0)
	for size_m in [0.3, 0.8, 1.5, 3.0, 8.0]:
		var size := MapScale.to_units(size_m)
		for dims in [1, 2]:
			var f := SpeckLook.size_floor(size, distance, min_angle, dims)
			assert_true(f.x >= 1.0, "never shrinks")
			var px := size * f.x / distance / pixel
			assert_true(px >= 2.0, "%.1f m (dims %d): %.2f px" % [size_m, dims, px])
			# The drawn cover: kept share x the grown size^dims = the item's own.
			assert_true(is_equal_approx(f.y * pow(f.x, dims), 1.0), "cover kept")
	# Near or big: untouched.
	var near := SpeckLook.size_floor(MapScale.to_units(1.0), MapScale.to_units(50.0), min_angle, 2)
	assert_eq(near, Vector2.ONE)
	assert_true(SpeckLook.kept(0.2, 0.5))
	assert_false(SpeckLook.kept(0.7, 0.5))


func test_the_shader_include_carries_the_same_formulas_and_defaults() -> void:
	var v := _v()
	var text := FileAccess.get_file_as_string(INCLUDE)
	for name in ["speck_top", "speck_under", "speck_min_luma", "speck_min_angle"]:
		var pattern := RegEx.create_from_string(r"uniform float %s = ([0-9.]+);" % name)
		var found := pattern.search(text)
		assert_true(found != null, name)
		if found != null:
			assert_true(is_equal_approx(float(found.get_string(1)), float(v[name])), name)
	for expression in [
		"const vec3 SPECK_LUMA = vec3(0.2126, 0.7152, 0.0722);",
		"clamp((1.0 - uv_y) * span - below, 0.0, 1.0)",
		"float scale = max(1.0, least / max(size, 1.0e-6));",
		"return vec2(scale, 1.0 / pow(scale, float(dims)));",
		"vec3 c = color * mix(speck_under, speck_top, clamp(share, 0.0, 1.0));",
		"c = vec3(0.8, 1.0, 0.7) * (speck_min_luma / dot(vec3(0.8, 1.0, 0.7), SPECK_LUMA));",
	]:
		assert_true(text.contains(expression), expression)
	# Both far layers use it.
	for path in [
		"res://assets/shaders/shrub_cells.glsl",
		"res://assets/shaders/shrub_impostor_body.gdshaderinc",
		"res://assets/shaders/tree_line_cells.glsl",
	]:
		var shader := FileAccess.get_file_as_string(path)
		assert_true(shader.contains("speck_size_floor("), "%s grows its far items" % path)
	for path in [
		"res://assets/shaders/shrub_impostor_body.gdshaderinc",
		"res://assets/shaders/tree_line_impostor.gdshader",
	]:
		assert_true(FileAccess.get_file_as_string(path).contains("speck_albedo("), path)


func test_the_shrub_speck_roll_is_its_own_hash_part() -> void:
	assert_eq(ShrubRules.PART_SPECK, 8)
	var text := FileAccess.get_file_as_string("res://assets/shaders/shrub_rules.gdshaderinc")
	assert_true(text.contains("SHRUB_PART_SPECK = 8"), "the shader twin")
	var rules := (
		(preload("res://tests/unit/test_shrub_rules.gd") as GDScript).make_rules(20240518)
		as ShrubRules
	)
	var a := rules.speck_roll(Vector2i(3, 4))
	assert_true(a >= 0.0 and a < 1.0)
	assert_eq(rules.speck_roll(Vector2i(3, 4)), a, "deterministic")
