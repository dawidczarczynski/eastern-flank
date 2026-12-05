extends TestCase
## The per-crop materials and ground variants of TASK-250c: CropKind material data in the catalog
## (bounds, the human's pick of TASK-250a), CropMaterial's GDScript twins of
## assets/shaders/crop_material.gdshaderinc – irregular rows, clods and straw, the ridges' light and
## shade side, the meadow's tufts and flowers, the 5-50 m ground variant mix – near / far
## agreement, the scans on disk, and that the terrain material gets the values.

const INCLUDE := "res://assets/shaders/crop_material.gdshaderinc"
const MATERIAL_INCLUDE := "res://assets/shaders/terrain_material.gdshaderinc"
const GROUND_ROOT := "res://assets/third_party/textures/ground/"
const CROP_NAMES: Array[StringName] = [
	&"wheat", &"green", &"rape", &"maize", &"stubble", &"ploughed", &"meadow"
]
## The human's pick (TASK-250a "Human's pick"): the surface of each kind.
const PICK := {
	&"ploughed": CropKind.Surface.FURROWS,
	&"stubble": CropKind.Surface.DRY_MUD,
	&"wheat": CropKind.Surface.SOIL,
	&"green": CropKind.Surface.SOIL,
	&"rape": CropKind.Surface.SOIL,
	&"maize": CropKind.Surface.SOIL,
	&"meadow": CropKind.Surface.NONE,
}
## The Poly Haven scan of each crop surface (TerrainTextures.CROP_SURFACES order).
const SCAN_SOURCES: Array[String] = ["farm_furrows", "farm_soil", "dry_mud_field_001"]
## Footprints: near ground up close, the far macro bake (2 m texels).
const NEAR_FOOT_M := 0.02
const BAKE_FOOT_M := 2.0
## A low sun across the rows (30 degrees up): the lit face of a plough ridge is at least this
## share brighter than the shaded one.
const SUN_ELEVATION := deg_to_rad(30.0)
const PLOUGH_SIDE_CONTRAST := 0.25
## Irregularity: relative luminance std along and across the rows at least this.
const MIN_REL_STD := 0.02
## Near and far mean luminance agree within this share.
const NEAR_FAR_TOLERANCE := 0.03
## Fixed values of cm_hash01 from an independent Python implementation rounding every step to
## float32 as the GPU does (the GDScript twin computes in double: agreement to HASH_TOLERANCE).
const HASH_TOLERANCE := 0.01
const FIXED_HASH := [
	[Vector2i(0, 0), 0x250C1, 0.646973],
	[Vector2i(-3, 7), 0x250C4, 0.525146],
	[Vector2i(12, -5), 0x250C6, 0.392578],
]

static var _catalog: CropCatalog


func before_all() -> void:
	_catalog = CropCatalog.load_default()


func after_all() -> void:
	_catalog = null


func after_each() -> void:
	VisualScale.reset()
	MapScale.reset()
	LookPreset.reset()


