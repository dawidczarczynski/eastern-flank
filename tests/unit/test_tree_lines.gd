extends TestCase
## Tree lines and hedgerows (TASK-253b, ADR 0041): the CPU cuts the source lines into runs and
## pieces once per map, every tree is a pure function of (seed, slot, piece) – the GDScript
## reference of tree_lines.gdshaderinc – with no gap over 1.5 x the spacing, an uneven top and a
## kind-dependent look; `balanced` keeps its CPU hedges and rows and draws no line layer.

const Fixtures := preload("res://tests/fixtures.gd")
const SEED := 20240518
const INCLUDE := "res://assets/shaders/tree_lines.gdshaderinc"


func after_each() -> void:
	VisualScale.reset()
	MapScale.reset()


static func _flat(_x: float, _z: float) -> float:
	return 1.0


## A 602.65 m hedge (two segments) and a 200 m OSM row, in metres.
static func _fixture() -> TreeLines:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var lines := TreeLines.new(SEED, _flat)
	var hedge: Array[PackedVector2Array] = [
		PackedVector2Array([Vector2(0, 0), Vector2(300, 40), Vector2(600, 40)])
	]
	lines.add_runs(hedge, TreeLines.Kind.HEDGE)
	var row: Array[PackedVector2Array] = [PackedVector2Array([Vector2(0, 100), Vector2(200, 100)])]
	lines.add_runs(row, TreeLines.Kind.ROW)
	return lines


func test_runs_follow_the_allowed_samples_and_drop_short_ones() -> void:
	var line := PackedVector2Array([Vector2(0, 0), Vector2(100, 0)])
	# Allowed except 40-60 m and 96-100 m: two runs, 0-38 and 62-94 (samples 2 m apart).
	var allowed := func(p: Vector2) -> bool: return not (p.x > 39.0 and p.x < 61.0) and p.x < 95.0
	var runs := TreeLines.runs_of(line, allowed)
	assert_eq(runs.size(), 2)
	assert_true(runs[0][0].is_equal_approx(Vector2(0, 0)))
	assert_true(runs[0][runs[0].size() - 1].is_equal_approx(Vector2(38, 0)))
	assert_true(runs[1][0].is_equal_approx(Vector2(62, 0)))
	assert_true(runs[1][runs[1].size() - 1].is_equal_approx(Vector2(94, 0)))
	# A gap that leaves a 4 m piece: dropped (MIN_RUN_M).
	var short := func(p: Vector2) -> bool: return p.x < 5.0 or p.x > 9.0 and p.x < 13.0
	assert_eq(TreeLines.runs_of(line, short).size(), 0, "runs under %.0f m" % TreeLines.MIN_RUN_M)
	# A bent line keeps its inner vertex.
	var bent := PackedVector2Array([Vector2(0, 0), Vector2(50, 0), Vector2(50, 50)])
	var all := TreeLines.runs_of(bent, func(_p: Vector2) -> bool: return true)
	assert_eq(all.size(), 1)
	assert_eq(all[0].size(), 3)


func test_runs_are_cut_into_pieces_of_at_most_64_slots() -> void:
	var lines := _fixture()
	# 602.65 m at 4 m: 151 slots = 64 + 64 + 23; the 200 m row at 5.5 m: 37 slots.
	assert_eq(lines.piece_count(), 4)
	var slots: Array[int] = []
	var kinds: Array[int] = []
	for entry in lines.pieces:
		slots.append(int(entry.w))
		kinds.append(int(entry.z))
	assert_eq(slots, [64, 64, 23, 37] as Array[int])
	assert_eq(kinds, [0, 0, 0, 1] as Array[int])
	assert_eq(lines.slot_capacity(), 4 * TreeLines.PIECE_SLOTS)
	assert_eq(lines.runs.size(), 2, "the runs (the shrubs' hedge input)")
	var image := lines.vertex_image()
	assert_eq(image.get_width(), TreeLines.TEXTURE_WIDTH)
	assert_eq(image.get_format(), Image.FORMAT_RGBAF)


