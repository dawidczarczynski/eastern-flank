class_name TownPlaceMeshes
extends RefCounted
## The models of the town places (TASK-274c), simple boxes in metres: no CC0 set with matching
## graves, allotment sheds and playground pieces was at hand, and they are seen from 30 m and more.
## Local frame: +Y up, +X along the row (graves, hedges, sheds); every part reaches below the
## ground, so a slope opens no gap. Vertex colour rgb linear, a the role (ROLE_* / 4, what
## town_prop.gdshader tints); UV2.x the Prop the vertex belongs to, -1 any.

## Blades of a lawn tuft (battle look).
const BLADES := 16
const ROLE_PLAIN := 0
const ROLE_STONE := 1
const ROLE_SHED := 2
const ROLE_LEAF := 3
const LISTS := TownPlacesField.List
const PROPS := TownPlaces.Prop
const ROOT_M := 0.25
const STONE := Color(0.55, 0.54, 0.52)
const SLAB := Color(0.45, 0.44, 0.43)
const WOOD := Color(0.42, 0.3, 0.19)
const FELT := Color(0.2, 0.19, 0.19)
const STEEL := Color(0.5, 0.52, 0.54)
const WHITE := Color(0.86, 0.86, 0.84)
const RED := Color(0.7, 0.13, 0.1)
const YELLOW := Color(0.85, 0.64, 0.1)
const BLUE := Color(0.12, 0.3, 0.58)
const SAND := Color(0.74, 0.65, 0.46)
## What a planted bed looks like from where its flowers are no longer drawn.
const PLANTED := Color(0.36, 0.3, 0.16)
const CONCRETE := Color(0.6, 0.59, 0.56)
const LEAF := Color(0.16, 0.24, 0.1)

var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colours := PackedColorArray()
var _tags := PackedVector2Array()
var _tag := -1.0


static func mesh_of(list: int, rules: TownGreenRules) -> ArrayMesh:
	var b := TownPlaceMeshes.new()
	match list:
		LISTS.STONE:
			b._grave()
			b._box(Vector3(0, 0.45, 0), Vector3(0.74, 1.0, 0.14), STONE, ROLE_STONE)
		LISTS.CROSS:
			b._grave()
			b._box(Vector3(0, 0.6, 0), Vector3(0.14, 1.3, 0.12), STONE, ROLE_STONE)
			b._box(Vector3(0, 0.88, 0), Vector3(0.62, 0.14, 0.12), STONE, ROLE_STONE)
		LISTS.STONE_LITE:
			b._box(Vector3(0, 0.45, 0), Vector3(0.7, 1.0, 0.14), STONE, ROLE_STONE)
			b._top(Vector3(0, 0.16, 1.05), Vector2(0.84, 1.8), SLAB, ROLE_STONE)
		LISTS.HEDGE:
			b._hedge()
		LISTS.SHED:
			b._shed()
		LISTS.PROP:
			for prop in PROPS.COUNT:
				b._tag = prop
				b._prop(prop, rules)
		LISTS.LAWN:
			return _blades()
		_:
			return _cross_card()
	return b._commit()


func _commit() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colours
	arrays[Mesh.ARRAY_TEX_UV2] = _tags
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Short grass: BLADES single blades (a triangle each) spread over about 1 x 1 m, each leaning its
## own way – no cards, whose crossing shows from above. UV.y 1 at the root, 0 at the tip.
static func _blades() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 317
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	for k in BLADES:
		# Golden angle: even over the disk, no rows.
		var far := 0.62 * sqrt((k + 0.5) / BLADES)
		var root := Vector3(cos(k * 2.39996), 0.0, sin(k * 2.39996)) * far
		var turn := rng.randf() * TAU
		var side := Vector3(cos(turn), 0.0, sin(turn)) * lerpf(0.014, 0.024, rng.randf())
		var lean := rng.randf() * TAU
		var tip := Vector3(cos(lean), 0.0, sin(lean)) * lerpf(0.03, 0.16, rng.randf())
		tip.y = lerpf(0.55, 1.0, rng.randf())
		points.append_array([root - side, root + side, root + tip])
		uvs.append_array([Vector2(0, 1), Vector2(1, 1), Vector2(0.5, 0)])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Two crossed upright cards of 1 x 1 m.
