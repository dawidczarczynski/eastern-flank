class_name TownFenceMeshes
extends RoadFurnitureMeshes
## The meshes of TownFenceField (TASK-274f), simple boxes and tubes. `panel` is every fence and
## wall: a unit shape whose parts town_fence.gdshaderinc sizes by the style (UV.x: 0 panel, 1 / 2
## posts, 3 cap). `supply` holds the pipes, poles and transformer stations in metres (UV.x:
## TownFences.Supply; UV.y: the share of the stretch's step that lies between the vertex and the
## item's middle). Local frame: +X along the line, +Y up, +Z to its right.

const SUPPLY := TownFences.Supply
const SIDES := 6
const LAGGING := Color(0.42, 0.43, 0.43)
const POLE_GREY := Color(0.42, 0.41, 0.38)
const TIMBER := Color(0.13, 0.09, 0.06)
const INSULATOR := Color(0.32, 0.2, 0.14)
const PLASTER := Color(0.55, 0.51, 0.42)
const TOWER_BRICK := Color(0.33, 0.15, 0.1)
const TOWER_ROOF := Color(0.26, 0.09, 0.06)
const DOOR := Color(0.1, 0.17, 0.13)
const CONCRETE_DARK := Color(0.36, 0.35, 0.32)
const STEEL_DARK := Color(0.14, 0.15, 0.15)
const FOOT := 0.5


## The panel; `solid`: a box with a cap, else a sheet seen from both sides.
static func panel(solid: bool) -> ArrayMesh:
	var b := TownFenceMeshes.new()
	if solid:
		b._box(Vector3(0, 0.5, 0), Vector3.ONE, Color.WHITE)
		b._variant = 3
		b._box(Vector3(0, 0.5, 0), Vector3.ONE, Color.WHITE)
	else:
		for way: float in [1.0, -1.0]:
			b._quad(
				Vector3(-0.5 * way, 0, 0),
				Vector3(0.5 * way, 0, 0),
				Vector3(0.5 * way, 1, 0),
				Vector3(-0.5 * way, 1, 0),
				Vector3(0, 0, way),
				Color.WHITE
			)
	for post in [1, 2]:
		b._variant = post
		b._box(Vector3(0, 0.5, 0), Vector3.ONE, Color.WHITE)
	return b._indexed()


static func supply(rules: TownFenceRules) -> ArrayMesh:
	var b := TownFenceMeshes.new()
	b._variant = SUPPLY.PIPE
	b._pipes(rules)
	b._variant = SUPPLY.PORTAL
	b._portal(rules)
	b._variant = SUPPLY.PIPE_END
	b._pipe_end(rules)
	b._variant = SUPPLY.POLE_CONCRETE
	b._pole(rules, POLE_GREY, 0.3, 0.2)
	b._variant = SUPPLY.POLE_WOOD
	b._pole(rules, TIMBER, 0.26, 0.18)
	b._variant = SUPPLY.KIOSK
	b._kiosk(rules.kiosk_size_m)
	b._variant = SUPPLY.TOWER
	b._tower(rules.tower_size_m)
	return b._indexed()


