class_name DeploymentAreaView
extends MeshInstance3D
## The deployment area drawn on the ground (TASK-210): one draped grid whose UV.x is the distance to
## the edge (DeploymentArea.edge_distance); assets/shaders/deployment_area.gdshader draws fill,
## hatch and outline from it, over the trees in front of it. Built once per
## battle, gone after the start.

const SHADER := preload("res://assets/shaders/deployment_area.gdshader")
## Outlines the units and buildings that stand in the area (TASK-355).
const OUTLINE_SHADER := preload("res://assets/shaders/deployment_outline.gdshader")
const OUTLINE_SATURATION := 0.85
const FADE_SECONDS := 0.3
## Grid step in metres: every point costs a ground query (~26 us), so finer is slow on an area of
## half the map. One longer than MAX_CELLS steps, more than a battle map, takes a larger step.
const STEP_M := 50.0
const MAX_CELLS := 210

var _material: ShaderMaterial
var _outline: ShaderMaterial


## `place` puts a metre point on the ground (Vector2 -> Vector3).
func show_area(area: DeploymentArea, colour: Color, place: Callable) -> void:
	name = "DeploymentArea"
	mesh = build_mesh(area, place)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.set_shader_parameter(&"colour", colour)
	GroundOverlay.prepare(_material)
	_outline = ShaderMaterial.new()
	_outline.shader = OUTLINE_SHADER
	# Stronger than the area's pale line, which reads as white on a dark hull.
	var strong := Color.from_hsv(colour.h, maxf(colour.s, OUTLINE_SATURATION), 1.0)
	_outline.set_shader_parameter(&"colour", strong)
	var corners := PackedVector2Array()
	for p in area.hull:
		var world: Vector3 = place.call(p)
		corners.append(Vector2(world.x, world.z))
	_outline.set_shader_parameter(&"corners", corners)
	_outline.set_shader_parameter(&"corner_count", corners.size())
	_material.next_pass = _outline
	material_override = _material


## Fades the area out and frees it.
func finish() -> void:
	var tween := create_tween()
	tween.tween_method(
		func(alpha: float) -> void:
			_material.set_shader_parameter(&"fade", alpha)
			_outline.set_shader_parameter(&"fade", alpha),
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
	# Plain indexed loops: a battle area has some 15,000 grid points.
	var distances := PackedFloat32Array()
	distances.resize(columns * rows)
	var vertex_of := PackedInt32Array()  # grid point -> vertex, -1 = not used yet
	vertex_of.resize(columns * rows)
	vertex_of.fill(-1)
	for row in rows:
		for column in columns:
			var at := bounds.position + Vector2(column, row) * step
			distances[row * columns + column] = area.edge_distance(at)
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var corners := PackedInt32Array([0, 0, 0, 0])
	for row in rows - 1:
		for column in columns - 1:
			var a := row * columns + column
			var c := a + columns + 1
			if (
				distances[a] < 0.0
				and distances[a + 1] < 0.0
				and distances[c] < 0.0
				and distances[c - 1] < 0.0
			):
				continue
			for k in 4:
				var x := column + (1 if k == 1 or k == 2 else 0)
				var y := row + (1 if k >= 2 else 0)
				var i := y * columns + x
				if vertex_of[i] < 0:
					vertex_of[i] = vertices.size()
					vertices.append(place.call(bounds.position + Vector2(x, y) * step))
					uvs.append(Vector2(distances[i], 0.0))
				corners[k] = vertex_of[i]
			indices.append(corners[0])
			indices.append(corners[1])
			indices.append(corners[2])
			indices.append(corners[0])
			indices.append(corners[2])
			indices.append(corners[3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result
