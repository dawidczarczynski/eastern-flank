class_name GroundSheet
extends MultiMeshInstance3D
## One flat grid laid on the terrain lattice by its shader (TASK-211): a patch of PATCH x PATCH
## cells, instanced over the rectangle to cover, with the vertex heights read from a texture of the
## lattice (assets/shaders/ground_sheet.gdshaderinc). One draw call whatever the area, and nothing
## to build on the CPU when the drawn shape changes.

const PATCH := 32

static var _patch_mesh: ArrayMesh

var material := ShaderMaterial.new()

var _origin := Vector2.ZERO
var _step := 1.0
var _cells := Vector2i.ZERO
var _rect := Rect2()


## The heights of the lattice's vertices as one R32F texture, from its cached height blocks.
static func height_texture(lattice: TerrainLattice) -> ImageTexture:
	var width := lattice.cells.x + 1
	var height := lattice.cells.y + 1
	var side := TerrainLattice.CELLS_PER_CHUNK + 1
	var values := PackedFloat32Array()
	values.resize(width * height)
	var counts := lattice.chunk_counts()
	for cy in counts.y:
		for cx in counts.x:
			var block := lattice.block(Vector2i(cx, cy))
			var i0 := cx * TerrainLattice.CELLS_PER_CHUNK
			var j0 := cy * TerrainLattice.CELLS_PER_CHUNK
			for b in mini(side, height - j0):
				var row := (j0 + b) * width + i0
				for a in mini(side, width - i0):
					values[row + a] = block[b * side + a]
	return ImageTexture.create_from_image(
		Image.create_from_data(width, height, false, Image.FORMAT_RF, values.to_byte_array())
	)


func setup(shader: Shader, lattice: TerrainLattice, heights: Texture2D, lift: float) -> void:
	_origin = lattice.origin
	_step = TerrainLattice.STEP
	_cells = lattice.cells
	BuildingGround.ensure_globals()
	material.shader = shader
	material.set_shader_parameter(&"heights", heights)
	material.set_shader_parameter(&"lattice_origin", _origin)
	material.set_shader_parameter(&"lattice_step", _step)
	material.set_shader_parameter(&"lift", lift)
	material.set_shader_parameter(&"depth_pull", GroundOverlay.depth_pull())
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = _patch()
	var counts := Vector2i(ceili(float(_cells.x) / PATCH), ceili(float(_cells.y) / PATCH))
	multimesh.instance_count = counts.x * counts.y
	multimesh.visible_instance_count = 0
	# The shader places the vertices: the engine only knows this box.
	var size := Vector2(_cells) * _step
	custom_aabb = AABB(Vector3(_origin.x, -20.0, _origin.y), Vector3(size.x, 40.0, size.y))
	visible = false


## Draws the sheet over world rectangle `rect` (XZ); hidden when that misses the map.
func cover(rect: Rect2) -> void:
	_rect = rect.intersection(Rect2(_origin, Vector2(_cells) * _step))
	if multimesh == null or not _rect.has_area():
		hide()
		return
	var from := Vector2i(((_rect.position - _origin) / _step).floor())
	var to := Vector2i(((_rect.end - _origin) / _step).ceil())
	var n := 0
	for j in range(from.y / PATCH, ceili(float(to.y) / PATCH)):
		for i in range(from.x / PATCH, ceili(float(to.x) / PATCH)):
			multimesh.set_instance_transform(n, Transform3D.IDENTITY)
			multimesh.set_instance_custom_data(n, Color(i * PATCH, j * PATCH, 0.0, 0.0))
			n += 1
	multimesh.visible_instance_count = n
	material.set_shader_parameter(
		&"cover_cells", Vector4(from.x, from.y, mini(to.x, _cells.x), mini(to.y, _cells.y))
	)
	show()


## The covered world rectangle (no size when hidden).
func covered() -> Rect2:
	return _rect if visible else Rect2()


## A flat grid of PATCH x PATCH unit cells in XZ, split like the terrain's quads.
static func _patch() -> ArrayMesh:
	if _patch_mesh != null:
		return _patch_mesh
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for j in PATCH + 1:
		for i in PATCH + 1:
			vertices.append(Vector3(i, 0.0, j))
	for j in PATCH:
		for i in PATCH:
			var a := j * (PATCH + 1) + i
			var b := a + PATCH + 1
			indices.append_array([a, a + 1, b, a + 1, b + 1, b])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	_patch_mesh = ArrayMesh.new()
	_patch_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _patch_mesh