func test_every_crop_kind_has_material_parameters_within_bounds() -> void:
	assert_eq(_catalog.kinds.size(), CROP_NAMES.size())
	for kind in _catalog.kinds:
		var n := String(kind.kind_name)
		assert_true(kind.surface >= 0 and kind.surface < CropKind.Surface.size(), n)
		if kind.surface != CropKind.Surface.NONE:
			assert_true(kind.surface_m >= 1.0 and kind.surface_m <= 6.0, "%s surface_m" % n)
			assert_true(
				kind.surface_strength > 0.0 and kind.surface_strength <= 1.0, "%s strength" % n
			)
			assert_true(kind.surface_on_rows >= 0.0 and kind.surface_on_rows <= 1.0, n)
			assert_true(kind.normal_strength > 0.0 and kind.normal_strength <= 2.0, "%s normal" % n)
		assert_true(kind.relief >= 0.0 and kind.relief <= 0.6, "%s relief" % n)
		assert_true(kind.shade_side >= 0.0 and kind.shade_side <= 0.8, "%s shade side" % n)
		assert_true(kind.sheen >= 0.0 and kind.sheen <= 0.3, "%s sheen" % n)
		assert_true(kind.roughness >= 0.3 and kind.roughness <= 1.0, "%s roughness" % n)
		assert_true(kind.irregularity > 0.0 and kind.irregularity <= 0.5, "%s irregularity" % n)
		assert_true(kind.irregularity_m >= 0.1 and kind.irregularity_m <= 3.0, "%s cell" % n)
		assert_true(kind.flower_share >= 0.0 and kind.flower_share <= 0.3, "%s flowers" % n)
		if not kind.ground_look:
			# Every crop has rows with relief (ridges, furrows) besides its scan.
			assert_true(kind.relief > 0.0, "%s has relief" % n)
	assert_true(_catalog.get_kind(&"ploughed").shade_side >= 0.3, "plough has a shade side")
	assert_true(_catalog.get_kind(&"meadow").flower_share > 0.0, "meadow has flowers")
	assert_true(_catalog.surface_fade_m.x < _catalog.surface_fade_m.y)
	assert_true(_catalog.surface_fade_m.x >= 30.0 and _catalog.surface_fade_m.y <= 100.0)


func test_the_materials_are_the_human_pick() -> void:
	for name: StringName in PICK:
		var kind := _catalog.get_kind(name)
		assert_eq(kind.surface, PICK[name], "%s surface" % name)
	assert_true(_catalog.get_kind(&"ploughed").scan_rows, "B1: the scan carries the furrows")
	for name: StringName in [&"stubble", &"wheat", &"green", &"rape", &"maize"]:
		assert_false(_catalog.get_kind(name).scan_rows, "B2: procedural rows on %s" % name)
	assert_true(_catalog.get_kind(&"meadow").ground_look, "A: the meadow keeps the ground layers")
	# Each crop surface folder holds the picked Poly Haven scan (credits.json).
	var credits: Array = JSON.parse_string(
		FileAccess.get_file_as_string("res://assets/third_party/credits.json")
	)
	for s in TerrainTextures.CROP_SURFACES.size():
		var folder := TerrainTextures.CROP_SURFACES[s]
		var found := false
		for entry: Dictionary in credits:
			var files: Array = entry["files"]
			if files.has("textures/ground/%s/albedo.jpg" % folder):
				found = String(entry["source_url"]).ends_with("/" + SCAN_SOURCES[s])
				assert_eq(entry["license"], "CC0-1.0", folder)
		assert_true(found, "%s is %s" % [folder, SCAN_SOURCES[s]])


func test_every_ground_layer_has_two_photoscan_variants() -> void:
	assert_eq(TerrainTextures.VARIANTS.size(), TerrainTextures.LAYERS.size())
	assert_eq(TerrainTextures.VARIANT_METRES.size(), TerrainTextures.LAYERS.size())
	var textures := 0
	for folder: String in TerrainTextures.LAYERS + TerrainTextures.VARIANTS:
		for map_name: String in TerrainTextures.SOURCE_MAPS:
			assert_true(
				FileAccess.file_exists(GROUND_ROOT + folder + "/" + map_name + ".jpg"),
				"%s/%s" % [folder, map_name]
			)
		textures += 1
	assert_true(textures >= 14, "%d ground textures" % textures)
	for i in TerrainTextures.LAYERS.size():
		assert_eq(
			TerrainTextures.FOLDERS[TerrainTextures.variant_layer(i)], TerrainTextures.VARIANTS[i]
		)
	for s in TerrainTextures.CROP_SURFACES.size():
		assert_eq(
			TerrainTextures.FOLDERS[TerrainTextures.crop_surface_layer(s)],
			TerrainTextures.CROP_SURFACES[s]
		)


func test_the_hash_gives_the_fixed_values_of_the_shader() -> void:
	for row: Array in FIXED_HASH:
		var v := CropMaterial.hash01(row[0], row[1])
		assert_true(absf(v - float(row[2])) < HASH_TOLERANCE, "%s: %f" % [row[0], v])
	# Uniform enough over a lattice patch.
	var sum := 0.0
	for j in 40:
		for i in 40:
			var h := CropMaterial.hash01(Vector2i(i - 20, j * 37), CropMaterial.CLOD_SALT)
			assert_true(h >= 0.0 and h < 1.0)
			sum += h
	assert_true(absf(sum / 1600.0 - 0.5) < 0.03, "mean %f" % (sum / 1600.0))