static func _cross_card() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	for across: Vector3 in [Vector3.RIGHT, Vector3.BACK]:
		for corner: Vector2 in [
			Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)
		]:
			points.append(across * (corner.x - 0.5) + Vector3.UP * (corner.y * 1.04 - 0.04))
			uvs.append(Vector2(corner.x, 1.0 - corner.y))
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _quad(corners: Array[Vector3], normal: Vector3, colour: Color, role: int) -> void:
	var tint := colour.srgb_to_linear()
	tint.a = role / 4.0
	# Clockwise seen from the front (Godot).
	var turned := (corners[1] - corners[0]).cross(corners[2] - corners[0]).dot(normal) > 0.0
	for k: int in [0, 2, 1, 0, 3, 2] if turned else [0, 1, 2, 0, 2, 3]:
		_vertices.append(corners[k])
		_normals.append(normal)
		_colours.append(tint)
		_tags.append(Vector2(_tag, 0.0))


## A box of `size` round `c` without its underside, turned by `turn`.
func _box(
	c: Vector3, size: Vector3, colour: Color, role := ROLE_PLAIN, turn := Basis.IDENTITY
) -> void:
	var h := size * 0.5
	for axis in 3:
		for way: float in [-1.0, 1.0]:
			if axis == 1 and way < 0.0:
				continue
			var n := Vector3.ZERO
			n[axis] = way
			var s := Vector3.ZERO
			var t := Vector3.ZERO
			s[(axis + 1) % 3] = h[(axis + 1) % 3]
			t[(axis + 2) % 3] = h[(axis + 2) % 3]
			var mid := n * h[axis]
			var corners: Array[Vector3] = [mid - s - t, mid + s - t, mid + s + t, mid - s + t]
			for k in 4:
				corners[k] = c + turn * corners[k]
			_quad(corners, turn * n, colour, role)


## A thin bar from `a` to `b`.
func _bar(a: Vector3, b: Vector3, thick: float, colour: Color) -> void:
	var along := (b - a).normalized()
	var side := along.cross(Vector3.RIGHT if absf(along.x) < 0.9 else Vector3.UP).normalized()
	_box(
		(a + b) * 0.5,
		Vector3(thick, a.distance_to(b), thick),
		colour,
		ROLE_PLAIN,
		Basis(side, along, side.cross(along))
	)


func _top(c: Vector3, size: Vector2, colour: Color, role := ROLE_PLAIN) -> void:
	var x := Vector3(size.x * 0.5, 0, 0)
	var z := Vector3(0, 0, size.y * 0.5)
	_quad([c - x - z, c + x - z, c + x + z, c - x + z], Vector3.UP, colour, role)


## The slab with a lamp and flowers on it, in front (+Z) of the stone at the origin.
func _grave() -> void:
	_box(Vector3(0, -0.02, 1.05), Vector3(0.86, 0.36, 1.85), SLAB, ROLE_STONE)
	_box(Vector3(0.18, 0.25, 0.45), Vector3(0.1, 0.2, 0.1), RED)
	_box(Vector3(-0.14, 0.24, 0.42), Vector3(0.26, 0.18, 0.2), YELLOW)