func test_no_gap_along_a_line_is_longer_than_one_and_a_half_spacings() -> void:
	var lines := _fixture()
	var m := MapScale.metres_per_unit
	for kind in [TreeLines.Kind.HEDGE, TreeLines.Kind.ROW]:
		var step_m: float = lines.spacing[kind] * m
		var along: Array[float] = []
		var offset := 0.0
		for piece in lines.piece_count():
			if int(lines.pieces[piece].z) != kind:
				continue
			var line := lines.piece_line(piece)
			for tree in lines.piece_trees(piece):
				var p: Vector3 = tree["position"]
				along.append(offset + _along(line, Vector2(p.x, p.z)) * m)
			offset += line[line.size() - 1].z * m
		var widest := 0.0
		for n in range(1, along.size()):
			widest = maxf(widest, along[n] - along[n - 1])
		assert_true(along.size() > 30, "trees of kind %d: %d" % [kind, along.size()])
		assert_true(
			widest <= 1.5 * step_m + 1.0e-3,
			"kind %d: gap %.2f m at %.1f m spacing" % [kind, widest, step_m]
		)
		assert_true(along[0] <= step_m, "the first tree near the start")
		assert_true(offset - along[along.size() - 1] <= step_m + 1.0e-3, "the last near the end")


## The distance along `line` (packed) of the point nearest to `p`.
static func _along(line: PackedVector4Array, p: Vector2) -> float:
	var best := INF
	var result := 0.0
	for n in range(1, line.size()):
		var a := Vector2(line[n - 1].x, line[n - 1].y)
		var b := Vector2(line[n].x, line[n].y)
		var q := Geometry2D.get_closest_point_to_segment(p, a, b)
		if q.distance_to(p) < best:
			best = q.distance_to(p)
			result = line[n - 1].z + a.distance_to(q)
	return result


func test_trees_stand_within_the_kinds_width_and_the_heights_vary_by_a_quarter() -> void:
	var lines := _fixture()
	var heights: Array[float] = []
	var species := {}
	for piece in 3:
		var line := lines.piece_line(piece)
		for tree in lines.piece_trees(piece):
			var p: Vector3 = tree["position"]
			var q := Vector2(p.x, p.z)
			var off := INF
			for n in range(1, line.size()):
				var a := Vector2(line[n - 1].x, line[n - 1].y)
				var b := Vector2(line[n].x, line[n].y)
				off = minf(off, Geometry2D.get_closest_point_to_segment(q, a, b).distance_to(q))
			assert_true(off <= lines.width[TreeLines.Kind.HEDGE] * 0.5 + 1.0e-5, "across")
			heights.append(float(tree["height_scale"]))
			species[tree["species"]] = true
	var mean := 0.0
	for h in heights:
		mean += h
	mean /= heights.size()
	var spread: float = (heights.max() - heights.min()) * 0.5 / mean
	assert_true(spread >= 0.25, "height spread +-%.0f %%" % (spread * 100.0))
	assert_eq(species.size(), 3, "birch, oak and alder in a hedge")