func test_ground_variants_mix_by_a_5_to_50_m_noise() -> void:
	var period := _catalog.variant_period_m
	assert_true(period >= 5.0 and period <= 50.0, "period %f" % period)
	var low := INF
	var high := -INF
	var near := 0.0
	var far := 0.0
	var count := 0
	for j in 50:
		for i in 50:
			var p := Vector2(-700.0 + i * 3.7, 250.0 + j * 4.3)
			var w := CropMaterial.variant_weights(p, _catalog)
			assert_true(absf(w.x + w.y - 1.0) < 1e-6, "weights sum to 1")
			assert_true(w.x >= 0.0 and w.y >= 0.0)
			assert_eq(w, CropMaterial.variant_weights(p, _catalog), "deterministic")
			low = minf(low, w.y)
			high = maxf(high, w.y)
			near += absf(w.y - CropMaterial.variant_weights(p + Vector2(1.0, 0.0), _catalog).y)
			far += absf(w.y - CropMaterial.variant_weights(p + Vector2(0.0, 60.0), _catalog).y)
			count += 1
	# Both variants show on their own somewhere.
	assert_true(low < 0.02 and high > 0.98, "weights %f .. %f" % [low, high])
	# Smooth at 1 m (above the 5 m floor), uncorrelated at 60 m (beyond the 50 m ceiling).
	assert_true(near < 0.2 * far, "1 m %f vs 60 m %f" % [near / count, far / count])


func test_variant_gains_bring_a_variant_to_its_layer_mean() -> void:
	var averages: Array = []
	for i in TerrainTextures.FOLDERS.size():
		averages.append(Color(0.1 + 0.01 * i, 0.2, 0.05 + 0.02 * i))
	var gains := CropMaterial.variant_gains(averages)
	assert_eq(gains.size(), TerrainTextures.LAYERS.size())
	for i in gains.size():
		var base: Color = averages[i]
		var other: Color = averages[TerrainTextures.variant_layer(i)]
		assert_true(absf(other.r * gains[i].x - base.r) < 1e-5, "layer %d red" % i)
		assert_true(absf(other.b * gains[i].z - base.b) < 1e-5, "layer %d blue" % i)
	# Missing averages: no gain.
	assert_eq(CropMaterial.variant_gains([])[0], Vector3.ONE)


func test_rows_straw_and_clods_are_irregular_along_and_across() -> void:
	for name: StringName in [&"ploughed", &"stubble", &"wheat", &"maize"]:
		var kind := _catalog.get_kind(name)
		var rows_on := not kind.scan_rows
		var along := _rel_std(kind, Vector2(1.0, 0.0), rows_on)
		var across := _rel_std(kind, Vector2(0.0, 1.0), rows_on)
		print("CROP MATERIAL %s relative std along %.4f across %.4f" % [name, along, across])
		assert_true(along > MIN_REL_STD, "%s along the rows %f" % [name, along])
		assert_true(across > MIN_REL_STD, "%s across the rows %f" % [name, across])
	# Without irregularity the rows are regular stripes: nothing changes along them.
	var plain := _catalog.get_kind(&"stubble").duplicate() as CropKind
	plain.irregularity = 0.0
	assert_true(_rel_std(plain, Vector2(1.0, 0.0), true) < 1e-6, "regular stripes")