## One metre of clipped hedge (scaled to the piece's step, the hedge's height and width).
func _hedge() -> void:
	var profile: Array[Vector2] = [
		Vector2(-0.5, -0.2),
		Vector2(-0.5, 0.86),
		Vector2(-0.38, 1),
		Vector2(0.38, 1),
		Vector2(0.5, 0.86),
		Vector2(0.5, -0.2)
	]
	# A little longer than its slot, so a bend shows no gap.
	var x := Vector3(0.52, 0, 0)
	for k in profile.size() - 1:
		var a := Vector3(0, profile[k].y, profile[k].x)
		var b := Vector3(0, profile[k + 1].y, profile[k + 1].x)
		var n := Vector3(0, b.z - a.z, a.y - b.y).normalized()
		_quad([a - x, a + x, b + x, b - x], n, LEAF, ROLE_LEAF)
	for way: float in [-1.0, 1.0]:
		var end := x * way
		_quad(
			[
				Vector3(0, -0.2, -0.5) + end,
				Vector3(0, 0.86, -0.5) + end,
				Vector3(0, 0.86, 0.5) + end,
				Vector3(0, -0.2, 0.5) + end
			],
			Vector3(way, 0, 0),
			LEAF,
			ROLE_LEAF
		)
		_quad(
			[
				Vector3(0, 0.86, -0.5) + end,
				Vector3(0, 1, -0.38) + end,
				Vector3(0, 1, 0.38) + end,
				Vector3(0, 0.86, 0.5) + end
			],
			Vector3(way, 0, 0),
			LEAF,
			ROLE_LEAF
		)


func _shed() -> void:
	var half := Vector3(1.45, 2.05, 1.15)
	_box(
		Vector3(0, (half.y - ROOT_M) * 0.5, 0),
		Vector3(half.x * 2, half.y + ROOT_M, half.z * 2),
		WOOD,
		ROLE_SHED
	)
	var ridge := half.y + 0.55
	var eaves := half.y - 0.08
	var out := half.z + 0.22
	var x := Vector3(half.x + 0.18, 0, 0)
	for way: float in [-1.0, 1.0]:
		var low := Vector3(0, eaves, out * way)
		var high := Vector3(0, ridge, 0)
		_quad(
			[low - x, low + x, high + x, high - x],
			Vector3(0, out, 0.63 * way).normalized(),
			FELT,
			0
		)
		# The gable; its fourth corner lies on the edge.
		var at := Vector3(half.x * way, 0, 0)
		var a := at + Vector3(0, half.y, -half.z)
		var b := at + Vector3(0, half.y, half.z)
		var top := at + Vector3(0, ridge - 0.04, 0)
		_quad([a, top, b, (a + b) * 0.5], Vector3(way, 0, 0), WOOD, ROLE_SHED)
	_box(Vector3(0.45, 0.92, half.z), Vector3(0.8, 1.84, 0.06), WOOD * 0.7)
	_box(Vector3(-0.65, 1.3, half.z), Vector3(0.6, 0.5, 0.05), Color(0.16, 0.2, 0.23))


func _posts(half: Vector2, height: float, thick: float, colour: Color) -> void:
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			_box(
				Vector3(half.x * x, (height - ROOT_M) * 0.5, half.y * z),
				Vector3(thick, height + ROOT_M, thick),
				colour
			)


