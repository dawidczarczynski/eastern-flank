extends TestCase
## The per-parcel variation of the `true` farmland look (TASK-250b): CropLook's GDScript twins of
## assets/shaders/parcel_variation.gdshaderinc and the terrain material's headland – the hashed
## tone / saturation shift per parcel id (bounds, determinism, neighbours on the Suwałki map), the
## include's constants and fixed hash values, the 5-50 m soil patches, the tramlines, the headland
## with its grass margin and the entrance gaps, and near / far (macro bake) agreement.

const Fixtures := preload("res://tests/fixtures.gd")
const INCLUDE := "res://assets/shaders/parcel_variation.gdshaderinc"
const MATERIAL_INCLUDE := "res://assets/shaders/terrain_material.gdshaderinc"
## The standing crops share their card code (TASK-249: crop_plants and crop_compacted include it).
const CROP_CARD := "res://assets/shaders/crop_card.gdshaderinc"
const CROP_PLANTS := "res://assets/shaders/crop_plants.gdshader"
## Bounds of the per-parcel shifts the look may use (the catalog's values stay inside).
const MAX_TONE_SHIFT := 0.12
const MAX_SATURATION_SHIFT := 0.2
## Two neighbouring parcels differ when the tone or the saturation shift differs by at least this
## share of its bound.
const NEIGHBOUR_MIN_SHARE := 0.25
## The pixel footprint of the far macro bake (TerrainMacro, 2 m texels) and of the near ground.
const BAKE_FOOT_M := 2.0
const NEAR_FOOT_M := 0.1
## Fixed hash values, computed by an independent (Python, uint32) implementation of the shader's
## pv_hash: (id) -> [pv_hash(id, PV_TONE_SALT), tone shift, saturation shift] with the shipped
## bounds 0.1 / 0.15.
const FIXED := {
	0: [393506881, -0.081676, -0.064381],
	1: [4183074270, 0.094790, -0.016816],
	2: [3061341970, 0.042555, -0.066654],
	57: [2997195340, 0.039568, 0.043347],
	127: [3388445634, 0.057787, -0.042589],
}

static var _catalog: CropCatalog


func before_all() -> void:
	_catalog = CropCatalog.load_default()


func after_all() -> void:
	_catalog = null


func after_each() -> void:
	VisualScale.reset()
	MapScale.reset()
	LookPreset.reset()


func test_the_shift_is_deterministic_within_its_bounds_and_spread() -> void:
	assert_true(_catalog.tone_shift > 0.0 and _catalog.tone_shift <= MAX_TONE_SHIFT)
	assert_true(
		_catalog.saturation_shift > 0.0 and _catalog.saturation_shift <= MAX_SATURATION_SHIFT
	)
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for id in CropLook.PARCEL_IDS:
		var shift := CropLook.parcel_shift(id, _catalog)
		assert_eq(shift, CropLook.parcel_shift(id, _catalog), "id %d deterministic" % id)
		assert_true(absf(shift.x) <= _catalog.tone_shift, "tone of %d" % id)
		assert_true(absf(shift.y) <= _catalog.saturation_shift, "saturation of %d" % id)
		low = low.min(shift)
		high = high.max(shift)
	# The ids use most of the range on both sides.
	assert_true(low.x < -0.8 * _catalog.tone_shift and high.x > 0.8 * _catalog.tone_shift)
	assert_true(
		low.y < -0.8 * _catalog.saturation_shift and high.y > 0.8 * _catalog.saturation_shift
	)


func test_the_hash_gives_the_fixed_values_of_the_shader() -> void:
	for id: int in FIXED:
		var row: Array = FIXED[id]
		assert_eq(CropLook.parcel_hash(id, CropLook.TONE_SALT), row[0], "hash of %d" % id)
		var shift := CropLook.parcel_shift(id, _catalog)
		assert_true(absf(shift.x - row[1]) < 1e-5, "tone of %d: %f" % [id, shift.x])
		assert_true(absf(shift.y - row[2]) < 1e-5, "saturation of %d: %f" % [id, shift.y])
	# Negative lattice coordinates are taken as uint32, as the shader's uint(int) does.
	assert_eq(CropLook.parcel_hash(-5, 7), 1763641121)
	assert_true(absf(CropLook.lattice(Vector2i(-3, 4), CropLook.PATCH_SALT + 2) - 0.553266) < 1e-5)