func test_the_sun_lights_one_side_of_the_ridges() -> void:
	var plough := _catalog.get_kind(&"ploughed")
	var spacing := plough.row_spacing_m
	var crest := 0.5 * (1.0 + plough.shade_side)
	var rising := CropMaterial.row_slope(
		0.5 * crest * spacing, spacing, plough.relief, plough.shade_side, NEAR_FOOT_M
	)
	var falling := CropMaterial.row_slope(
		(0.5 + 0.5 * crest) * spacing, spacing, plough.relief, plough.shade_side, NEAR_FOOT_M
	)
	assert_true(rising > 0.0 and falling < 0.0, "two faces %f %f" % [rising, falling])
	for side in [-1.0, 1.0]:
		var sun := Vector2(side * cos(SUN_ELEVATION), sin(SUN_ELEVATION))
		var a := CropMaterial.lambert(rising, sun)
		var b := CropMaterial.lambert(falling, sun)
		var contrast := absf(a - b) / maxf(a, b)
		print("CROP MATERIAL plough light / shade side contrast %.3f" % contrast)
		assert_true(contrast > PLOUGH_SIDE_CONTRAST, "contrast %f" % contrast)
	# The ridges' slope averages to zero (no tilt far away) and fades where a pixel covers a row.
	var sum := 0.0
	for i in 100:
		sum += CropMaterial.row_slope(
			(i + 0.5) / 100.0 * spacing, spacing, plough.relief, plough.shade_side, NEAR_FOOT_M
		)
	assert_true(absf(sum / 100.0) < 0.01, "mean slope %f" % (sum / 100.0))
	assert_eq(CropMaterial.row_slope(0.1, spacing, plough.relief, plough.shade_side, spacing), 0.0)
	# The furrow scan's relief runs across the rows: its normals lean across (green) far more
	# than along (red) inside the sampled band.
	var normal := TerrainTextures._load_map(
		TerrainTextures.crop_surface_layer(0), "normal_gl", 64, Image.FORMAT_RGBA8
	)
	var band: Vector2 = CropMaterial.SURFACE_BANDS[0]
	var r := PackedFloat32Array()
	var g := PackedFloat32Array()
	for y in 64:
		for x in range(int(band.x * 64.0) + 1, int((band.x + band.y) * 64.0) - 1):
			var c := normal.get_pixel(x, y)
			r.append(c.r)
			g.append(c.g)
	assert_true(_std(g) > 1.5 * _std(r), "across %f along %f" % [_std(g), _std(r)])


func test_meadow_has_tufts_and_flower_specks_that_fade_to_their_mean() -> void:
	var meadow := _catalog.get_kind(&"meadow")
	var flowers := 0
	var count := 0
	var cells := {}
	for j in 160:
		for i in 160:
			var p := Vector2(40.0 + i * 0.061, -12.0 + j * 0.059)
			var w := CropMaterial.flower_weight(p, meadow.flower_share, NEAR_FOOT_M)
			if w.x > 0.5:
				flowers += 1
				cells[Vector2i((p / CropMaterial.FLOWER_CELL_M).floor())] = w.y
			count += 1
	assert_true(flowers > 0, "flower specks show up close")
	var both := cells.values()
	assert_true(both.has(0.0) and both.has(1.0), "white and pink specks")
	# Far away (a pixel over a speck) the specks take their mean share.
	var far := CropMaterial.flower_weight(Vector2(3.0, 4.0), meadow.flower_share, 1.0)
	var near_share := float(flowers) / count
	assert_true(absf(far.x - near_share) < 0.01, "near %f far %f" % [near_share, far.x])
	# The ochre tufts' far share equals their near mean (the shader's CM_OCHRE_MEAN).
	var ochre := 0.0
	var n := 0
	for j in 80:
		for i in 80:
			var p := Vector2(i * 0.773, j * 0.691)
			ochre += smoothstep(
				CropMaterial.OCHRE_BAND.x,
				CropMaterial.OCHRE_BAND.y,
				CropMaterial.value_noise(p, meadow.irregularity_m, CropMaterial.TUFT_SALT)
			)
			n += 1
	print("CROP MATERIAL ochre mean %.4f" % (ochre / n))
	assert_true(absf(ochre / n - CropMaterial.OCHRE_MEAN) < 0.02, "ochre mean %f" % (ochre / n))
	# Tufts give darker hollows and brighter tops.
	var low := INF
	var high := -INF
	for i in 200:
		var t := CropMaterial.tuft_factor(
			Vector2(i * 0.11, 3.0), meadow.irregularity_m, meadow.irregularity, NEAR_FOOT_M
		)
		low = minf(low, t.y)
		high = maxf(high, t.y)
	assert_true(low < 0.95 and high > 1.05, "tufts %f .. %f" % [low, high])


