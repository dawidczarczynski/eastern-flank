class_name RoadFurnitureMeshes
extends RefCounted
## The meshes of the road furniture kinds (TASK-218a), small boxes in metres. Local frame of an item
## (see RoadFurnitureItems): +X along the road, +Y up, +Z away from the road centre, origin on
## the ground at the item's point. Vertex colour = the part's tint; a SIGN plate has COLOR.a = 1 and
## UV in 0..1 over its face (the shader looks the picture up in RoadSignAtlas). Each mesh stays
## well under 300 triangles; ZEBRA is a flat set of stripes over -1..1 across the road (the shader
## scales Z by the carriageway half width).

const GALVANISED := Color(0.68, 0.7, 0.72)
const STEEL := Color(0.36, 0.37, 0.38)
const CONCRETE := Color(0.62, 0.61, 0.58)
const PANEL := Color(0.2, 0.26, 0.24)
const PAINT := Color(0.9, 0.9, 0.87)
const DARK := Color(0.12, 0.12, 0.13)
## Sign plate: width and height, centre height and the pole height, metres.
const PLATE_M := 0.8
const PLATE_CENTRE_M := 2.4
const POLE_M := 2.8
const STRIPES := 7

var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colours := PackedColorArray()
var _uvs := PackedVector2Array()


static func mesh_of(kind: int, rules: RoadFurnitureRules) -> ArrayMesh:
	var b := RoadFurnitureMeshes.new()
	match kind:
		RoadFurnitureRules.Kind.GUARDRAIL:
			b._guardrail(rules.rows_for(kind, 1)[0].spacing_m)
		RoadFurnitureRules.Kind.MEDIAN:
			b._median(rules.rows_for(kind, 1)[0].spacing_m)
		RoadFurnitureRules.Kind.SCREEN:
			b._screen(rules.rows_for(kind, 1)[0].spacing_m)
		RoadFurnitureRules.Kind.SIGN:
			b._sign()
		RoadFurnitureRules.Kind.LIGHT:
			b._light()
		RoadFurnitureRules.Kind.DELINEATOR:
			b._delineator()
		RoadFurnitureRules.Kind.ZEBRA:
			b._zebra(rules.zebra_width_m)
	return b._commit()


func _commit() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colours
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## A box of `size` centred at `c`; the underside is left out.
func _box(c: Vector3, size: Vector3, colour: Color) -> void:
	var h := size * 0.5
	var faces := [
		[
			Vector3.RIGHT,
			Vector3(h.x, -h.y, h.z),
			Vector3(h.x, -h.y, -h.z),
			Vector3(h.x, h.y, -h.z),
			Vector3(h.x, h.y, h.z)
		],
		[
			Vector3.LEFT,
			Vector3(-h.x, -h.y, -h.z),
			Vector3(-h.x, -h.y, h.z),
			Vector3(-h.x, h.y, h.z),
			Vector3(-h.x, h.y, -h.z)
		],
		[
			Vector3.UP,
			Vector3(-h.x, h.y, h.z),
			Vector3(h.x, h.y, h.z),
			Vector3(h.x, h.y, -h.z),
			Vector3(-h.x, h.y, -h.z)
		],
		[
			Vector3.BACK,
			Vector3(-h.x, -h.y, h.z),
			Vector3(h.x, -h.y, h.z),
			Vector3(h.x, h.y, h.z),
			Vector3(-h.x, h.y, h.z)
		],
		[
			Vector3.FORWARD,
			Vector3(h.x, -h.y, -h.z),
			Vector3(-h.x, -h.y, -h.z),
			Vector3(-h.x, h.y, -h.z),
			Vector3(h.x, h.y, -h.z)
		],
	]
	for face: Array in faces:
		var n: Vector3 = face[0]
		_quad(c + face[1], c + face[2], c + face[3], c + face[4], n, colour)


## A quad of corners a, b, c, d (counter-clockwise seen from outside, along `n`).
func _quad(
	a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, colour: Color, uv := false
) -> void:
	# Godot's front faces are clockwise seen from outside: (a, c, b) and (a, d, c).
	var order := [a, c, b, a, d, c]
	var coords := [
		Vector2(0, 1), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Vector2(0, 0), Vector2(1, 0)
	]
	# COLOR.a = 1 only on a picture plate.
	var tint := colour if uv else Color(colour.r, colour.g, colour.b, 0.0)
	for i in 6:
		_vertices.append(order[i])
		_normals.append(n)
		_colours.append(tint)
		_uvs.append(coords[i] if uv else Vector2.ZERO)


func _guardrail(length: float) -> void:
	var half := length * 0.5
	_box(Vector3(0, 0.6, 0), Vector3(length, 0.3, 0.06), GALVANISED)
	for x in [-half + 0.1, 0.0, half - 0.1]:
		_box(Vector3(x, 0.35, -0.08), Vector3(0.1, 0.7, 0.12), STEEL)


func _median(length: float) -> void:
	_box(Vector3(0, 0.125, 0), Vector3(length, 0.25, 0.5), CONCRETE)
	_box(Vector3(0, 0.575, 0), Vector3(length, 0.65, 0.22), CONCRETE)


func _screen(length: float) -> void:
	var half := length * 0.5
	_box(Vector3(0, 1.6, 0), Vector3(length, 3.0, 0.14), PANEL)
	for x in [-half, half]:
		_box(Vector3(x, 1.65, -0.1), Vector3(0.18, 3.3, 0.2), STEEL)


func _sign() -> void:
	_box(Vector3(0, POLE_M * 0.5, 0), Vector3(0.07, POLE_M, 0.07), STEEL)
	var top := PLATE_CENTRE_M + PLATE_M * 0.5
	var bottom := PLATE_CENTRE_M - PLATE_M * 0.5
	var w := PLATE_M * 0.5
	# Front face towards -X (the traffic), the picture; the back is plain.
	_quad(
		Vector3(-0.05, bottom, -w),
		Vector3(-0.05, bottom, w),
		Vector3(-0.05, top, w),
		Vector3(-0.05, top, -w),
		Vector3.LEFT,
		Color(1, 1, 1, 1),
		true
	)
	_quad(
		Vector3(-0.03, bottom, w),
		Vector3(-0.03, bottom, -w),
		Vector3(-0.03, top, -w),
		Vector3(-0.03, top, w),
		Vector3.RIGHT,
		STEEL
	)


func _light() -> void:
	_box(Vector3(0, 4.0, 0), Vector3(0.14, 8.0, 0.14), STEEL)
	_box(Vector3(0, 7.95, -0.8), Vector3(0.1, 0.1, 1.6), STEEL)
	_box(Vector3(0, 7.85, -1.6), Vector3(0.5, 0.14, 0.3), DARK)


func _delineator() -> void:
	_box(Vector3(0, 0.45, 0), Vector3(0.1, 0.9, 0.1), PAINT)
	_box(Vector3(0, 0.62, 0), Vector3(0.105, 0.14, 0.105), DARK)


func _zebra(width: float) -> void:
	var unit := 2.0 / (2 * STRIPES - 1)
	for j in STRIPES:
		var z0 := -1.0 + 2.0 * j * unit
		var z1 := z0 + unit
		_quad(
			Vector3(-width * 0.5, 0, z1),
			Vector3(width * 0.5, 0, z1),
			Vector3(width * 0.5, 0, z0),
			Vector3(-width * 0.5, 0, z0),
			Vector3.UP,
			PAINT
		)
