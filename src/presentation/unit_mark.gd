class_name UnitMark
extends MeshInstance3D
## The mark of a unit on the ground (TASK-211): a circle of its footprint radius in its side's
## colour with a wedge where it faces, one draw (assets/shaders/unit_mark.gdshader) on a small grid
## draped over the ground. Lines keep their width on screen, so the mark never balloons close up.

const SHADER := preload("res://assets/shaders/unit_mark.gdshader")
## Cells of the draped grid per side.
const CELLS := 8
## The grid reaches this many radii from the centre (the wedge's tip is at WEDGE_TIP).
const EXTENT := 1.36
const LIFT := 0.035
const RING_PX := 2.0
const RING_PX_SELECTED := 3.0
const RING_ALPHA := 0.8
const RING_ALPHA_DONE := 0.4
const FILL_ALPHA := 0.07
const FILL_ALPHA_HOVERED := 0.18
const FILL_ALPHA_SELECTED := 0.26
## How far a selected unit's colour goes towards white.
const SELECTED_LIGHTEN := 0.35

## Footprint radius in world units.
var radius := 0.65
var _material := ShaderMaterial.new()


func _init() -> void:
	BuildingGround.ensure_globals()
	_material.shader = SHADER
	_material.set_shader_parameter(&"depth_pull", GroundOverlay.depth_pull())
	material_override = _material
	top_level = true  # vertices are in world space
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Drapes the mark round world point `at` on `ground` (x, z) -> height.
func drape(at: Vector3, ground: Callable) -> void:
	var half := radius * EXTENT
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for j in CELLS + 1:
		for i in CELLS + 1:
			var uv := (Vector2(i, j) / CELLS * 2.0 - Vector2.ONE) * EXTENT
			var x := at.x + uv.x * radius
			var z := at.z + uv.y * radius
			var y := float(ground.call(x, z)) if ground.is_valid() else at.y
			vertices.append(Vector3(x, y + LIFT, z))
			uvs.append(uv)
	for j in CELLS:
		for i in CELLS:
			var a := j * (CELLS + 1) + i
			var b := a + CELLS + 1
			indices.append_array([a, a + 1, b, a + 1, b + 1, b])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var draped := ArrayMesh.new()
	draped.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh = draped
	custom_aabb = draped.get_aabb().grow(half * 0.1)


## The wedge points along model yaw `yaw` (a model at yaw 0 looks along +X).
func set_yaw(yaw: float) -> void:
	_material.set_shader_parameter(&"ahead", Vector2(cos(yaw), -sin(yaw)))


## Colour and strength follow the unit's state.
func style(colour: Color, selected: bool, hovered: bool, done: bool) -> void:
	var line := colour.lerp(Color.WHITE, SELECTED_LIGHTEN) if selected else colour
	line.a = 1.0 if selected else (RING_ALPHA_DONE if done else RING_ALPHA)
	var fill := colour
	if selected:
		fill.a = FILL_ALPHA_SELECTED
	elif hovered:
		fill.a = FILL_ALPHA_HOVERED
	else:
		fill.a = FILL_ALPHA
	_material.set_shader_parameter(&"line_colour", line)
	_material.set_shader_parameter(&"fill_colour", fill)
	_material.set_shader_parameter(&"line_px", RING_PX_SELECTED if selected else RING_PX)


func line_colour() -> Color:
	return _material.get_shader_parameter(&"line_colour")


func fill_colour() -> Color:
	return _material.get_shader_parameter(&"fill_colour")


func line_width() -> float:
	return _material.get_shader_parameter(&"line_px")