func test_fine_detail_is_skipped_beyond_the_near_band_where_its_mean_stays() -> void:
	var fade := _catalog.detail_fade_m
	assert_true(fade.x >= _catalog.surface_fade_m.x and fade.x < fade.y and fade.y <= 120.0)
	assert_eq(CropMaterial.detail_keep(fade.x - 1.0, _catalog), 1.0)
	assert_eq(CropMaterial.detail_keep(fade.y, _catalog), 0.0)
	assert_eq(CropMaterial.detail_keep(1.0e5, _catalog), 0.0, "the far macro bake")
	# The shader's far stand-ins are the twins' far values.
	var meadow := _catalog.get_kind(&"meadow")
	var far_tuft := CropMaterial.tuft_factor(Vector2(3.0, 4.0), meadow.irregularity_m, 0.2, 10.0)
	assert_true(
		far_tuft.is_equal_approx(Vector3.ONE.lerp(CropMaterial.OCHRE, CropMaterial.OCHRE_MEAN))
	)
	var text := FileAccess.get_file_as_string(INCLUDE)
	assert_true(text.contains("return mix(vec3(1.0), CM_OCHRE, CM_OCHRE_MEAN);"))
	var flower_mean := (
		"return vec2(share * PI * CM_FLOWER_RADIUS_M * CM_FLOWER_RADIUS_M"
		+ " / (CM_FLOWER_CELL_M * CM_FLOWER_CELL_M), 0.5);"
	)
	assert_true(text.contains(flower_mean))


func test_near_and_far_crop_luminance_agree() -> void:
	for kind in _catalog.kinds:
		var rows_on := not kind.scan_rows
		var near := 0.0
		var count := 0
		for i in 3000:
			# A low-discrepancy walk over a 30 x 30 m patch.
			var p := Vector2(
				fposmod(i * 0.6180339 * 30.0, 30.0) + 100.0, fposmod(i * 0.7548777 * 30.0, 30.0)
			)
			near += CropMaterial.luminance(kind, p, NEAR_FOOT_M, rows_on)
			count += 1
		near /= count
		var far := CropMaterial.luminance(kind, Vector2(110.0, 13.0), BAKE_FOOT_M, rows_on)
		var diff := absf(near - far) / far
		print("CROP MATERIAL %s near %.4f far %.4f (%.3f)" % [kind.kind_name, near, far, diff])
		assert_true(diff < NEAR_FAR_TOLERANCE, "%s: near %f far %f" % [kind.kind_name, near, far])
	# A scan divided by its mean (TerrainTextures average) keeps the parcel's mean colour.
	for s in TerrainTextures.CROP_SURFACES.size():
		var layer := TerrainTextures.crop_surface_layer(s)
		var albedo := TerrainTextures._load_map(layer, "albedo", 64, Image.FORMAT_RGBA8)
		var mean := TerrainTextures._average_color(albedo, layer)
		var sum := Vector3.ZERO
		for y in 64:
			for x in 64:
				var c := albedo.get_pixel(x, y).srgb_to_linear()
				sum += Vector3(c.r / mean.r, c.g / mean.g, c.b / mean.b)
		sum /= 64.0 * 64.0
		assert_true(
			absf(sum.x - 1.0) < 0.03 and absf(sum.y - 1.0) < 0.03 and absf(sum.z - 1.0) < 0.03,
			"%s scan over its mean %s" % [TerrainTextures.CROP_SURFACES[s], sum]
		)