func test_the_include_carries_the_reference_constants() -> void:
	var text := FileAccess.get_file_as_string(INCLUDE)
	var expected := {
		"PV_TONE_SALT": CropLook.TONE_SALT,
		"PV_SATURATION_SALT": CropLook.SATURATION_SALT,
		"PV_PATCH_SALT": CropLook.PATCH_SALT,
		"PV_ENTRANCE_SALT": CropLook.ENTRANCE_SALT,
		"PV_MUL_A": CropLook.MUL_A,
		"PV_MUL_B": CropLook.MUL_B,
		"PV_ADD_B": CropLook.ADD_B,
		"PV_MIX_A": CropLook.MIX_A,
		"PV_MIX_B": CropLook.MIX_B,
	}
	var regex := RegEx.create_from_string("const uint (PV_\\w+) = (\\d+)u;")
	var found := {}
	for m in regex.search_all(text):
		found[m.get_string(1)] = m.get_string(2).to_int()
	for key: String in expected:
		assert_eq(found.get(key, -1), expected[key], key)
	assert_eq(found.size(), expected.size(), "every constant is checked")
	# The hash's steps, in the reference's order.
	for step in [
		"uint h = (a * PV_MUL_A) ^ ((b + PV_ADD_B) * PV_MUL_B);",
		"h ^= h >> 15u;\n\th *= PV_MIX_A;\n\th ^= h >> 12u;\n\th *= PV_MIX_B;\n\th ^= h >> 15u;",
		"float(pv_hash(a, b) >> 8u) / 16777216.0",
		"uint salt = PV_PATCH_SALT + uint(id) * 2u;",
	]:
		assert_true(text.contains(step), "include has: %s" % step)
	var material := FileAccess.get_file_as_string(MATERIAL_INCLUDE)
	assert_true(material.contains('#include "%s"' % INCLUDE), "the ground includes it")
	assert_true(material.contains("pv_parcel_shift(parcel_id)"))
	assert_true(material.contains("pv_patch_factor(xz_m, parcel_id, foot_m)"))
	var plants := FileAccess.get_file_as_string(CROP_CARD)
	assert_true(plants.contains('#include "%s"' % INCLUDE), "the standing crops include it")
	assert_true(plants.contains("pv_parcel_shift(parcel_id)"))


func test_the_terrain_and_the_crops_get_the_catalog_values() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var material := ShaderMaterial.new()
	material.shader = TerrainGround.SHADER
	TerrainGround.set_parcels(material, _fields_map())
	# Both shaders compile with the include (a failed compile lists no uniforms).
	for shader: Shader in [TerrainGround.SHADER, load(CROP_PLANTS) as Shader]:
		var names: Array[String] = []
		for entry in shader.get_shader_uniform_list():
			names.append(String(entry["name"]))
		assert_true(
			names.has("pv_shift") and names.has("pv_patch"), "%s uniforms" % shader.resource_path
		)
	assert_eq(
		material.get_shader_parameter(&"pv_shift"),
		Vector2(_catalog.tone_shift, _catalog.saturation_shift)
	)
	assert_eq(material.get_shader_parameter(&"pv_patch_periods_m"), _catalog.patch_periods_m)
	assert_eq(material.get_shader_parameter(&"headland_m"), _catalog.headland_m)
	assert_eq(material.get_shader_parameter(&"headland_tone"), _catalog.headland_tone)
	assert_eq(material.get_shader_parameter(&"headland_margin_m"), _catalog.margin_m)
	assert_eq(
		material.get_shader_parameter(&"pv_entrance"),
		Vector3(_catalog.entrance_m, _catalog.entrance_cell_m, _catalog.entrance_chance)
	)


