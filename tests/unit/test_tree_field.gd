extends TestCase

const Fixtures := preload("res://tests/fixtures.gd")

## The forest map at HIGH quality, built once for the tests that only read its trees.
static var _forest: MapView

var _view: MapView
var _view_is_shared := false


func before_each() -> void:
	_view = MapView.new()
	_view._ready()


func after_each() -> void:
	if not _view_is_shared:
		_view.free()
	VisualScale.reset()


func after_all() -> void:
	if _forest != null:
		_forest.free()
		_forest = null


func _forest_grid(radius: int) -> HexGrid:
	var grid := Fixtures.plains_grid(radius)
	for c in grid.coords():
		grid.set_terrain(c, Terrain.Type.FOREST)
	return grid


func _use_forest() -> void:
	if _forest == null:
		_forest = Fixtures.map_view(
			_forest_grid(2), GraphicsQuality.features(GraphicsQuality.Level.HIGH)
		)
	_view.free()
	_view = _forest
	_view_is_shared = true


func _world_aabb(tree: Dictionary) -> AABB:
	var field := TreeField.new()
	field.setup([tree])
	var node := field.lod0_nodes()[0]
	var t := node.global_transform if node.is_inside_tree() else node.transform
	var world := t * field.instance_transforms(node)[0]
	var aabb := world * node.multimesh.mesh.get_aabb()
	field.free()
	return aabb


## The tree stands at its real size (VisualScale.tree_size through MapScale) about its base.
func test_instance_size_follows_the_map_scale() -> void:
	var tree := {
		"position": Vector3(1.3, 0.2, -2.1),
		"scale": 0.9,
		"height_scale": 1.0,
		"yaw": 0.4,
		"conifer": false,
		"k": 0.3
	}
	var big := _world_aabb(tree)
	MapScale.metres_per_unit = MapScale.DEFAULT_METRES_PER_UNIT * 2.0
	var small := _world_aabb(tree)
	MapScale.reset()
	assert_true(
		absf(big.size.y / small.size.y - 2.0) < 0.02, "ratio %f" % (big.size.y / small.size.y)
	)
	assert_true(absf(big.position.y - small.position.y) < 1e-4, "base unchanged")
	var field := TreeField.new()
	field.setup([tree])
	var node := field.lod0_nodes()[0]
	var origin := node.position + field.instance_transforms(node)[0].origin
	assert_true(origin.is_equal_approx(tree["position"]), "position unchanged")
	field.free()


func _expected_shadow(node: MultiMeshInstance3D) -> GeometryInstance3D.ShadowCastingSetting:
	var species: StringName = node.get_meta(&"species")
	if species in TreeField.NO_SHADOW_SPECIES:
		return GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func test_chunk_origins_and_instances_inside_the_chunk() -> void:
	_use_forest()
	# A chunk holds the trees of the tiles whose centre lies in it (ScatterPlanner.plan_rect).
	var half := TreeField.CHUNK_SIZE * 0.5 + ScatterPlanner.TILE_REACH + 1e-4
	for node: MultiMeshInstance3D in _view.trees().get_children():
		var p := node.position
		var chunk := TreeField.chunk_of(p)
		assert_true(p.is_equal_approx(TreeField.chunk_center(chunk)), "origin %s" % p)
		var transforms := _view.trees().instance_transforms(node)
		assert_eq(transforms.size(), node.multimesh.instance_count)
		for t in transforms:
			var local := t.origin
			if absf(local.x) > half or absf(local.z) > half:
				_fail("%s: instance %s outside the chunk" % [node.name, local])
				return


## Every planned tree once as a full tree (LOD0) and once as an impostor; LOD0 ends across the
## species' full range, its nodes' visibility ranges RANGE_SLACK past that band.
func test_every_planned_tree_once_per_lod_with_the_true_bands() -> void:
	_use_forest()
	var trees := _view.trees()
	var lod0 := TreeField.instance_total(trees.lod0_nodes())
	assert_true(lod0 > 0)
	assert_eq(lod0, trees.planned_count(), "LOD0")
	assert_eq(TreeField.instance_total(trees.impostor_nodes()), trees.planned_count(), "impostors")
	for node in trees.lod0_nodes():
		var species: StringName = node.get_meta(&"species")
		var bands := TreeField.true_bands(species)
		var material := node.material_override as ShaderMaterial
		assert_eq(material.get_shader_parameter(&"lod_in"), TreeField.NO_LOD_IN)
		assert_eq(material.get_shader_parameter(&"lod_out"), bands["out"])
		var out: Vector2 = bands["out"]
		assert_true(is_equal_approx(node.visibility_range_end, out.y + TreeField.RANGE_SLACK))
		assert_eq(node.cast_shadow, _expected_shadow(node))


func test_no_tree_nodes_without_foliage() -> void:
	var quality := GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	quality["foliage"] = false
	_view.quality = quality
	_view.build(_forest_grid(1))
	assert_eq(_view.trees().get_child_count(), 0)


func test_wind_off_after_build() -> void:
	var quality := GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	quality["wind"] = false
	_view.quality = quality
	_view.build(_forest_grid(1))
	assert_eq(Wind.strength(), 0.0)


## The card shader (LOD0) and its body.
func test_foliage_shaders_load_with_their_uniforms() -> void:
	var body := FileAccess.get_file_as_string("res://assets/shaders/foliage_body.gdshaderinc")
	assert_true(body.contains("wind.gdshaderinc"), "shared wind include")
	for path: String in ["res://assets/shaders/foliage.gdshader"]:
		var shader := load(path) as Shader
		assert_true(shader != null, "%s loads" % path)
		assert_eq(shader.get_mode(), Shader.MODE_SPATIAL)
		assert_true(shader.code.contains("foliage_body.gdshaderinc"), "shared body")
		var names: Array[String] = []
		for u: Dictionary in shader.get_shader_uniform_list():
			names.append(u["name"])
		for uniform in ["leaf_color", "bark_color", "tree_height", "lod_in", "lod_out"]:
			assert_true(names.has(uniform), "%s: %s uniform" % [path, uniform])
	# Leaf cards stay in the opaque pass (depth prepass): alpha scissor only, no alpha antialiasing.
	var cards := (load("res://assets/shaders/foliage.gdshader") as Shader).code
	assert_false(cards.contains("alpha_to_coverage"), "no alpha to coverage")
	assert_false(body.contains("ALPHA_ANTIALIASING_EDGE"), "no alpha antialiasing")


func test_wind_offset_unchanged() -> void:
	var include := FileAccess.get_file_as_string("res://assets/shaders/wind.gdshaderinc")
	var expected := (
		"vec3 wind_offset(vec3 world_pos, float h, float phase) {\n"
		+ "\tvec2 dir = normalize(wind_direction);\n"
		+ "\tfloat wave = sin(TIME * wind_speed + dot(world_pos.xz, dir) * 2.3 + phase);\n"
		+ "\treturn vec3(dir.x, 0.0, dir.y) * (wind_strength * 0.012 * wave * h * h);\n"
		+ "}"
	)
	assert_true(include.contains(expected), "wind_offset as in TASK-057")
	assert_true(include.contains("vec3 wind_flutter("), "leaf flutter")