func _prop(prop: int, rules: TownGreenRules) -> void:
	match prop:
		PROPS.SLIDE:
			_posts(Vector2(0.55, 0.55), 2.5, 0.1, WOOD)
			_box(Vector3(0, 1.4, 0), Vector3(1.3, 0.1, 1.3), WOOD)
			_box(Vector3(0, 2.55, 0), Vector3(1.5, 0.1, 1.5), RED)
			var turn := Basis(Vector3.BACK, -0.58)
			_box(Vector3(1.75, 0.78, 0), Vector3(2.5, 0.06, 0.5), STEEL, ROLE_PLAIN, turn)
			for z: float in [-0.27, 0.27]:
				_box(Vector3(1.75, 0.86, z), Vector3(2.5, 0.2, 0.05), YELLOW, ROLE_PLAIN, turn)
				_bar(Vector3(-1.2, -0.1, z), Vector3(-0.6, 1.5, z), 0.06, STEEL)
			for k in 4:
				var y := 0.3 + k * 0.32
				_bar(
					Vector3(-1.05 + y * 0.375, y, -0.27),
					Vector3(-1.05 + y * 0.375, y, 0.27),
					0.05,
					STEEL
				)
		PROPS.SWING:
			for x: float in [-1.7, 1.7]:
				for z: float in [-0.9, 0.9]:
					_bar(Vector3(x, -0.2, z), Vector3(x, 2.3, 0), 0.09, BLUE)
			_bar(Vector3(-1.8, 2.3, 0), Vector3(1.8, 2.3, 0), 0.1, BLUE)
			for x: float in [-0.8, 0.8]:
				_box(Vector3(x, 0.5, 0), Vector3(0.45, 0.05, 0.2), FELT)
				for side: float in [-0.2, 0.2]:
					_bar(Vector3(x + side, 0.5, 0), Vector3(x + side, 2.3, 0), 0.025, STEEL)
		PROPS.SANDBOX:
			_top(Vector3(0, 0.14, 0), Vector2(2.8, 2.8), SAND)
			for way: float in [-1.4, 1.4]:
				_box(Vector3(way, 0.03, 0), Vector3(0.2, 0.5, 3.0), WOOD)
				_box(Vector3(0, 0.03, way), Vector3(3.0, 0.5, 0.2), WOOD)
		PROPS.CLIMBER:
			_posts(Vector2(0.9, 0.9), 2.2, 0.08, RED)
			for y: float in [0.6, 1.15, 1.7, 2.2]:
				for way: float in [-0.9, 0.9]:
					_bar(Vector3(-0.9, y, way), Vector3(0.9, y, way), 0.05, YELLOW)
					_bar(Vector3(way, y, -0.9), Vector3(way, y, 0.9), 0.05, YELLOW)
			_bar(Vector3(0, 2.2, -0.9), Vector3(0, 2.2, 0.9), 0.05, YELLOW)
		PROPS.SEESAW:
			_box(Vector3(0, 0.15, 0), Vector3(0.3, 0.7, 0.3), STEEL)
			var tilt := Basis(Vector3.BACK, 0.13)
			_box(Vector3(0, 0.55, 0), Vector3(3.0, 0.08, 0.24), YELLOW, ROLE_PLAIN, tilt)
			for x: float in [-1.15, 1.15]:
				_box(tilt * Vector3(x, 0.2, 0) + Vector3(0, 0.55, 0), Vector3(0.05, 0.36, 0.3), RED)
		PROPS.GOAL:
			_goal(3.0, 2.0)
		PROPS.GOAL_BIG:
			_goal(7.32, 2.44)
		PROPS.PLANTER:
			var size := rules.planter_size_m
			var tall := size.z
			_box(
				Vector3(0, (tall - ROOT_M) * 0.5, 0),
				Vector3(size.x, tall + ROOT_M, size.y),
				CONCRETE
			)
			_top(
				Vector3(0, tall + 0.01, 0), Vector2(size.x - 0.2, size.y - 0.2), PLANTED, ROLE_LEAF
			)
		PROPS.BED:
			var size := rules.bed_size_m
			_top(Vector3(0, 0.1, 0), size - Vector2.ONE * 0.1, PLANTED, ROLE_LEAF)
			for way: float in [-0.5, 0.5]:
				_box(Vector3(size.x * way, -0.05, 0), Vector3(0.1, 0.4, size.y + 0.1), CONCRETE)
				_box(Vector3(0, -0.05, size.y * way), Vector3(size.x + 0.1, 0.4, 0.1), CONCRETE)


## Posts and bar on the goal line, the frame of the net on the -X side.
func _goal(width: float, height: float) -> void:
	var z := width * 0.5
	for side: float in [-z, z]:
		_bar(Vector3(0, -0.2, side), Vector3(0, height, side), 0.12, WHITE)
		_bar(Vector3(-0.9, 0, side), Vector3(0, height, side), 0.05, STEEL)
		_bar(Vector3(-0.9, 0.03, side), Vector3(0, 0.03, side), 0.05, STEEL)
	_bar(Vector3(0, height, -z - 0.06), Vector3(0, height, z + 0.06), 0.12, WHITE)
	_bar(Vector3(-0.9, 0.03, -z), Vector3(-0.9, 0.03, z), 0.05, STEEL)