func test_neighbouring_suwalki_parcels_differ_in_shift() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var imported := ImportedMap.find(Scenario.SUWALKI_MAP_ID)
	var real := BattleCover.parcels_for_battle(null, "suwalki_battle", 1)
	assert_true(real != null)
	var look := CoverLook.make(LandCover.from_imported(imported))
	var rect := imported.hex_world_rect().grow(MapView.EXTENT + MapView.PARCEL_MARGIN)
	var map := FieldParcels.bake(Fixtures.plains_grid(8), 1.0, rect, 5.0, {}, look, real)
	var pairs := 0
	var differ := 0
	for i in real.pieces.size():
		var id_i := _variation_id(real.pieces[i])
		for n in map.real_neighbours[i]:
			var id_n := _variation_id(real.pieces[n])
			if n <= i or id_n == id_i:
				continue
			pairs += 1
			var d := (
				(CropLook.parcel_shift(id_i, _catalog) - CropLook.parcel_shift(id_n, _catalog))
				. abs()
			)
			if (
				d.x >= NEIGHBOUR_MIN_SHARE * _catalog.tone_shift
				or d.y >= NEIGHBOUR_MIN_SHARE * _catalog.saturation_shift
			):
				differ += 1
	assert_true(pairs > 500, "neighbour pairs: %d" % pairs)
	var share := float(differ) / pairs
	print(
		(
			"PARCEL VARIATION suwalki: %d of %d neighbour pairs differ (%.1f %%)"
			% [differ, pairs, share * 100.0]
		)
	)
	assert_true(share >= 0.9, "neighbours that differ: %.3f" % share)


func test_soil_patches_have_their_amplitude_and_a_5_to_50_m_scale() -> void:
	var periods := _catalog.patch_periods_m
	assert_true(periods.x >= 5.0 and periods.y <= 50.0 and periods.x < periods.y, "%s" % periods)
	assert_true(_catalog.patch_amplitude > 0.0 and _catalog.patch_amplitude <= 0.2)
	var low := INF
	var high := -INF
	var near := 0.0
	var far := 0.0
	var count := 0
	for j in 60:
		for i in 60:
			var p := Vector2(1000.0 + i * 3.1, -400.0 + j * 2.9)
			var f := CropLook.patch_factor(p, 17, NEAR_FOOT_M, _catalog)
			low = minf(low, f)
			high = maxf(high, f)
			near += absf(
				f - CropLook.patch_factor(p + Vector2(1.0, 0.0), 17, NEAR_FOOT_M, _catalog)
			)
			far += absf(
				f - CropLook.patch_factor(p + Vector2(60.0, 0.0), 17, NEAR_FOOT_M, _catalog)
			)
			count += 1
	assert_true(low >= 1.0 - _catalog.patch_amplitude and high <= 1.0 + _catalog.patch_amplitude)
	# The patches use a good part of their range.
	assert_true(high - low > _catalog.patch_amplitude, "range %f .. %f" % [low, high])
	# Smooth at 1 m (above the 5 m floor), uncorrelated at 60 m (beyond the 50 m ceiling).
	assert_true(near / count < 0.2 * far / count, "1 m %f vs 60 m %f" % [near / count, far / count])
	# Another parcel gets another pattern.
	var p0 := Vector2(1033.0, -377.0)
	assert_true(
		(
			absf(
				(
					CropLook.patch_factor(p0, 17, 0.1, _catalog)
					- CropLook.patch_factor(p0, 18, 0.1, _catalog)
				)
			)
			> 1e-4
		)
	)
	# Far away (a pixel over half the coarse period) the patches fade out: no shimmer.
	assert_eq(CropLook.patch_factor(p0, 17, periods.y, _catalog), 1.0)


## Inside-parcel luminance variation at 5-50 m on the reference: before TASK-250b a parcel's colour
## was one value (relative std 0 on the reference, the 60 m mottle aside); now the patches give it
## a relative std above the threshold taken from the measurement (the reference measures 0.057,
## Implementation notes of TASK-250b).
func test_a_parcel_varies_inside_at_the_5_to_50_m_scale() -> void:
	var stats := _luminance_stats(23, Rect2(500.0, 500.0, 200.0, 120.0), 2.0, BAKE_FOOT_M, false)
	var rel_std := stats.y / stats.x
	print("PARCEL VARIATION inside-parcel relative luminance std: %.4f" % rel_std)
	assert_true(rel_std >= 0.045, "relative std %.4f" % rel_std)