## The mesh with every quad's shared corners once: these vertex stages are dear (a search in the
## stretch texture per vertex). `_quad` appends a, c, b, a, d, c.
func _indexed() -> ArrayMesh:
	var kept := PackedInt32Array()
	var indices := PackedInt32Array()
	for first in range(0, _vertices.size(), 6):
		var base := kept.size()
		kept.append_array([first, first + 1, first + 2, first + 4])
		indices.append_array([base, base + 1, base + 2, base, base + 3, base + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var uvs := PackedVector2Array()
	for i in kept:
		vertices.append(_vertices[i])
		normals.append(_normals[i])
		colours.append(_colours[i])
		uvs.append(_uvs[i])
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## The vertices added since `from` move with the share `share` of the step.
func _stretch(from: int, share: float) -> void:
	for i in range(from, _uvs.size()):
		_uvs[i].y = share


func _pipes(rules: TownFenceRules) -> void:
	var y := rules.pipe_height_m + rules.pipe_diameter_m * 0.5
	for way: float in [-1.0, 1.0]:
		var z := rules.pipe_spread_m * way
		_tube(Vector3(0, y, z), Vector3(0, y, z), rules.pipe_diameter_m, LAGGING, -0.5, 0.5)
	# A support under each joint: the first of every item, so none is doubled.
	var from := _uvs.size()
	var wide := rules.pipe_spread_m * 2.0 + rules.pipe_diameter_m
	var high := rules.pipe_height_m
	_box(Vector3(0, high - 0.08, 0), Vector3(0.2, 0.16, wide), CONCRETE_DARK)
	for way: float in [-1.0, 1.0]:
		_box(
			Vector3(0, (high - FOOT) * 0.5, rules.pipe_spread_m * way),
			Vector3(0.24, high + FOOT, 0.26),
			CONCRETE_DARK
		)
	_stretch(from, -0.5)


## Up, across and down again, on a frame at each end.
func _portal(rules: TownFenceRules) -> void:
	var low := rules.pipe_height_m + rules.pipe_diameter_m * 0.5
	var high := rules.portal_height_m + rules.pipe_diameter_m * 0.5
	for way: float in [-1.0, 1.0]:
		var z := rules.pipe_spread_m * way
		for end: float in [-0.5, 0.5]:
			_tube(
				Vector3(0, low - rules.pipe_diameter_m * 0.5, z),
				Vector3(0, high + rules.pipe_diameter_m * 0.5, z),
				rules.pipe_diameter_m,
				LAGGING,
				end,
				end
			)
		_tube(Vector3(0, high, z), Vector3(0, high, z), rules.pipe_diameter_m, LAGGING, -0.5, 0.5)
	for end: float in [-0.5, 0.5]:
		var from := _uvs.size()
		var x := -signf(end) * rules.portal_frame_m.x
		for way: float in [-1.0, 1.0]:
			var z := (rules.pipe_spread_m + rules.portal_frame_m.y) * way
			_box(
				Vector3(x, (rules.portal_height_m - FOOT) * 0.5, z),
				Vector3(0.14, rules.portal_height_m + FOOT, 0.14),
				STEEL_DARK
			)
		_box(
			Vector3(x, rules.portal_height_m - 0.08, 0),
			Vector3(0.14, 0.16, (rules.pipe_spread_m + rules.portal_frame_m.y) * 2.0 + 0.14),
			STEEL_DARK
		)
		_stretch(from, end)


## The pipes go on over the last support, bend and go down into a concrete chamber with two lids.
func _pipe_end(rules: TownFenceRules) -> void:
	var y := rules.pipe_height_m + rules.pipe_diameter_m * 0.5
	var size := rules.pipe_chamber_m
	var middle := size.x * 0.5
	var bend := rules.pipe_diameter_m * 0.5
	for way: float in [-1.0, 1.0]:
		var z := rules.pipe_spread_m * way
		var points: Array[Vector3] = [
			Vector3(-0.05, y, z),
			Vector3(middle - bend, y, z),
			Vector3(middle - bend * 0.3, y - bend * 0.3, z),
			Vector3(middle, y - bend, z),
			Vector3(middle, size.z * 0.5, z)
		]
		for k in points.size() - 1:
			_tube(points[k], points[k + 1], rules.pipe_diameter_m, LAGGING, 0.0, 0.0)
	_box(
		Vector3(middle, (size.z - FOOT) * 0.5, 0),
		Vector3(size.x, size.z + FOOT, size.y),
		CONCRETE_DARK
	)
	for way: float in [-1.0, 1.0]:
		var wide := rules.pipe_diameter_m + 0.16
		_box(
			Vector3(middle, size.z + 0.03, rules.pipe_spread_m * way),
			Vector3(wide, 0.06, wide),
			STEEL_DARK
		)


## Pole with its cross arm and the insulators of its wires.
func _pole(rules: TownFenceRules, colour: Color, foot: float, top: float) -> void:
	var from := _vertices.size()
	_box(
		Vector3(0, (rules.pole_height_m - FOOT) * 0.5, 0),
		Vector3(foot, rules.pole_height_m + FOOT, foot),
		colour
	)
	for i in range(from, _vertices.size()):
		if _vertices[i].y > 0.0:
			_vertices[i] *= Vector3(top / foot, 1.0, top / foot)
	var wide := 0.0
	for across in rules.wire_across_m:
		wide = maxf(wide, absf(across))
	_box(Vector3(0, rules.wire_height_m - 0.22, 0), Vector3(0.1, 0.1, wide * 2.0 + 0.2), colour)
	for across in rules.wire_across_m:
		_box(Vector3(0, rules.wire_height_m - 0.08, across), Vector3(0.08, 0.18, 0.08), INSULATOR)


func _kiosk(size: Vector3) -> void:
	_box(Vector3(0, (size.z - FOOT) * 0.5, 0), Vector3(size.x, size.z + FOOT, size.y), PLASTER)
	_box(Vector3(0, size.z + 0.07, 0), Vector3(size.x + 0.3, 0.14, size.y + 0.3), STEEL_DARK)
	for x: float in [-size.x * 0.24, size.x * 0.24]:
		for way: float in [-1.0, 1.0]:
			_box(
				Vector3(x, size.z * 0.45, way * size.y * 0.5),
				Vector3(size.x * 0.4, size.z * 0.8, 0.05),
				DOOR
			)


## The brick tower of a village station: a tall box, a tiled roof with two gables' ridge, a door.
func _tower(size: Vector3) -> void:
	var half := Vector2(size.x, size.y) * 0.5
	_box(Vector3(0, (size.z - FOOT) * 0.5, 0), Vector3(size.x, size.z + FOOT, size.y), TOWER_BRICK)
	_box(Vector3(0, size.z - 0.5, 0), Vector3(size.x + 0.16, 0.18, size.y + 0.16), PLASTER)
	_box(Vector3(0, 1.0, -half.y), Vector3(1.0, 2.0, 0.06), DOOR)
	for way: float in [-1.0, 1.0]:
		_box(Vector3(0, size.z - 1.3, way * half.y), Vector3(0.8, 0.5, 0.06), STEEL_DARK)
	var eave := half + Vector2(0.25, 0.25)
	var top := size.z + size.x * 0.42
	var ridge := [Vector3(0, top, -eave.y), Vector3(0, top, eave.y)]
	for way: float in [-1.0, 1.0]:
		var a := Vector3(eave.x * way, size.z, eave.y * way)
		var b := Vector3(eave.x * way, size.z, -eave.y * way)
		var up: Vector3 = ridge[0] if way > 0.0 else ridge[1]
		var on: Vector3 = ridge[1] if way > 0.0 else ridge[0]
		var normal := Vector3(size.x * 0.42 * way, eave.x, 0).normalized()
		_quad(a, b, up, on, normal, TOWER_ROOF)
		# The gable: a triangle as a flat quad.
		var end := Vector3(0, 0, way)
		var left := Vector3(-eave.x * way, size.z, eave.y * way)
		var right := Vector3(eave.x * way, size.z, eave.y * way)
		var tip := Vector3(0, top, eave.y * way)
		_quad(left, right, tip, tip, end, TOWER_BRICK)


## A tube from `a` to `b` of `wide` metres, open at its ends; each end moves with its share of the
## step.
func _tube(
	a: Vector3, b: Vector3, wide: float, colour: Color, share_a: float, share_b: float
) -> void:
	var way := (b - a).normalized() if a.distance_to(b) > 0.001 else Vector3.RIGHT
	var u := way.cross(Vector3.BACK).normalized()
	var v := way.cross(u)
	for k in SIDES:
		var from := TAU * k / SIDES
		var to := TAU * (k + 1) / SIDES
		var p := (u * cos(from) + v * sin(from)) * wide * 0.5
		var q := (u * cos(to) + v * sin(to)) * wide * 0.5
		var first := _uvs.size()
		_quad(a + p, a + q, b + q, b + p, (p + q).normalized(), colour)
		# _quad's order: a, c, b, a, d, c.
		for i: int in [0, 2, 3]:
			_uvs[first + i].y = share_a
		for i: int in [1, 4, 5]:
			_uvs[first + i].y = share_b
		_normals[first] = p.normalized()
		_normals[first + 3] = p.normalized()
		_normals[first + 2] = q.normalized()
		_normals[first + 1] = q.normalized()
		_normals[first + 5] = q.normalized()
		_normals[first + 4] = p.normalized()
