extends TestCase
## The GPU-compacted full forest trees (TASK-221, ADR 0027 amendment 2): ForestFullTrees holds one
## MultiMesh per model whose buffer a compute pass fills every frame, the GDScript reference
## (ForestField.full_trees_around) is the fill trees of the cells in range, and the lists are large
## enough for a forest on every cell. The compute pass itself needs a RenderingDevice (not
## headless): here its shader must compile and its parameter block must hold what it reads.

const Fixtures := preload("res://tests/fixtures.gd")

## A small all-forest map at the `true` preset with the camera low over its centre.
static var _view: MapView
static var _camera := Vector3.ZERO
## A camera just above the ground at the target: trees stand within the full range of it.
static var _low := Vector3.ZERO


func before_all() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	_view = MapView.new()
	_view._ready()
	_view.quality = GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	var grid := Fixtures.plains_grid(4)
	for c in grid.coords():
		grid.set_terrain(c, Terrain.Type.FOREST)
	_view.build(grid)
	var c := _view.center()
	var target := Vector2(c.x + 0.3, c.z + 0.2)
	var ground := _view.vegetation_ground_height(target.x, target.y)
	_camera = Vector3(target.x, ground, target.y) + CameraMath.camera_offset(0.4, 1.2)
	_low = Vector3(target.x, ground + MapScale.to_units(3.0), target.y)
	_view.set_camera_position(_camera)
	_view.finish_chunks(target)
	VisualScale.reset()


func after_all() -> void:
	_view.free()
	_view = null
	VisualScale.reset()
	MapScale.reset()


func after_each() -> void:
	VisualScale.reset()
	MapScale.reset()


## One MultiMesh per model (species x variant) with custom data, sized by the list capacity; the
## compute lists add up to a small multiple of the cells in range, not 15 times them (the point of
## the compaction).
func test_one_multimesh_per_model_sized_by_its_list_capacity() -> void:
	var field := _view.vegetation().forest.full_trees_field()
	var nodes := field.nodes()
	assert_eq(
		nodes.size(), TreeSpecies.all().size() * TreeMeshes.VARIANTS + ForestFullTrees.LITE_MODELS
	)
	var capacities := field.capacities()
	var total := 0
	for n in nodes.size():
		var multimesh := nodes[n].multimesh
		assert_true(multimesh.use_custom_data, "custom data")
		assert_eq(multimesh.instance_count, capacities[n])
		if n < ForestFullTrees.MODELS:
			var species := TreeSpecies.all()[n / TreeMeshes.VARIANTS]
			assert_true(multimesh.mesh == TreeMeshes.lod0(species, n % TreeMeshes.VARIANTS))
		else:
			# The lite lists (TASK-248): one per species, variant 0's lite mesh.
			var species := TreeSpecies.all()[n - ForestFullTrees.MODELS]
			assert_true(multimesh.mesh == TreeMeshes.lite(species, 0))
		total += capacities[n]
	var cells := PI * pow(field.reach_max() / _view.vegetation().forest.fill().spacing, 2.0)
	assert_true(total > cells * 0.5, "%d instances for %d cells" % [total, cells])
	assert_true(total < cells * 4.0, "%d instances for %d cells" % [total, cells])


## The reference's trees are the fill trees of the cells in range at the drawn near surface, each
## inside its own point of its species' band; the lists are large enough for them.
func test_the_reference_trees_are_the_fill_trees_in_range_and_fit_their_lists() -> void:
	var forest := _view.vegetation().forest
	var field := forest.full_trees_field()
	var trees := forest.full_trees_around(_low)
	assert_true(trees.size() > 10, "%d full trees" % trees.size())
	var sink := TreeField.sink(&"pine", LookPreset.vegetation())
	var per_model := PackedInt32Array()
	per_model.resize(TreeSpecies.all().size() * TreeMeshes.VARIANTS + ForestFullTrees.LITE_MODELS)
	for tree in trees:
		var at: Vector3 = (forest.fill().cell_tree(tree["cell"]))["position"]
		var t: Transform3D = tree["transform"]
		assert_eq(tree["position"], t.origin)
		assert_true(Vector2(t.origin.x, t.origin.z).distance_to(Vector2(at.x, at.z)) < 1.0e-6)
		assert_true(absf(t.origin.y - (forest.drawn_ground(at.x, at.z) - sink)) < 1.0e-6)
		var factors := (
			ForestField._lite_scale(tree["species"], tree["variant"], LookPreset.vegetation())
			if tree["lite"]
			else ForestField._variant_scale(
				tree["species"], tree["variant"], LookPreset.vegetation()
			)
		)
		assert_true(absf(t.basis.get_scale().x - tree["scale"] * factors.x) < 1.0e-5)
		assert_true(absf(t.basis.get_scale().y - tree["height_scale"] * factors.y) < 1.0e-5)
		assert_true(Vector2(at.x, at.z).distance_to(Vector2(_low.x, _low.z)) < field.reach())
		var species_index := TreeSpecies.all().find(tree["species"])
		if tree["lite"]:
			per_model[ForestFullTrees.MODELS + species_index] += 1
		else:
			per_model[species_index * TreeMeshes.VARIANTS + int(tree["variant"])] += 1
	var capacities := field.capacities()
	for m in per_model.size():
		assert_true(
			per_model[m] <= capacities[m], "model %d: %d of %d" % [m, per_model[m], capacities[m]]
		)