func test_tramlines_repeat_at_the_kind_spacing_with_their_width() -> void:
	var values := LookPreset.vegetation()
	var gauge: float = values["crop_gauge_m"]
	var track: float = values["crop_track_m"]
	var dark: float = values["crop_tram_dark"]
	var wheat := _catalog.get_kind(&"wheat")
	assert_eq(wheat.tramline_m, 18.0)
	assert_eq(_catalog.get_kind(&"meadow").tramline_m, 0.0)
	var tram := wheat.tramline_m
	var row := wheat.row_spacing_m
	# The dark runs over three periods, sampled every 1 cm.
	var runs: Array[Vector2] = []
	var start := -1.0
	for k in 5400:
		var x := k * 0.01
		var is_dark := (
			CropLook.tram_factor(x, tram, row, gauge, track, dark, 0.001) < 0.5 * (1.0 + dark)
		)
		if is_dark and start < 0.0:
			start = x
		elif not is_dark and start >= 0.0:
			runs.append(Vector2(start, x))
			start = -1.0
	# Two tracks per period (the run around 0 is split by the window's start).
	assert_true(runs.size() >= 5 and runs.size() <= 7, "runs %s" % [runs])
	var width := 2.0 * (0.5 * track + 0.25 * row)
	for r in runs.slice(1, runs.size() - 1):
		assert_true(absf((r.y - r.x) - width) < 0.03, "track width %f" % (r.y - r.x))
	# The second run of a period lies `gauge` after the first, the next pair `tram` later.
	var centre := func(r: Vector2) -> float: return 0.5 * (r.x + r.y)
	var gap: float = centre.call(runs[2]) - centre.call(runs[1])
	var period: float = centre.call(runs[3]) - centre.call(runs[1])
	assert_true(
		absf(gap - gauge) < 0.02 or absf(gap - (tram - gauge)) < 0.02, "gap %f %s" % [gap, runs]
	)
	assert_true(absf(period - tram) < 0.02, "period %f" % period)
	# No tramlines on a kind without them; far away the mean of the tracks.
	assert_eq(CropLook.tram_factor(0.9, 0.0, row, gauge, track, dark, 0.001), 1.0)
	var mean := 0.0
	for k in 1800:
		mean += CropLook.tram_factor(k * 0.01, tram, row, gauge, track, dark, 0.001)
	mean /= 1800.0
	var far := CropLook.tram_factor(3.3, tram, row, gauge, track, dark, BAKE_FOOT_M)
	assert_true(absf(far - mean) < 0.005, "far %f vs mean %f" % [far, mean])


func test_the_headland_has_turned_rows_and_a_grass_margin() -> void:
	var c := _catalog
	# Headland and margin fit inside the exact-edge range beyond a hedge balk (RealParcels).
	assert_true(c.headland_m >= 4.0 and c.headland_m <= 8.0, "headland %f" % c.headland_m)
	assert_true(c.headland_m + RealParcels.balk_half_m(3) <= RealParcels.EDGE_RANGE_M)
	assert_true(c.margin_m > 0.5 and c.margin_m < 0.5 * c.headland_m)
	assert_eq(CropLook.edge_zone(0.0, c), CropLook.Zone.MARGIN)
	assert_eq(CropLook.edge_zone(c.margin_m - 0.01, c), CropLook.Zone.MARGIN)
	assert_eq(CropLook.edge_zone(c.margin_m + 0.01, c), CropLook.Zone.HEADLAND)
	assert_eq(CropLook.edge_zone(c.headland_m - 0.01, c), CropLook.Zone.HEADLAND)
	assert_eq(CropLook.edge_zone(c.headland_m + 0.01, c), CropLook.Zone.FIELD)
	# In the headland the rows are measured from the edge: they run along it.
	assert_eq(CropLook.row_across(123.4, 3.0, c), 3.0)
	assert_eq(CropLook.row_across(123.4, c.headland_m + 1.0, c), 123.4)
	# The headland tone shows near and in the bake, not where a pixel covers the strip.
	assert_eq(CropLook.headland_factor(3.0, NEAR_FOOT_M, c), c.headland_tone)
	assert_eq(CropLook.headland_factor(3.0, BAKE_FOOT_M, c), c.headland_tone)
	assert_eq(CropLook.headland_factor(3.0, c.headland_m, c), 1.0)
	assert_eq(CropLook.headland_factor(c.headland_m + 0.5, NEAR_FOOT_M, c), 1.0)
	assert_true(c.headland_tone < 1.0)
	# The margin is grass: greener than the plough and the stubble.
	var margin := c.margin_colour
	assert_true(margin.g > margin.r and margin.g > margin.b, "margin %s" % margin)
	assert_eq(CropLook.margin_weight(0.3, NEAR_FOOT_M, c), 1.0)
	assert_eq(CropLook.margin_weight(c.margin_m + 0.5, NEAR_FOOT_M, c), 0.0)
	assert_eq(CropLook.margin_weight(0.3, 5.0 * c.margin_m, c), 0.0)