func test_the_include_carries_the_reference_constants() -> void:
	var text := FileAccess.get_file_as_string(INCLUDE)
	var expected := {
		"CM_VARIANT_SALT": CropMaterial.VARIANT_SALT,
		"CM_SURFACE_SALT": CropMaterial.SURFACE_SALT,
		"CM_JITTER_SALT": CropMaterial.JITTER_SALT,
		"CM_CLOD_SALT": CropMaterial.CLOD_SALT,
		"CM_TUFT_SALT": CropMaterial.TUFT_SALT,
		"CM_FLOWER_SALT": CropMaterial.FLOWER_SALT,
	}
	var regex := RegEx.create_from_string("const uint (CM_\\w+) = (\\d+)u;")
	var found := {}
	for m in regex.search_all(text):
		found[m.get_string(1)] = m.get_string(2).to_int()
	for key: String in expected:
		assert_eq(found.get(key, -1), expected[key], key)
	assert_eq(found.size(), expected.size(), "every salt is checked")
	var floats := {
		"CM_JITTER_ALONG_M": CropMaterial.JITTER_ALONG_M,
		"CM_GRAIN_FADE_FROM": CropMaterial.AA_GRAIN_FADE.x,
		"CM_GRAIN_FADE_TO": CropMaterial.AA_GRAIN_FADE.y,
		"CM_GRAIN_FINE": CropMaterial.GRAIN_FINE,
		"CM_OCHRE_MEAN": CropMaterial.OCHRE_MEAN,
		"CM_FLOWER_CELL_M": CropMaterial.FLOWER_CELL_M,
		"CM_FLOWER_RADIUS_M": CropMaterial.FLOWER_RADIUS_M,
		"CM_FLOWER_FADE_FROM": CropMaterial.AA_FLOWER_FADE.x,
		"CM_FLOWER_FADE_TO": CropMaterial.AA_FLOWER_FADE.y,
	}
	var float_regex := RegEx.create_from_string("const float (CM_\\w+) = ([0-9.]+);")
	var float_found := {}
	for m in float_regex.search_all(text):
		float_found[m.get_string(1)] = m.get_string(2).to_float()
	for key: String in floats:
		assert_true(absf(float_found.get(key, -1.0) - floats[key]) < 1e-6, key)
	var vec_regex := RegEx.create_from_string("const vec[23] (CM_\\w+) = vec[23]\\(([^)]*)\\);")
	var vectors := {}
	for m in vec_regex.search_all(text):
		vectors[m.get_string(1)] = Array(m.get_string(2).split_floats(","))
	_assert_close(
		vectors.get("CM_OCHRE", []),
		[CropMaterial.OCHRE.x, CropMaterial.OCHRE.y, CropMaterial.OCHRE.z]
	)
	_assert_close(
		vectors.get("CM_SALT_OFFSET", []), [CropMaterial.SALT_OFFSET.x, CropMaterial.SALT_OFFSET.y]
	)
	_assert_close(
		vectors.get("CM_OCHRE_BAND", []), [CropMaterial.OCHRE_BAND.x, CropMaterial.OCHRE_BAND.y]
	)
	for step in [
		"vec2 p = vec2(c) + float(salt & 1023u) * CM_SALT_OFFSET;",
		"vec3 p3 = fract(vec3(p.xyx) * 0.1031);",
		"p3 += dot(p3, p3.yzx + 33.33);",
		"return fract((p3.x + p3.y) * p3.z);",
		"vec2 p = vec2(along_m, across_m * CM_JITTER_ALONG_M / (3.0 * spacing_m));",
		"* 0.5 * irregularity * spacing_m;",
		"float crest = 0.5 * (1.0 + asym);",
		"return 1.0 + sheen * (plant - frac);",
	]:
		assert_true(text.contains(step), "include has: %s" % step)
	var material := FileAccess.get_file_as_string(MATERIAL_INCLUDE)
	assert_true(material.contains('#include "%s"' % INCLUDE), "the ground includes it")
	for call in [
		"cm_variant_weight(xz * metres_per_unit, CM_VARIANT_SALT)",
		# The variant reads the old anti-tiling sample's scale (its coarse mip, its cost).
		"far_inv = 1.0 / (variant_rep * far_scale);",
		"cm_row_jitter(along, across, row.x, grain.y * detail_k)",
		"cm_clod_factor(xz_m, grain.z, grain.y * detail_k, foot_m)",
		"float detail_k = material_on ? cm_detail_keep(view_m) : 0.0;",
		"cm_tuft(xz_m, grain.z, grain.y, foot_m)",
		"cm_flower(xz_m, grain.w, foot_m)",
		"cm_sheen(plant, row.y, relief.w)",
	]:
		assert_true(material.contains(call), "the ground calls %s" % call)


