class_name FarLand
extends RefCounted
## The land beyond the drawn world (TASK-317b, GraphicsQuality "far_land", battle look): one coarse
## ring around the backdrop, from its edge heights to a rolling plain, in the ground's satellite
## colours mirrored at the edge (far_land.gdshader). It hides the sea plane that shows as a blue
## band under the horizon, and gives the sky a horizon of land.

const NODE := "FarLand"
const SHADER := "res://assets/shaders/far_land.gdshader"
## The land melts into the haze between these distances from the camera. World units, like ROWS:
## both only have to end before the battle camera's far plane, which is 220 units at any map scale.
const MELT := Vector2(90.0, 200.0)
## The ring's rows (world units outside the edge).
const ROWS: Array[float] = [-0.6, 0.0, 2.0, 5.0, 10.0, 18.0, 30.0, 50.0, 80.0, 130.0, 200.0]
## Points along each side of the edge.
const SIDE := 48
## Over this distance the edge's heights ease into the plain.
const EASE_M := 5800.0
## Height of the plain's rolling hills and the distance from one to the next.
const HILLS_M := 72.0
const HILL_SPACING_M := 4800.0
const HILL_SEED := 317
## The first row lies this far under the drawn edge, so no gap opens between the two meshes.
const TUCK_M := 7.0


## The ring around `edge`; `height_at(x, z)` gives the drawn land's height at the edge.
static func build(edge: Rect2, height_at: Callable, satellite: SatelliteColour) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = NODE
	instance.mesh = ring_mesh(edge, height_at)
	instance.material_override = _material(edge, satellite)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


static func ring_mesh(edge: Rect2, height_at: Callable) -> ArrayMesh:
	var hills := FastNoiseLite.new()
	hills.seed = HILL_SEED
	hills.frequency = 1.0 / MapScale.to_units(HILL_SPACING_M)
	var outline := outline_points(edge)
	var plain := 0.0
	var ease_over := MapScale.to_units(EASE_M)
	var rise := MapScale.to_units(HILLS_M)
	var tuck := MapScale.to_units(TUCK_M)
	var heights := PackedFloat32Array()
	for p in outline:
		var h: float = height_at.call(p.x, p.y)
		heights.append(h)
		plain += h / outline.size()
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center := edge.get_center()
	for out in ROWS:
		for i in outline.size():
			# Every row is the outline scaled away from the centre: corners stay corners.
			var grown := Vector2.ONE + Vector2(out, out) / (edge.size * 0.5)
			var p := center + (outline[i] - center) * grown
			var ease_out := smoothstep(0.0, ease_over, out)
			var h := lerpf(heights[i], plain, ease_out) - (tuck if out <= 0.0 else 0.0)
			h += hills.get_noise_2d(p.x, p.y) * rise * ease_out
			tool.add_vertex(Vector3(p.x, h, p.y))
	var n := outline.size()
	for row in ROWS.size() - 1:
		for i in n:
			var a := row * n + i
			var b := row * n + (i + 1) % n
			for index: int in [a, a + n, b, b, a + n, b + n]:
				tool.add_index(index)
	tool.generate_normals()
	return tool.commit()


## The points of the edge's outline, clockwise seen from above (x right, z down).
static func outline_points(edge: Rect2) -> PackedVector2Array:
	var corners: Array[Vector2] = [
		edge.position,
		Vector2(edge.end.x, edge.position.y),
		edge.end,
		Vector2(edge.position.x, edge.end.y),
	]
	var result := PackedVector2Array()
	for side in 4:
		for i in SIDE:
			result.append(corners[side].lerp(corners[(side + 1) % 4], float(i) / SIDE))
	return result


static func _material(edge: Rect2, satellite: SatelliteColour) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load(SHADER)
	SatelliteColour.apply(material, satellite)
	var mirrored := edge
	if satellite != null:
		var margin := MapScale.to_units(LookPreset.satellite()["edge_m"])
		mirrored = edge.intersection(satellite.rect.grow(-margin))
	material.set_shader_parameter(
		&"mirror_rect",
		Vector4(mirrored.position.x, mirrored.position.y, mirrored.size.x, mirrored.size.y)
	)
	var air := LookPreset.air()
	material.set_shader_parameter(&"melt", MELT)
	material.set_shader_parameter(&"haze", air["color"])
	return material