## Five fixed slots keep their trees (the shader twin follows the same formulas; a changed hash
## shows up here), the same seed gives the same trees and another seed others.
func test_five_fixed_slots_keep_their_trees_and_the_seed_decides() -> void:
	var lines := _fixture()
	var expected := [
		[Vector2i(0, 0), 4, 2, 0.578927, 0.666178, 1.050376],
		[Vector2i(0, 17), 2, 1, 0.522273, 0.582898, 3.391315],
		[Vector2i(1, 63), 4, 2, 0.628214, 0.502059, 2.584345],
		[Vector2i(2, 5), 3, 1, 0.774397, 0.701109, 0.952895],
		[Vector2i(3, 30), 2, 0, 0.632871, 0.542580, 6.032657],
	]
	var again := _fixture()
	var other := TreeLines.new(SEED + 1, _flat)
	other.vertices = lines.vertices
	other.pieces = lines.pieces
	var differ := 0
	for row: Array in expected:
		var at: Vector2i = row[0]
		var tree := lines.slot_tree(at.x, at.y)
		assert_eq(tree["species"], row[1], "species %s" % at)
		assert_eq(tree["variant"], row[2], "variant %s" % at)
		assert_true(absf(float(tree["scale"]) - float(row[3])) < 1.0e-5, "scale %s" % at)
		assert_true(absf(float(tree["height_scale"]) - float(row[4])) < 1.0e-5, "height %s" % at)
		assert_true(absf(float(tree["yaw"]) - float(row[5])) < 1.0e-5, "yaw %s" % at)
		assert_eq(again.slot_tree(at.x, at.y), tree, "deterministic %s" % at)
		var moved := other.slot_tree(at.x, at.y)
		if moved.is_empty() or not (moved["position"] as Vector3).is_equal_approx(tree["position"]):
			differ += 1
	assert_true(differ >= 4, "another seed moves the trees (%d of 5)" % differ)
	# Past a piece's slot count: no tree.
	assert_true(lines.slot_tree(2, 23).is_empty())
	assert_true(lines.slot_tree(2, 63).is_empty())


func test_no_tree_stands_on_water() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var wet := func(_x: float, _z: float) -> float: return 0.0
	var lines := TreeLines.new(SEED, wet)
	var run: Array[PackedVector2Array] = [PackedVector2Array([Vector2(0, 0), Vector2(100, 0)])]
	lines.add_runs(run, TreeLines.Kind.ROW)
	assert_eq(lines.piece_trees(0).size(), 0)


func test_the_shader_include_carries_the_same_constants() -> void:
	var text := FileAccess.get_file_as_string(INCLUDE)
	var expected := {
		"LINE_POINT_SALT": TreeLines.POINT_SALT,
		"LINE_VALUE_SALT": TreeLines.VALUE_SALT,
		"LINE_NOISE_SALT": TreeLines.NOISE_SALT,
		"LINE_PART_ALONG": TreeLines.PART_ALONG,
		"LINE_PART_ACROSS": TreeLines.PART_ACROSS,
		"LINE_PART_SIZE": TreeLines.PART_SIZE,
		"LINE_PART_HEIGHT": TreeLines.PART_HEIGHT,
		"LINE_PART_SPECIES": TreeLines.PART_SPECIES,
		"LINE_PART_VARIANT": TreeLines.PART_VARIANT,
		"LINE_PART_YAW": TreeLines.PART_YAW,
		"LINE_PART_HUE": TreeLines.PART_HUE,
		"LINE_PART_VALUE": TreeLines.PART_VALUE,
		"LINE_PART_SATURATION": TreeLines.PART_SATURATION,
		"LINE_PART_PHASE": TreeLines.PART_PHASE,
		"LINE_PART_AUTUMN": TreeLines.PART_AUTUMN,
		"LINE_PART_AUTUMN_HUE": TreeLines.PART_AUTUMN_HUE,
		"LINE_PART_SPECK": TreeLines.PART_SPECK,
		"LINE_HEIGHT_JITTER_MIN": TreeLines.HEIGHT_JITTER_MIN,
		"LINE_HEIGHT_JITTER_SPAN": TreeLines.HEIGHT_JITTER_SPAN,
		"LINE_PIECE_SLOTS": TreeLines.PIECE_SLOTS,
		"LINE_TEXTURE_WIDTH": TreeLines.TEXTURE_WIDTH,
		"LINE_BIRCH": TreeLines.BIRCH,
		"LINE_OAK": TreeLines.OAK,
		"LINE_ALDER": TreeLines.ALDER,
		"LINE_VARIANTS": TreeMeshes.VARIANTS,
		"LINE_HUE_SHIFT": TreeSpecies.HUE_SHIFT,
		"LINE_VALUE_MIN": TreeSpecies.VALUE_MIN,
		"LINE_VALUE_MAX": TreeSpecies.VALUE_MAX,
		"LINE_SATURATION_MIN": TreeSpecies.SATURATION_MIN,
		"LINE_SATURATION_MAX": TreeSpecies.SATURATION_MAX,
		"LINE_AUTUMN_HUE_MIN": TreeSpecies.AUTUMN_HUE_MIN,
		"LINE_AUTUMN_HUE_MAX": TreeSpecies.AUTUMN_HUE_MAX,
	}
	var found := {}
	var pattern := RegEx.create_from_string(r"const \w+ (LINE_\w+) = ([0-9.]+)u?;")
	for m in pattern.search_all(text):
		found[m.get_string(1)] = m.get_string(2)
	for name: String in expected:
		assert_true(found.has(name), "%s in the include" % name)
		var value: Variant = expected[name]
		if value is int:
			assert_eq(int(found.get(name, "-1")), value, name)
		else:
			assert_eq(float(found.get(name, "-1")), value, name)
	assert_eq(found.size(), expected.size(), "every shared constant is checked")
	# The reference's formulas, in the include's words.
	for expression in [
		"(float(slot) + 0.5 + line_jitter * (veg_unit(h, LINE_PART_ALONG) - 0.5))",
		"1.0 + line_noise_share * (2.0 * n - 1.0)",
		"LINE_HEIGHT_JITTER_MIN + LINE_HEIGHT_JITTER_SPAN * veg_unit(h, LINE_PART_HEIGHT)",
	]:
		assert_true(text.contains(expression), expression)