func test_the_terrain_material_gets_the_catalog_materials() -> void:
	var quality := {"terrain_texture_size": 32}
	var material := TerrainGround.material(quality)
	assert_eq(material.get_shader_parameter(&"ground_variants"), true)
	assert_eq(
		(material.get_shader_parameter(&"variant_repeat") as PackedFloat32Array).size(),
		TerrainTextures.LAYERS.size()
	)
	assert_eq(material.get_shader_parameter(&"cm_variant_period_m"), _catalog.variant_period_m)
	var names: Array[String] = []
	for entry in TerrainGround.SHADER.get_shader_uniform_list():
		names.append(String(entry["name"]))
	for uniform_name in ["crop_surface", "crop_relief", "crop_grain", "variant_gain"]:
		assert_true(names.has(uniform_name), "the shader compiles with %s" % uniform_name)
	VisualScale.apply(VisualScale.TRUE_PRESET)
	TerrainGround.set_parcels(material, _fields_map(), quality)
	assert_eq(material.get_shader_parameter(&"crop_material_on"), true)
	var surfaces: PackedVector4Array = material.get_shader_parameter(&"crop_surface")
	assert_eq(surfaces.size(), FieldParcels.CROPS.size())
	var plough := _catalog.get_kind(&"ploughed")
	assert_eq(
		surfaces[FieldParcels.Kind.PLOUGHED],
		Vector4(
			TerrainTextures.crop_surface_layer(0),
			plough.surface_m,
			plough.surface_strength,
			plough.surface_on_rows
		)
	)
	assert_eq(surfaces[FieldParcels.Kind.MEADOW].x, -1.0, "the meadow has no scan")
	assert_eq(surfaces[FieldParcels.Kind.BALK].x, -1.0, "the balk has no material")
	assert_eq(material.get_shader_parameter(&"crop_surface_fade_m"), _catalog.surface_fade_m)


func test_balanced_keeps_the_crop_materials_off() -> void:
	var material := ShaderMaterial.new()
	material.shader = TerrainGround.SHADER
	TerrainGround.set_parcels(material, _fields_map())
	assert_true(material.get_shader_parameter(&"crop_material_on") != true)


func _assert_close(actual: Array, expected: Array) -> void:
	assert_eq(actual.size(), expected.size(), "%s" % [actual])
	for i in mini(actual.size(), expected.size()):
		assert_true(
			absf(float(actual[i]) - float(expected[i])) < 1e-5, "%s vs %s" % [actual, expected]
		)


## Relative std of the kind's procedural luminance along `dir` (metres) through a point, near.
func _rel_std(kind: CropKind, dir: Vector2, rows_on: bool) -> float:
	var values := PackedFloat32Array()
	for i in 400:
		values.append(
			CropMaterial.luminance(
				kind, Vector2(20.0, 7.13) + dir * (i * 0.037), NEAR_FOOT_M, rows_on
			)
		)
	var mean := 0.0
	for v in values:
		mean += v
	mean /= values.size()
	return _std(values) / mean


static func _std(values: PackedFloat32Array) -> float:
	var mean := 0.0
	for v in values:
		mean += v
	mean /= values.size()
	var sum := 0.0
	for v in values:
		sum += (v - mean) * (v - mean)
	return sqrt(sum / values.size())


func _fields_map() -> ParcelMap:
	var grid := preload("res://tests/fixtures.gd").plains_grid(4)
	for c in grid.coords():
		grid.set_terrain(c, Terrain.Type.FIELDS)
	return FieldParcels.bake(grid, 1.0, Rect2(-2.0, -2.0, 4.0, 4.0))
