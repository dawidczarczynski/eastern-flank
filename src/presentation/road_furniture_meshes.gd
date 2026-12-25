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
const WOOD := Color(0.45, 0.3, 0.18)
const GLASS := Color(0.55, 0.6, 0.63)
const ROOF := Color(0.3, 0.3, 0.31)
const RUST := Color(0.32, 0.24, 0.2)
const POSTER := Color(0.62, 0.55, 0.42)
const BIN_GREEN := Color(0.16, 0.34, 0.2)
const BIN_YELLOW := Color(0.75, 0.6, 0.1)
const BIN_BLUE := Color(0.12, 0.25, 0.55)
const STOP_BLUE := Color(0.1, 0.3, 0.6)
## Sign plate: width and height, centre height and the pole height, metres.
const PLATE_M := 0.8
const PLATE_CENTRE_M := 2.4
const POLE_M := 2.8
const STRIPES := 7

var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colours := PackedColorArray()
var _uvs := PackedVector2Array()
## Which thing of a set mesh the next parts belong to (UV.x).
var _variant := 0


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
		RoadFurnitureRules.Kind.LANTERN:
			b._lantern()
		RoadFurnitureRules.Kind.STREET_SET:
			b._street_set(TownFurnitureRules.shipped())
		RoadFurnitureRules.Kind.SHELTER:
			b._shelter(TownFurnitureRules.shipped().shelter_size_m)
		RoadFurnitureRules.Kind.BIN_SHELTER:
			b._bin_shelter(TownFurnitureRules.shipped().bin_shelter_size_m)
		RoadFurnitureRules.Kind.YARD:
			b._yard(TownFurnitureRules.shipped())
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
		_uvs.append(coords[i] if uv else Vector2(_variant, 0))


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


# --- the town furniture (TASK-274d); the front of a thing faces -Z, the road or street ---


## An old town lamp: a dark post with a square glass lantern under a cap.
func _lantern() -> void:
	_box(Vector3(0, 0.2, 0), Vector3(0.26, 0.4, 0.26), DARK)
	_box(Vector3(0, 1.8, 0), Vector3(0.11, 3.0, 0.11), DARK)
	_box(Vector3(0, 3.33, 0), Vector3(0.26, 0.08, 0.26), DARK)
	_box(Vector3(0, 3.58, 0), Vector3(0.34, 0.42, 0.34), GLASS)
	_box(Vector3(0, 3.85, 0), Vector3(0.46, 0.12, 0.46), DARK)
	_box(Vector3(0, 3.96, 0), Vector3(0.16, 0.12, 0.16), DARK)


## The variants in the order of TownFurniture.DRAWN: bike rack, bench with bin, bin, railing,
## bollard.
func _street_set(town: TownFurnitureRules) -> void:
	_variant = 0
	var rack := town.rack_size_m.x
	for n in 4:
		var x := rack * (n / 3.0 - 0.5) * 0.9
		_box(Vector3(x, 0.75, 0), Vector3(0.05, 0.05, 0.6), GALVANISED)
		for z in [-0.28, 0.28]:
			_box(Vector3(x, 0.37, z), Vector3(0.05, 0.74, 0.05), GALVANISED)
	_variant = 1
	var half := town.bench_size_m.x * 0.5
	var seat := town.bench_size_m.x - 0.7
	var middle := -half + seat * 0.5
	_box(Vector3(middle, 0.45, -0.05), Vector3(seat, 0.08, 0.45), WOOD)
	_box(Vector3(middle, 0.72, 0.22), Vector3(seat, 0.3, 0.06), WOOD)
	for x in [-0.42, 0.42]:
		_box(Vector3(middle + x * seat, 0.3, 0.05), Vector3(0.07, 0.6, 0.45), DARK)
	_bin(half - 0.25)
	_variant = 2
	_bin(0.0)
	_variant = 3
	var long := town.railing_size_m.x
	_box(Vector3(0, 1.05, 0), Vector3(long, 0.07, 0.07), GALVANISED)
	_box(Vector3(0, 0.55, 0), Vector3(long, 0.05, 0.05), GALVANISED)
	for n in 5:
		_box(Vector3(long * (n / 4.0 - 0.5) * 0.99, 0.53, 0), Vector3(0.06, 1.06, 0.06), STEEL)
	_variant = 4
	_box(Vector3(0, 0.45, 0), Vector3(0.14, 0.9, 0.14), DARK)
	_box(Vector3(0, 0.8, 0), Vector3(0.15, 0.08, 0.15), PAINT)