func test_the_compute_shader_compiles_with_the_fields_block() -> void:
	var file := load(TreeLineField.SHADER_CELLS) as RDShaderFile
	assert_true(file != null, "tree_line_cells.glsl imported")
	assert_eq(file.get_spirv().compile_error_compute, "")
	var text := FileAccess.get_file_as_string(TreeLineField.SHADER_CELLS)
	assert_true(text.contains(TreeLineField.block_layout().glsl("TreeLineBlock", 3)), "block")


func test_the_full_tree_lists_are_sized_from_the_lines() -> void:
	var lines := _fixture()
	var caps := TreeLineField.capacities(lines)
	assert_eq(caps.size(), TreeLineField.MODELS + TreeLineField.SPECIES)
	var slots := 0
	for entry in lines.pieces:
		slots += int(entry.w)
	for s in TreeLineField.SPECIES:
		for variant in TreeMeshes.VARIANTS:
			var near := caps[s * TreeMeshes.VARIANTS + variant]
			assert_eq(near > 0, s >= TreeLines.BIRCH, "near list of species %d" % s)
		var lite := caps[TreeLineField.MODELS + s]
		assert_eq(lite > 0, s >= TreeLines.BIRCH, "lite list of species %d" % s)
		assert_true(lite <= CompactedScatterLayer.list_capacity(slots, 1.0), "lite %d" % lite)
	var shares := TreeLineField.species_shares(lines)
	assert_true(shares[0] == 0.0 and shares[1] == 0.0, "no conifer in a line")


func test_the_balanced_preset_keeps_its_cpu_hedges_and_rows() -> void:
	var grid := Fixtures.plains_grid(4)
	var surface := TerrainSurface.new(grid)
	var parcels := FieldParcels.bake(grid, 1.0, Rect2(-8.0, -8.0, 16.0, 16.0))
	var features := TreeFeatureSet.make(
		PackedVector2Array(), [PackedVector2Array([Vector2(0, 0), Vector2(400, 0)])], [], []
	)
	for preset in [&"balanced", VisualScale.TRUE_PRESET]:
		VisualScale.apply(preset)
		var built := TreeLines.build(
			grid, surface, SEED, Rect2(-8, -8, 16, 16), null, null, features, _flat
		)
		assert_eq(built == null, preset == &"balanced", "line layer on %s" % preset)
	VisualScale.apply(&"balanced")
	var before := ScatterPlanner.plan_hedges(grid, surface, parcels)
	var gated := ScatterPlanner.plan_hedges(grid, surface, parcels, Rect2(), true)
	assert_eq(before, gated, "balanced plans its hedges as before")
	var none := ScatterPlanner.plan_hedges(grid, surface, parcels, Rect2(), false)
	assert_true((none["trees"] as Array).size() <= (before["trees"] as Array).size())


