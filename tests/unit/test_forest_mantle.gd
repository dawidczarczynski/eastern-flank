extends TestCase
## The forest edge mantle (TASK-253c, ForestMantle): an irregular band, lighter trees in it, the
## `true` preset only, off the ring forest; the GLSL twin carries the same constants.

const Fixtures := preload("res://tests/fixtures.gd")
const INCLUDE := "res://assets/shaders/forest_mantle.gdshaderinc"
const SEED := 20240518
## A forest on the left half of an 8 x 8 unit area (its edge at x = 4), one texel per 4.5 m.
const AREA := Rect2(0.0, 0.0, 8.0, 8.0)
const EDGE_X := 4.0


func after_each() -> void:
	VisualScale.reset()
	MapScale.reset()


static func _flat(_x: float, _z: float) -> float:
	return 0.5


static func _half_forest_mask() -> Image:
	var size := int(AREA.size.x * ForestFill.MASK_PER_UNIT)
	var image := Image.create(size, size, false, Image.FORMAT_L8)
	image.fill(Color.BLACK)
	image.fill_rect(Rect2i(0, 0, int(EDGE_X * ForestFill.MASK_PER_UNIT), size), Color.WHITE)
	return image


static func _fill() -> ForestFill:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var grid := Fixtures.plains_grid(3)
	return ForestFill.new(grid, _flat, SEED, AREA, null, {}, null, _half_forest_mask())


static func _luma(c: Color) -> float:
	return Vector3(c.r, c.g, c.b).dot(SpeckLook.LUMA)


func test_the_boundary_wanders_with_five_fixed_noise_values() -> void:
	# band 12 m, jitter 5 m: boundary = band + jitter x (2 n - 1).
	var cases := {0.0: 7.0, 0.25: 9.5, 0.5: 12.0, 0.8: 15.0, 1.0: 17.0}
	for n: float in cases:
		assert_true(absf(ForestMantle.boundary(n, 12.0, 5.0) - float(cases[n])) < 1.0e-5)


func test_the_band_is_ragged_by_more_than_4_m_along_a_straight_edge() -> void:
	var fill := _fill()
	var lo := INF
	var hi := -INF
	var z := 0.5
	while z < 7.5:
		# The inner boundary: the depth (m) where the weight falls to one half, by bisection.
		var near := 0.0
		var far := 0.2
		for _i in 14:
			var mid := 0.5 * (near + far)
			if fill.mantle_weight(Vector2(EDGE_X - mid, z)) > 0.5:
				near = mid
			else:
				far = mid
		var metres := (near) * MapScale.metres_per_unit
		lo = minf(lo, metres)
		hi = maxf(hi, metres)
		z += 0.01
	var mean := 0.5 * (lo + hi)
	assert_true(hi - mean >= 4.0 and mean - lo >= 4.0, "boundary %.1f .. %.1f m" % [lo, hi])
	assert_true(hi <= 18.0, "inside the cover's reach, %.1f" % hi)


func test_the_edge_trees_are_lighter_than_the_interior() -> void:
	var fill := _fill()
	var edge := 0.0
	var inner := 0.0
	var edge_n := 0
	var inner_n := 0
	var reach := MapScale.to_units(6.0)
	for j in range(2, 150):
		for i in range(2, 150):
			var tree := fill.cell_tree(Vector2i(i, j))
			if tree.is_empty():
				continue
			var p: Vector3 = tree["position"]
			if p.z < 1.0 or p.z > 7.0:
				continue
			var leaf := LookPreset.leaf_color(
				tree["species"], TreeField.LEAF_COLORS[tree["species"]]
			)
			var luma := _luma(leaf) * (tree["custom"] as Color).g
			if p.x > EDGE_X - reach:
				edge += luma
				edge_n += 1
			elif p.x < EDGE_X - 0.5:
				inner += luma
				inner_n += 1
	assert_true(edge_n > 50 and inner_n > 500, "samples %d / %d" % [edge_n, inner_n])
	var ratio := (edge / edge_n) / (inner / inner_n)
	assert_true(ratio >= 1.2, "edge / interior albedo luminance %.2f" % ratio)


func test_the_mantle_stays_off_the_interior_and_outside_its_rect() -> void:
	var fill := _fill()
	assert_eq(fill.mantle_weight(Vector2(EDGE_X - 1.0, 3.0)), 0.0, "deep inside")
	assert_true(fill.mantle_weight(Vector2(EDGE_X - 0.01, 3.0)) > 0.9, "on the edge")
	fill.mantle_rect = Rect2(0.0, 0.0, 2.0, 2.0)
	assert_eq(fill.mantle_weight(Vector2(EDGE_X - 0.01, 3.0)), 0.0, "outside the rect")


func test_balanced_has_no_mantle_and_draws_as_before() -> void:
	VisualScale.apply(VisualScale.DEFAULT_PRESET)
	var grid := Fixtures.plains_grid(3)
	var fill := ForestFill.new(grid, _flat, SEED, AREA, null, {}, null, _half_forest_mask())
	assert_true(ForestMantle.settings(LookPreset.vegetation()).is_empty())
	assert_true(fill.mantle_cover() == null)
	assert_eq(fill.mantle_weight(Vector2(EDGE_X - 0.01, 3.0)), 0.0)
	var vectors := fill.mantle_vectors()
	for v in vectors:
		assert_eq(v, Vector4.ZERO, "the shaders see the mantle off")


func test_the_shader_twin_carries_the_constants() -> void:
	var text := FileAccess.get_file_as_string(INCLUDE)
	assert_true(text.contains("const float MANTLE_SOLID = %s;" % str(ForestMantle.SOLID)))
	assert_true(
		text.contains("const uint MANTLE_NOISE_SALT = %du;" % ForestMantle.NOISE_SALT), "noise salt"
	)
	for path in [
		"res://assets/shaders/forest_impostor.gdshader", "res://assets/shaders/forest_cells.glsl"
	]:
		var shader := FileAccess.get_file_as_string(path)
		assert_true(shader.contains("mantle_weight"), path)


func test_the_cover_of_a_straight_edge_reads_half_on_the_edge() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var cover := ForestMantle.cover_of(_half_forest_mask())
	var per_unit := ForestFill.MASK_PER_UNIT / float(ForestMantle.COVER_BLOCK)
	var half := 0.5 * float(ForestMantle.COVER_BLOCK) / ForestFill.MASK_PER_UNIT
	var on_edge := ForestMantle.cover_at(cover, AREA.position, Vector2(EDGE_X, 3.0), per_unit)
	assert_true(absf(on_edge - 0.5) < 0.05, "cover on the edge %.2f" % on_edge)
	var inside := ForestMantle.cover_at(cover, AREA.position, Vector2(EDGE_X - 0.1, 3.0), per_unit)
	var depth := ForestMantle.depth_of(inside, half)
	assert_true(
		absf((depth) * MapScale.metres_per_unit - (0.1) * MapScale.metres_per_unit) < 5.0,
		"depth %.1f" % depth
	)
	assert_true(is_inf(ForestMantle.depth_of(1.0, half)))
