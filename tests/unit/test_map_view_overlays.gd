extends TestCase
## TASK-049: reach outline, outside dim, hover-only fill and the faint fading grid.

const Fixtures := preload("res://tests/fixtures.gd")
const COLOR := Color("#4a7fd0")

## Plains maps of radius 1 and 2, built once and reset before each test; maps with water are
## built per test (_make).
static var _plains: Dictionary = {}
var _view: MapView
var _own: MapView


func before_all() -> void:
	for radius: int in [1, 2]:
		_plains[radius] = Fixtures.map_view(Fixtures.plains_grid(radius))


func after_all() -> void:
	for view: MapView in _plains.values():
		view.free()
	_plains.clear()


func after_each() -> void:
	if _own != null:
		_own.free()


func _use_plains(radius: int) -> void:
	_view = _plains[radius]
	Fixtures.reset_map_view(_view)


func _make(grid: HexGrid) -> void:
	_own = Fixtures.map_view(grid)
	_view = _own


func _ring() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d in Hex.DIRECTIONS:
		out.append(d)
	return out


func _vertex_count(instance: MeshInstance3D) -> int:
	if instance.mesh == null:
		return 0
	return (instance.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()


func test_reach_outline_has_one_ribbon_per_boundary_edge() -> void:
	_use_plains(1)
	_view.show_reach(_ring(), COLOR, Vector2i.ZERO)
	var area := _ring()
	area.append(Vector2i.ZERO)
	var edges := OverlayGeometry.boundary_edges(area, _view.hex_size)
	assert_eq(edges.size() / 2, 18)
	var per_edge := (
		OverlayGeometry
		. edge_ribbons(edges.slice(0, 2), MapView.REACH_LINE_WIDTH, MapView.REACH_LINE_SEGMENTS)
		. size()
	)
	assert_eq(_vertex_count(_view._reach_line), 18 * per_edge)


func _visible_meshes() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for child in _view.get_children():
		var instance := child as MeshInstance3D
		if instance != null and instance.visible and instance.mesh != null:
			out.append(instance)
	return out


func test_reach_adds_only_the_outline_and_the_dim() -> void:
	_use_plains(2)
	var before := _visible_meshes()
	_view.show_reach(_ring(), COLOR, Vector2i.ZERO)
	var added: Array[MeshInstance3D] = []
	for instance in _visible_meshes():
		if instance not in before:
			added.append(instance)
	assert_eq(added.size(), 2)
	assert_true(_view._reach_line in added)
	assert_true(_view._dim in added)


func test_dim_covers_land_outside_reach_only() -> void:
	var grid := Fixtures.plains_grid(2)
	grid.set_terrain(Vector2i(2, 0), Terrain.Type.WATER)
	_make(grid)
	_view.show_reach(_ring(), COLOR, Vector2i.ZERO)
	var land := grid.coords().size() - 1
	var patch := OverlayGeometry.hex_patch(Vector2.ZERO, 1.0, MapView.PATCH_SUBDIVISIONS).size()
	assert_true(_view._dim.visible)
	assert_eq(_vertex_count(_view._dim), (land - 7) * patch)
	_view.clear_highlights()
	assert_false(_view._dim.visible)


## TASK-212: the battle draws no tile grid and no tile under the mouse.
func test_the_battle_view_has_no_tile_grid_layer() -> void:
	_use_plains(1)
	assert_true(_view.chunks().layer(&"grid") == null)
	assert_true(_view.find_child("GridLines", true, false) == null)


func test_ground_overlays_share_the_depth_pulled_shader() -> void:
	_use_plains(2)
	_view.show_reach(_ring(), COLOR, Vector2i.ZERO)
	_view.show_attack_targets([Vector2i(1, 0)] as Array[Vector2i])
	for instance: MeshInstance3D in [_view._reach_line, _view._attack_ring]:
		var material := instance.material_override as ShaderMaterial
		assert_eq(material.shader.resource_path, "res://assets/shaders/ground_overlay.gdshader")
		assert_true(material.get_shader_parameter(&"depth_pull") > GpuGrassField.max_clump_height())
		assert_false(material.get_shader_parameter(&"ground_only"))


## Fills cover the tile a unit stands on: a pull would tint the lower half of its model.
func test_ground_fills_are_not_depth_pulled() -> void:
	_use_plains(2)
	_view.show_reach(_ring(), COLOR, Vector2i.ZERO)
	for instance: MeshInstance3D in [_view._dim]:
		var material := instance.material_override as ShaderMaterial
		assert_eq(material.shader.resource_path, "res://assets/shaders/ground_overlay.gdshader")
		assert_eq(material.get_shader_parameter(&"depth_pull"), 0.0)
		assert_true(material.get_shader_parameter(&"ground_only"))