## The shrubs paint the line runs as hedge habitat (VegetationMasks extra hedges): at least one
## bush per 3 m of line under the trees.
func test_bushes_grow_under_a_tree_line() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var shrubs := preload("res://tests/unit/test_shrub_rules.gd") as GDScript
	var area: Rect2 = shrubs.rect_u(Rect2(0.0, 0.0, 2000.0, 2000.0))
	var inputs: Dictionary = shrubs.fixture_inputs(area)
	var run := PackedVector2Array(
		[Vector2(shrubs.u(500.0), shrubs.u(1050.0)), Vector2(shrubs.u(520.0), shrubs.u(1450.0))]
	)
	var extra: Array[PackedVector2Array] = [run]
	inputs["hedges"] = VegetationMasks._hedges(null, area, extra)
	var masks := VegetationMasks.build(area, inputs)
	var rules := ShrubRules.new(
		masks, _flat, SEED, shrubs.fixture_parcels(), LookPreset.vegetation()
	)
	var count := 0
	var m := MapScale.metres_per_unit
	for shrub in rules.plan_rect(Rect2(run[0] - Vector2.ONE, run[1] - run[0] + Vector2.ONE * 2.0)):
		var p: Vector3 = shrub["position"]
		var q := Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.z), run[0], run[1])
		if q.distance_to(Vector2(p.x, p.z)) * m <= 5.0:
			count += 1
	var length := run[0].distance_to(run[1]) * m
	assert_true(count * 3.0 >= length, "%d bushes along %.0f m" % [count, length])


## A plains map with a road across and a forest hex: on `true` the road's tree lines get one
## compacted impostor list (room for every slot) and both passes' blocks; `balanced` draws no line
## layer.
func test_the_map_view_draws_the_lines_on_the_true_preset_only() -> void:
	var grid := Fixtures.plains_grid(4)
	for q in range(-3, 4):
		grid.set_road_links(Vector2i(q, 0), 0b001001)
	grid.set_road_links(Vector2i(-4, 0), 0b000001)
	grid.set_road_links(Vector2i(4, 0), 0b001000)
	grid.set_terrain(Vector2i(0, 2), Terrain.Type.FOREST)
	var quality := GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	for preset in [&"balanced", VisualScale.TRUE_PRESET]:
		VisualScale.apply(preset)
		var view := Fixtures.map_view(grid, quality)
		var field := view.vegetation().lines
		var node := view.find_child(TreeLineField.NODE + "*", true, false) as MultiMeshInstance3D
		if preset == &"balanced":
			assert_true(node == null, "balanced: no line layer")
			assert_true(view.vegetation().tree_lines == null)
		else:
			assert_true(node != null, "true: the line impostors")
			var lines := view.vegetation().tree_lines
			assert_true(lines.piece_count() > 0, "the road's lines")
			assert_eq(field.impostor_node(), node, "one compacted list")
			var slots := 0
			for entry in lines.pieces:
				slots += int(entry.w)
			assert_true(node.multimesh.instance_count >= slots, "room for every slot")
			assert_false(node.visible, "nothing drawn without a GPU pass")
			var far := field.block(true)
			assert_eq(far.size(), TreeLineField.block_layout().size)
			var at := TreeLineField.block_layout().offset(&"impostor_pass")
			assert_eq(far.decode_u32(at), 1, "the impostor pass")
			assert_eq(field.block().decode_u32(at), 0, "the full-tree pass")
			assert_eq(view.vegetation().line_hedges().size(), lines.runs.size())
		view.free()
		VisualScale.reset()