func test_entrance_gaps_have_their_width_and_a_bounded_count() -> void:
	var c := _catalog
	assert_true(c.entrance_m >= 4.0 and c.entrance_m <= 12.0)
	assert_true(c.entrance_cell_m > 4.0 * c.entrance_m)
	# Scanned along a 1.5 km track edge every 5 cm: every run has the gap width and lies where
	# entrance_centres says.
	var id := 41
	var code := 77
	var centres := CropLook.entrance_centres(id, code, -500.0, 1000.0, c)
	var runs: Array[Vector2] = []
	var start := INF
	for k in 30000:
		var s := -500.0 + k * 0.05
		var inside := CropLook.in_entrance(id, code, s, c)
		assert_eq(inside, CropLook.in_entrance(id, code, s, c))
		if inside and start == INF:
			start = s
		elif not inside and start != INF:
			runs.append(Vector2(start, s))
			start = INF
	assert_eq(runs.size(), centres.size(), "runs %s centres %s" % [runs, centres])
	for i in runs.size():
		var r := runs[i]
		assert_true(absf((r.y - r.x) - c.entrance_m) <= 0.1, "gap width %f" % (r.y - r.x))
		assert_true(absf(0.5 * (r.x + r.y) - centres[i]) <= 0.1)
	# Per 300 m edge: never more than one gap per cell, on average about the chance per cell.
	var total := 0
	var with_gap := 0
	var most := 0
	for k in 400:
		var n := (
			CropLook
			. entrance_centres(k % 128, 1 + (k * 37) % 254, k * 53.0, k * 53.0 + 300.0, c)
			. size()
		)
		total += n
		most = maxi(most, n)
		with_gap += 1 if n > 0 else 0
	assert_true(most <= ceili(300.0 / c.entrance_cell_m) + 1, "most %d" % most)
	var expected := 300.0 / c.entrance_cell_m * c.entrance_chance
	assert_true(
		absf(total / 400.0 - expected) < 0.2 * expected, "mean %f vs %f" % [total / 400.0, expected]
	)
	assert_true(with_gap > 200, "edges with a gap: %d of 400" % with_gap)


