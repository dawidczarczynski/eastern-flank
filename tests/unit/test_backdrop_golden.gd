extends TestCase
## TASK-204: the `balanced` look of the map edge stays byte-identical. Hashes of the backdrop ring
## (ground mesh, canopy mesh, ring trees) of a small authored-elevation map, built under the
## `balanced` VisualScale preset at HIGH and LOW quality, compared with the values recorded before
## TASK-204 changed the `true` ring. A failing hash prints the new value: update it only for an
## intended change of the `balanced` look.

const Fixtures := preload("res://tests/fixtures.gd")

## Recorded before TASK-204 (2026-11-29).
const GOLDEN_HIGH := {"Backdrop": 1335932526, "BackdropCanopy": 2997110897, "ring_trees": 199}
const GOLDEN_LOW := {"Backdrop": 1335932526, "BackdropCanopy": -1, "ring_trees": 0}


## A radius-3 map with authored elevation: a hill in the north-east, a low south-west, a forest
## and a field so the ring copies more than one terrain.
static func authored_grid() -> HexGrid:
	var grid := Fixtures.plains_grid(3)
	grid.authored_elevation = true
	for c in grid.coords():
		var w := Hex.to_world(c, 1.0)
		grid.set_elevation(c, 0.4 + 0.08 * w.x - 0.06 * w.z)
		if c.x >= 2:
			grid.set_terrain(c, Terrain.Type.FOREST)
		elif c.y >= 2:
			grid.set_terrain(c, Terrain.Type.FIELDS)
	return grid


func before_each() -> void:
	VisualScale.reset()


func after_each() -> void:
	VisualScale.reset()


static func _mesh_hash(view: MapView, node_name: String) -> int:
	if not view._tiles_root.has_node(node_name):
		return -1
	var mesh := (view._tiles_root.get_node(node_name) as MeshInstance3D).mesh as ArrayMesh
	var arrays := mesh.surface_get_arrays(0)
	var parts := PackedByteArray()
	for k in [
		Mesh.ARRAY_VERTEX,
		Mesh.ARRAY_NORMAL,
		Mesh.ARRAY_TEX_UV,
		Mesh.ARRAY_TEX_UV2,
		Mesh.ARRAY_COLOR,
		Mesh.ARRAY_CUSTOM0,
		Mesh.ARRAY_CUSTOM1,
		Mesh.ARRAY_INDEX
	]:
		var a: Variant = arrays[k]
		if a != null:
			parts.append_array(var_to_bytes(a))
	return hash(parts)


static func hashes(quality: Dictionary) -> Dictionary:
	var view := Fixtures.map_view(authored_grid(), quality)
	var result := {
		"Backdrop": _mesh_hash(view, "Backdrop"),
		"BackdropCanopy": _mesh_hash(view, "BackdropCanopy"),
		"ring_trees": view.trees().backdrop_count(),
	}
	view.free()
	return result


func _check(level: GraphicsQuality.Level, golden: Dictionary) -> void:
	var got := hashes(GraphicsQuality.features(level))
	assert_eq(got, golden, "balanced backdrop at level %d: %s" % [level, got])


func test_balanced_high_backdrop_is_unchanged() -> void:
	_check(GraphicsQuality.Level.HIGH, GOLDEN_HIGH)


func test_balanced_low_backdrop_is_unchanged() -> void:
	_check(GraphicsQuality.Level.LOW, GOLDEN_LOW)