func _bin(x: float) -> void:
	_box(Vector3(x, 0.45, 0), Vector3(0.4, 0.8, 0.4), BIN_GREEN)
	_box(Vector3(x, 0.9, 0), Vector3(0.48, 0.1, 0.48), DARK)


## Opaque grey walls behind and at the ends, a roof, a bench and the stop's post.
func _shelter(size: Vector2) -> void:
	var half := size.x * 0.5 - 0.15
	var back := size.y * 0.5 - 0.05
	_box(Vector3(0, 2.45, 0), Vector3(size.x - 0.1, 0.12, size.y), DARK)
	_box(Vector3(0, 1.3, back), Vector3(2.0 * half, 1.9, 0.05), GLASS)
	for x in [-half, half]:
		_box(Vector3(x, 1.3, back - 0.4), Vector3(0.05, 1.9, 0.8), GLASS)
		_box(Vector3(x, 1.2, back), Vector3(0.09, 2.4, 0.09), STEEL)
		_box(Vector3(x, 1.2, -back), Vector3(0.09, 2.4, 0.09), STEEL)
	_box(Vector3(-0.2, 0.48, back - 0.28), Vector3(1.8, 0.07, 0.35), WOOD)
	_box(Vector3(-0.2, 0.23, back - 0.28), Vector3(1.6, 0.46, 0.06), STEEL)
	_box(Vector3(half - 0.45, 1.5, back - 0.04), Vector3(0.6, 0.9, 0.03), PAINT)
	_box(Vector3(half + 0.1, 2.75, -back), Vector3(0.06, 0.5, 0.06), STEEL)
	_box(Vector3(half + 0.1, 3.1, -back), Vector3(0.06, 0.45, 0.45), STOP_BLUE)


## A walled and roofed stand open to the front, with three recycling bins.
func _bin_shelter(size: Vector2) -> void:
	var half := size.x * 0.5 - 0.05
	var back := size.y * 0.5 - 0.05
	_box(Vector3(0, 1.1, back), Vector3(size.x, 2.2, 0.1), CONCRETE)
	for x in [-half, half]:
		_box(Vector3(x, 1.1, 0), Vector3(0.1, 2.2, size.y - 0.1), CONCRETE)
		_box(Vector3(x, 1.15, -back), Vector3(0.12, 2.3, 0.12), STEEL)
	_box(Vector3(0, 2.36, 0), Vector3(size.x + 0.2, 0.1, size.y + 0.3), ROOF)
	var colours := [BIN_YELLOW, BIN_GREEN, BIN_BLUE]
	for n in 3:
		var x := (n - 1) * (size.x - 0.4) / 3.0
		_box(Vector3(x, 0.7, -0.1), Vector3(1.0, 1.25, 1.1), colours[n])
		_box(Vector3(x, 1.38, -0.1), Vector3(1.08, 0.12, 1.18), DARK)


## The variants: carpet-beating frame, advertising column.
func _yard(town: TownFurnitureRules) -> void:
	_variant = 0
	var half := town.frame_size_m.x * 0.5
	for x in [-half, half]:
		_box(Vector3(x, 0.9, 0), Vector3(0.09, 1.8, 0.09), RUST)
	_box(Vector3(0, 1.8, 0), Vector3(2.0 * half + 0.09, 0.09, 0.09), RUST)
	_box(Vector3(0, 1.15, 0), Vector3(2.0 * half, 0.06, 0.06), RUST)
	_variant = 1
	var radius := town.column_size_m.x * 0.5
	_prism(0.3, radius, CONCRETE, 0.0)
	_prism(2.5, radius * 0.88, POSTER, 0.3)
	_prism(0.18, radius * 1.05, DARK, 2.8)
	_prism(0.3, radius * 0.45, DARK, 2.98)


## An upright eight-sided prism from `base` up, `height` tall; every other side a shade lighter.
func _prism(height: float, radius: float, colour: Color, base: float) -> void:
	for n in 8:
		var a := TAU * n / 8.0
		var b := TAU * (n + 1) / 8.0
		var p := Vector3(cos(a), 0.0, sin(a)) * radius
		var q := Vector3(cos(b), 0.0, sin(b)) * radius
		var low := Vector3(0, base, 0)
		var high := Vector3(0, base + height, 0)
		var tint := colour.lightened(0.25) if n % 2 == 0 and colour == POSTER else colour
		_quad(q + low, p + low, p + high, q + high, ((p + q) * 0.5).normalized(), tint)
		_quad(high, q + high, p + high, high, Vector3.UP, colour)