## The shader's edge zones are the twins' (TASK-250b review: hand-mirrored logic is checked): the
## anti-aliasing constants, each zone function's smoothstep arguments and thresholds, and the
## terrain material calling them as CropLook composes them.
func test_the_shader_edge_zones_use_the_twins_arguments() -> void:
	var text := FileAccess.get_file_as_string(INCLUDE)
	var expected := {
		"PV_PATCH_FADE_FROM": CropLook.AA_PATCH_FADE.x,
		"PV_PATCH_FADE_TO": CropLook.AA_PATCH_FADE.y,
		"PV_TRAM_FADE_FROM": CropLook.AA_TRAM_FADE.x,
		"PV_TRAM_FADE_TO": CropLook.AA_TRAM_FADE.y,
		"PV_MARGIN_FADE_FROM": CropLook.AA_MARGIN_FADE.x,
		"PV_MARGIN_FADE_TO": CropLook.AA_MARGIN_FADE.y,
		"PV_STRIP_FADE_FROM": CropLook.AA_STRIP_FADE.x,
		"PV_STRIP_FADE_TO": CropLook.AA_STRIP_FADE.y,
		"PV_EDGE_AA": CropLook.AA_EDGE,
		"PV_EDGE_TRACK": float(CropLook.EDGE_TRACK),
	}
	var regex := RegEx.create_from_string("const float (PV_\\w+) = ([-0-9.]+);")
	var found := {}
	for m in regex.search_all(text):
		found[m.get_string(1)] = m.get_string(2).to_float()
	for key: String in expected:
		assert_true(absf(found.get(key, -1.0) - float(expected[key])) < 1e-6, key)
	assert_eq(found.size(), expected.size(), "every float constant is checked")
	for step in [
		# patch_factor / tram_factor fades
		"smoothstep(PV_PATCH_FADE_FROM, PV_PATCH_FADE_TO, foot_m / pv_patch_periods_m.x)",
		"smoothstep(PV_PATCH_FADE_FROM, PV_PATCH_FADE_TO, foot_m / pv_patch_periods_m.y)",
		"smoothstep(PV_TRAM_FADE_FROM, PV_TRAM_FADE_TO, foot_m / (2.0 * half_track))",
		# headland_keep / headland_weight
		"smoothstep(PV_STRIP_FADE_FROM * headland_m, PV_STRIP_FADE_TO * headland_m, foot_m)",
		"float aa = PV_EDGE_AA * foot_m;",
		"1.0 - smoothstep(headland_m - aa, headland_m + aa, edge_m)",
		# margin_weight
		"(1.0 - smoothstep(margin_m - aa, margin_m + aa, edge_m))",
		"(1.0 - smoothstep(PV_MARGIN_FADE_FROM * margin_m, PV_MARGIN_FADE_TO * margin_m, foot_m))",
		# entrance_weight: only track edges, soft ends, the headland depth, the footprint fade
		"if (abs(edge_kind - PV_EDGE_TRACK) > 0.5) {",
		"float size = min(pv_entrance.x, headland_m);",
		"(1.0 - smoothstep(half_w - aa, half_w + aa, offset))",
		"(1.0 - smoothstep(headland_m - aa, headland_m + aa, edge_m))",
		"(1.0 - smoothstep(PV_STRIP_FADE_FROM * size, PV_STRIP_FADE_TO * size, foot_m))",
		# edge_zone == HEADLAND
		"return edge_m >= margin_m && edge_m < headland_m;",
	]:
		assert_true(text.contains(step), "include has: %s" % step)
	var material := FileAccess.get_file_as_string(MATERIAL_INCLUDE)
	for call in [
		"parcel_id, int(edge_line.z + 0.5), edge_line.x, edge_line.y, edge_m, foot_m, headland_m);",
		"headland_k = pv_headland_weight(edge_m, foot_m, headland_m) * (1.0 - entrance_k);",
		"margin_k = pv_margin_weight(edge_m, foot_m, headland_margin_m) * (1.0 - entrance_k);",
		"if (pv_headland_rows(edge_m, headland_margin_m, headland_m) && entrance_k < 1.0) {",
		"across = edge_m;",
		"float headland_keep = pv_headland_keep(foot_m, headland_m);",
		"crop *= mix(1.0, headland_tone, headland_k * headland_keep);",
		"crop = mix(crop, margin_colour * patch_k, margin_k);",
		"crop = mix(crop, entrance_colour * patch_k, entrance_k);",
	]:
		assert_true(material.contains(call), "terrain material has: %s" % call)
	# No inline fade numbers are left in the material's zone code.
	assert_false(material.contains("smoothstep(0.5 * headland_m"))
	assert_false(material.contains("bool entrance"))


func test_entrance_gaps_have_soft_ends_and_fade_with_the_footprint() -> void:
	var c := _catalog
	# A gap of parcel 41 on direction code 77 (the first centre past 0 m).
	var centre := CropLook.entrance_centres(41, 77, 0.0, 2000.0, c)[0]
	var half_w := 0.5 * c.entrance_m
	var foot := 1.0
	var track := CropLook.EDGE_TRACK
	assert_eq(_gap(centre, 2.0, foot, track), 1.0)
	assert_true(absf(_gap(centre + half_w, 2.0, foot, track) - 0.5) < 1e-4, "half at the gap end")
	assert_true(_gap(centre + half_w + CropLook.AA_EDGE * foot, 2.0, foot, track) < 1e-6)
	var ramp := _gap(centre - half_w + 0.25 * foot, 2.0, foot, track)
	assert_true(ramp > 0.5 and ramp < 1.0, "soft start %f" % ramp)
	# The headland depth ends softly too.
	assert_true(absf(_gap(centre, c.headland_m, foot, track) - 0.5) < 1e-4)
	assert_true(_gap(centre, c.headland_m + foot, foot, track) < 1e-6)
	# Only on track edges (plain 1, hedge 3).
	assert_true(_gap(centre, 2.0, foot, 1) < 1e-6)
	assert_true(_gap(centre, 2.0, foot, 3) < 1e-6)
	# Kept in the far macro bake (2 m texels), gone where a pixel covers the gap.
	assert_eq(_gap(centre, 2.0, BAKE_FOOT_M, track), 1.0)
	assert_true(_gap(centre, 2.0, minf(c.entrance_m, c.headland_m) + 0.1, track) < 1e-6)
	# The headland step is anti-aliased the same way.
	assert_true(absf(CropLook.headland_weight(c.headland_m, foot, c) - 0.5) < 1e-4)
	assert_eq(CropLook.headland_weight(c.headland_m - foot, foot, c), 1.0)