## The middle distance (TASK-248): a full tree beyond its own point of the band around
## `full_tree_lite_from_m` is a lite tree, one nearer than the band is not, and a lite tree keeps
## the world height of its own variant's LOD0 model.
func test_full_trees_beyond_the_lite_band_use_the_lite_mesh_at_their_own_size() -> void:
	var forest := _view.vegetation().forest
	var field := forest.full_trees_field()
	var lite_from := field.lite_from
	assert_true(
		is_equal_approx(
			lite_from, MapScale.to_units(float(LookPreset.vegetation()["full_tree_lite_from_m"]))
		)
	)
	var band := float(LookPreset.vegetation()["band_share"])
	var sink := forest._impostor_sink()
	var lite := 0
	var near := 0
	for tree in forest.full_trees_around(_low):
		var at: Vector3 = (forest.fill().cell_tree(tree["cell"]))["position"]
		var judged := Vector3(at.x, at.y - sink, at.z).distance_to(_low)
		if judged < lite_from * (1.0 - band):
			assert_false(tree["lite"], "near tree at %f" % judged)
			near += 1
		elif judged >= lite_from * (1.0 + band):
			assert_true(tree["lite"], "lite tree at %f" % judged)
			lite += 1
	assert_true(near > 0 and lite > 0, "%d near, %d lite" % [near, lite])
	for species in TreeSpecies.all():
		for variant in TreeMeshes.VARIANTS:
			var values := LookPreset.vegetation()
			var own := ForestField._variant_scale(species, variant, values)
			var scaled := ForestField._lite_scale(species, variant, values)
			var height := TreeField.model_size(species, variant).y * own.y
			var lite_height := TreeField.model_size(species, 0).y * scaled.y
			assert_true(is_equal_approx(height, lite_height), "%s %d" % [species, variant])


## The damage field fells the full trees in a burnt wreck's core and chars some at its edge (the
## compute pass and the impostors decide the same per tree, TASK-238).
func test_the_damage_field_fells_and_chars_the_reference_trees() -> void:
	var forest := _view.vegetation().forest
	var saved := forest.damage
	var trees := forest.full_trees_around(_low)
	var victim: Vector3 = trees[0]["position"]
	var field := DamageField.new(Rect2(victim.x - 2.0, victim.z - 2.0, 4.0, 4.0))
	field.add(DamageStamp.make(DamageStamp.Kind.BURNT, Vector2(victim.x, victim.z), 0.15, 1.0, 5))
	forest.damage = field
	var after := forest.full_trees_around(_low)
	forest.damage = saved
	assert_true(after.size() < trees.size(), "%d -> %d" % [trees.size(), after.size()])
	for tree in after:
		var p: Vector3 = tree["position"]
		assert_true(Vector2(p.x, p.z).distance_to(Vector2(victim.x, victim.z)) > 0.0)
	assert_eq(
		forest.full_trees_around(_low).size(), trees.size(), "without the field all stand again"
	)


