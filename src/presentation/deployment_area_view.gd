class_name DeploymentAreaView
extends MeshInstance3D
## The deployment area drawn on the ground (TASK-210): one draped grid whose UV.x is the distance to
## the edge (DeploymentArea.edge_distance); assets/shaders/deployment_area.gdshader draws fill,
## hatch and outline from it. Built once per battle, gone after the start.

const SHADER := preload("res://assets/shaders/deployment_area.gdshader")
const FADE_SECONDS := 0.3
## Grid step in metres; a large area takes a coarser one (MAX_CELLS along its longer side).
const STEP_M := 25.0
const MAX_CELLS := 120

var _material: ShaderMaterial


## `place` puts a metre point on the ground (Vector2 -> Vector3).
func show_area(area: DeploymentArea, colour: Color, place: Callable) -> void:
	name = "DeploymentArea"
	mesh = build_mesh(area, place)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	BuildingGround.ensure_globals()
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.set_shader_parameter(&"colour", colour)
	_material.set_shader_parameter(&"depth_pull", GroundOverlay.depth_pull())
	material_override = _material


## Fades the area out and frees it.
func finish() -> void:
	var tween := create_tween()
	tween.tween_method(
		func(alpha: float) -> void: _material.set_shader_parameter(&"fade", alpha),
		1.0,
		0.0,
		FADE_SECONDS
	)
	tween.tween_callback(queue_free)


## The grid over the area and one cell around it; cells wholly outside are left out.
static func build_mesh(area: DeploymentArea, place: Callable) -> ArrayMesh:
	var bounds := Rect2(area.hull[0], Vector2.ZERO)
	for p in area.hull:
		bounds = bounds.expand(p)
	bounds = bounds.grow(area.margin_m)
	var step := maxf(STEP_M, maxf(bounds.size.x, bounds.size.y) / MAX_CELLS)
	bounds = bounds.grow(step)
	var columns := ceili(bounds.size.x / step) + 1
	var rows := ceili(bounds.size.y / step) + 1
	var distances := PackedFloat32Array()
	for row in rows:
		for column in columns:
			distances.append(area.edge_distance(bounds.position + Vector2(column, row) * step))
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var used := {}  # grid point -> vertex
	for row in rows - 1:
		for column in columns - 1:
			var a := row * columns + column
			var corners := [a, a + 1, a + columns + 1, a + columns]
			var outside := corners.all(func(i: int) -> bool: return distances[i] < 0.0)
			if outside:
				continue
			for i: int in corners:
				if used.has(i):
					continue
				used[i] = vertices.size()
				@warning_ignore("integer_division")
				var at := bounds.position + Vector2(i % columns, i / columns) * step
				vertices.append(place.call(at))
				uvs.append(Vector2(distances[i], 0.0))
			for i: int in [0, 1, 2, 0, 2, 3]:
				indices.append(used[corners[i]])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result