func _gap(along_m: float, edge_m: float, foot_m: float, kind: int) -> float:
	return CropLook.entrance_weight(41, 77, along_m, kind, edge_m, foot_m, _catalog)


## The far macro bake (2 m texels, view far away) and the near ground give a parcel the same mean
## luminance: the tone shift, patches, tramlines, headland and margin all survive the bake.
func test_near_and_far_parcel_luminance_agree() -> void:
	for id in [3, 64, 101]:
		var rect := Rect2(200.0 + id, 300.0, 140.0, 90.0)
		var far := _luminance_stats(id, rect, 2.0, BAKE_FOOT_M, true)
		var near := _luminance_stats(id, rect, 0.73, NEAR_FOOT_M, true)
		var diff := absf(far.x - near.x) / near.x
		assert_true(diff < 0.02, "parcel %d: near %f far %f (%.3f)" % [id, near.x, far.x, diff])


## (mean, std) of a wheat parcel's linear luminance over `rect` (metres, rows along x, every edge a
## plain edge), sampled every `step_m` at a pixel footprint of `foot_m`; `with_edges`: the headland
## and margin along the rectangle's border.
func _luminance_stats(
	id: int, rect: Rect2, step_m: float, foot_m: float, with_edges: bool
) -> Vector2:
	var values := LookPreset.vegetation()
	var wheat := _catalog.get_kind(&"wheat")
	var base := CropLook.apply_shift(
		wheat.colour.srgb_to_linear(), CropLook.parcel_shift(id, _catalog)
	)
	var base_lum := SatelliteColour.luma(base)
	var margin_lum := SatelliteColour.luma(_catalog.margin_colour.srgb_to_linear())
	var sum := 0.0
	var sum2 := 0.0
	var n := 0
	var y := rect.position.y + 0.5 * step_m
	while y < rect.end.y:
		var x := rect.position.x + 0.5 * step_m
		while x < rect.end.x:
			var p := Vector2(x, y)
			var edge := minf(
				minf(x - rect.position.x, rect.end.x - x), minf(y - rect.position.y, rect.end.y - y)
			)
			if not with_edges:
				edge = INF
			var across := CropLook.row_across(y, edge, _catalog)
			var tram := 1.0
			if CropLook.edge_zone(edge, _catalog) == CropLook.Zone.FIELD:
				tram = CropLook.tram_factor(
					across,
					wheat.tramline_m,
					wheat.row_spacing_m,
					values["crop_gauge_m"],
					values["crop_track_m"],
					values["crop_tram_dark"],
					foot_m
				)
			var patch := CropLook.patch_factor(p, id, foot_m, _catalog)
			var lum := base_lum * tram * patch * CropLook.headland_factor(edge, foot_m, _catalog)
			lum = lerpf(lum, margin_lum * patch, CropLook.margin_weight(edge, foot_m, _catalog))
			sum += lum
			sum2 += lum * lum
			n += 1
			x += step_m
		y += step_m
	var mean := sum / n
	return Vector2(mean, sqrt(maxf(sum2 / n - mean * mean, 0.0)))


static func _variation_id(piece: Dictionary) -> int:
	return (int(piece["key"]) >> 8) & 127


func _fields_map() -> ParcelMap:
	var grid := Fixtures.plains_grid(4)
	for c in grid.coords():
		grid.set_terrain(c, Terrain.Type.FIELDS)
	return FieldParcels.bake(grid, 1.0, Rect2(-2.0, -2.0, 4.0, 4.0))