## The compute shader compiles (glslang at import) and the forest's block has the size the shader
## declares, its fields where the shader reads them; the window, camera and lists are the common
## block of CompactedScatterLayer (TASK-236).
func test_the_compute_shader_compiles_and_its_parameter_block_has_the_shaders_layout() -> void:
	var file := load(ForestFullTrees.SHADER_PATH) as RDShaderFile
	assert_true(file != null, "forest_cells.glsl imported")
	assert_eq(file.get_spirv().compile_error_compute, "")
	var field := _view.vegetation().forest.full_trees_field()
	var saved := field.damage
	field.damage = DamageField.new(Rect2(1.5, 2.5, 4.0, 4.0))
	var params := field._params()
	field.damage = saved
	assert_eq(params.size(), ForestFullTrees.PARAMS_BYTES)
	# fill_area after flags and height_cells; cap (range, tallest, half width) the 10th vec4.
	var area: Vector4 = _view.vegetation().forest._impostor_material.get_shader_parameter(
		&"fill_area"
	)
	assert_true(is_equal_approx(params.decode_float(32), area.x))
	assert_true(is_equal_approx(params.decode_float(9 * 16), field._cap))
	assert_true(params.decode_float(9 * 16 + 4) > 0.0, "tallest tree")
	assert_true(is_equal_approx(params.decode_float(9 * 16 + 12), field.lite_from), "lite_from")
	# The lite scales follow the 8 vec4 of the near scales (model 0's lite scale first).
	var lite0 := field._lite_scales[0]
	assert_true(is_equal_approx(params.decode_float(20 * 16), lite0.x))
	assert_true(is_equal_approx(params.decode_float(20 * 16 + 4), lite0.y))
	# Then the damage field's rect (x, z, 1 / texel, texel) and (on, depth max), and the four vec4
	# of the forest edge mantle (TASK-253c) last.
	var at := ForestFullTrees.PARAMS_BYTES - 32 - 64
	assert_eq(params.decode_float(at), 1.5)
	assert_eq(params.decode_float(at + 4), 2.5)
	assert_true(is_equal_approx(params.decode_float(at + 20), DamageField.DEPTH_MAX))
	var mantle: Vector4 = _view.vegetation().forest._impostor_material.get_shader_parameter(
		&"mantle_c"
	)
	assert_true(is_equal_approx(params.decode_float(at + 32 + 32 + 8), mantle.z), "mantle on")
	var common := field.layer().params_bytes(_camera, 0.5, Rect2i(-3, 4, 50, 60))
	assert_eq(common.size(), CompactedScatterLayer.PARAMS_BYTES)
	assert_eq(common.decode_s32(0), -3)
	assert_eq(common.decode_s32(12), 60)
	assert_true(is_equal_approx(common.decode_float(16), _camera.x))
	assert_eq(common.decode_float(28), 0.5)


## Without a RenderingDevice the field draws nothing and the impostors start at the camera.
func test_without_a_gpu_the_impostors_take_the_trees_from_the_camera() -> void:
	var forest := _view.vegetation().forest
	var field := forest.full_trees_field()
	var cap: float = forest._impostor_material.get_shader_parameter(&"full_cap")
	assert_eq(cap == 0.0, not field.gpu())


## The range follows the view's far edge, between the least range and the setup's most; the field's
## reach and the impostors' cap follow it.
func test_the_range_follows_the_view_and_is_clamped() -> void:
	var forest := _view.vegetation().forest
	var field := forest.full_trees_field()
	var most := field.reach_max()
	forest.set_full_range(INF)
	assert_true(is_equal_approx(field.reach(), most))
	forest.set_full_range(0.0)
	var least := MapScale.to_units(ForestField.MIN_FULL_RANGE_M) * (1.0 + 0.08)
	assert_true(is_equal_approx(field.reach(), least), "%f vs %f" % [field.reach(), least])
	var cap := MapScale.to_units(100.0)
	forest.set_full_range(cap)
	assert_true(is_equal_approx(field.reach(), cap * 1.08))
	forest.set_full_range(INF)


## The far edge of the view: finite for a camera looking down, INF where it sees the horizon.
func test_the_far_view_distance_is_the_ground_at_the_top_of_the_viewport() -> void:
	var at := Vector3(0.0, 40.0, 0.0)
	var down := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-45.0)), at)
	var far := RealScaleVegetation.far_view_distance_of(down, 50.0, 16.0 / 9.0, 0.0)
	# The top edge looks 45 - 25 = 20 degrees below the horizon: 40 / sin(20 deg), plus a tenth.
	assert_true(far > 40.0 / sin(deg_to_rad(20.0)) and far < INF, "%f" % far)
	var level := Transform3D(Basis.IDENTITY, at)
	assert_eq(RealScaleVegetation.far_view_distance_of(level, 50.0, 16.0 / 9.0, 0.0), INF)
