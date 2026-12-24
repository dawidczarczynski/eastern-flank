class_name RailwayFurnitureMesh
extends RefCounted
## The items of RailwayFurniturePlanner as triangles (TASK-219c): `solid` (boxes with a vertex
## colour, railway_furniture.gdshader) and `lines` (wires and fence strips,
## railway_lines.gdshader). Items are small, a chunk has a few dozen. Pure, any thread.
##
## Both carry CUSTOM0 = (unit vector across the track x, z, metres under the terrain, metres across)
## and CUSTOM1 = (left and right edge of the cutting): in a cutting, which is not carved into the
## terrain, they are drawn through the ground as rail.gdshader draws the track.
##
## `solid`: COLOR linear albedo, alpha PANEL on the panels (they lie on the road ribbon). `lines`:
## UV = (-1 / 1 across a wire, 0) with NORMAL = its direction, COLOR.a 0; or (metres along, metres
## up) of a fence, COLOR.a 1.

const PANEL := 0.5
const STEEL := Color(0.3, 0.32, 0.33)
const DARK := Color(0.03, 0.03, 0.035)
const RUBBER := Color(0.055, 0.055, 0.06, PANEL)
const RAIL := Color(0.42, 0.43, 0.45, PANEL)
const CONCRETE := Color(0.4, 0.39, 0.37)
const PAVING := Color(0.33, 0.32, 0.31)
const EDGE := Color(0.72, 0.7, 0.62)
const WHITE := Color(0.78, 0.78, 0.75)
const RED := Color(0.55, 0.02, 0.02)
const LAMP_GREEN := Color(0.03, 0.5, 0.12)
const LAMP_RED := Color(0.7, 0.03, 0.02)
const GLASS := Color(0.1, 0.13, 0.14)
const BLUE := Color(0.02, 0.06, 0.3)
## Everything on the ground reaches this far into it.
const FOOT_M := 0.6

var _out := {}
var _mpu := 1.0
var _origin := Vector2.ZERO
var _item: RailwayFurniturePlanner.Item


## {"solid", "lines"} arrays of `items` in world units relative to `origin` (metres).
static func build(
	items: Array[RailwayFurniturePlanner.Item], origin: Vector2, mpu: float
) -> Dictionary:
	var made := RailwayFurnitureMesh.new()
	made._origin = origin
	made._mpu = mpu
	for name: String in ["solid", "lines"]:
		made._out[name] = {
			"vertices": PackedVector3Array(),
			"normals": PackedVector3Array(),
			"colours": PackedColorArray(),
			"uv": PackedVector2Array(),
			"custom0": PackedFloat32Array(),
			"custom1": PackedFloat32Array(),
		}
	for item in items:
		made._item = item
		made._append(item)
	return made._out


func _append(item: RailwayFurniturePlanner.Item) -> void:
	match item.kind:
		RailwayFurniturePlanner.Kind.MAST:
			_mast(item.extent)
		RailwayFurniturePlanner.Kind.PORTAL:
			_portal(item.extent)
		RailwayFurniturePlanner.Kind.SIGNAL:
			_signal(item.extent.y)
		RailwayFurniturePlanner.Kind.PANEL:
			_panel(item.extent)
		RailwayFurniturePlanner.Kind.BARRIER:
			_cross_sign(true)
			_barrier(item.extent.x)
		RailwayFurniturePlanner.Kind.CROSS_SIGN:
			_cross_sign(false)
		RailwayFurniturePlanner.Kind.PLATFORM:
			_platform(item)
		RailwayFurniturePlanner.Kind.SHELTER:
			_shelter()
		RailwayFurniturePlanner.Kind.LAMP:
			_box(Vector3(0, 2.2, 0), Vector3(0.1, 4.4, 0.1), STEEL)
			_box(Vector3(0.35, 4.4, 0), Vector3(0.8, 0.1, 0.22), STEEL)
		RailwayFurniturePlanner.Kind.NAME_SIGN:
			for z: float in [-0.9, 0.9]:
				_box(Vector3(0, 1.3, z), Vector3(0.08, 2.6, 0.08), STEEL)
			_box(Vector3(0.05, 2.3, 0), Vector3(0.06, 0.6, 2.2), BLUE)
			_box(Vector3(0.09, 2.3, 0), Vector3(0.03, 0.16, 1.7), WHITE)
		RailwayFurniturePlanner.Kind.LANTERN:
			_box(Vector3(0, 0.2, 0), Vector3(0.12, 0.4 + 2.0 * FOOT_M, 0.12), DARK)
			_box(Vector3(0, 0.62, 0), Vector3(0.3, 0.36, 0.3), DARK)
			for x: float in [-0.16, 0.16]:
				_box(Vector3(x, 0.62, 0), Vector3(0.02, 0.2, 0.2), WHITE)
		RailwayFurniturePlanner.Kind.BOUNDARY:
			_box(Vector3(0, 0.1, 0), Vector3(0.14, 0.8, 0.14), WHITE)
			_box(Vector3(0, 0.52, 0), Vector3(0.145, 0.1, 0.145), RED)
		RailwayFurniturePlanner.Kind.WIRE:
			_wire(item)
		RailwayFurniturePlanner.Kind.FENCE:
			_fence(item)


func _pole(x: float, height: float, wide: float) -> void:
	_box(Vector3(x, (height - FOOT_M) * 0.5, 0), Vector3(wide, height + FOOT_M, wide), STEEL)


## `extent`: distance to the track's centre, height.
func _mast(extent: Vector3) -> void:
	_box(Vector3(0, 0, 0), Vector3(0.6, 0.3 + FOOT_M, 0.6), CONCRETE)
	_pole(0.0, extent.y, 0.24)
	_box(Vector3(extent.x * 0.5, extent.y - 0.55, 0), Vector3(extent.x, 0.07, 0.07), STEEL)
	_beam(Vector3(0, extent.y - 1.7, 0), Vector3(extent.x * 0.9, extent.y - 0.6, 0), 0.06)
	_beam(Vector3(0, extent.y - 1.7, 0), Vector3(extent.x, extent.y - 1.75, 0), 0.05)


## `extent`: half span, height.
func _portal(extent: Vector3) -> void:
	for side: float in [-1.0, 1.0]:
		_box(Vector3(extent.x * side, 0, 0), Vector3(0.6, 0.3 + FOOT_M, 0.6), CONCRETE)
		_pole(extent.x * side, extent.y, 0.28)
	for y: float in [extent.y, extent.y - 0.6]:
		_box(Vector3(0, y, 0), Vector3(2.0 * extent.x, 0.1, 0.25), STEEL)
	var bays := 8
	for i in bays:
		var a := lerpf(-extent.x, extent.x, float(i) / bays)
		var b := lerpf(-extent.x, extent.x, float(i + 1) / bays)
		var up := i % 2 == 0
		_beam(
			Vector3(a, extent.y - (0.6 if up else 0.0), 0),
			Vector3(b, extent.y - (0.0 if up else 0.6), 0),
			0.06
		)


func _signal(height: float) -> void:
	_pole(0.0, height, 0.14)
	_box(Vector3(0.1, height - 0.7, 0), Vector3(0.12, 1.4, 0.55), DARK)
	_box(Vector3(0.18, height - 0.3, 0), Vector3(0.05, 0.22, 0.22), LAMP_GREEN)
	_box(Vector3(0.18, height - 0.85, 0), Vector3(0.05, 0.22, 0.22), LAMP_RED)
	_box(Vector3(0.09, height - 2.1, 0), Vector3(0.04, 0.8, 0.22), WHITE)


## `extent`: half length along the track, distance of each track from the centre, gauge.
func _panel(extent: Vector3) -> void:
	for side: float in [-1.0, 1.0] if extent.y > 0.5 else [0.0]:
		var z := extent.y * side
		var wide := extent.z + 1.8
		_box(Vector3(0, 0.04, z), Vector3(2.0 * extent.x, 0.06, wide), RUBBER)
		for rail: float in [-0.5, 0.5]:
			_box(
				Vector3(0, 0.075, z + (extent.z + 0.07) * rail),
				Vector3(2.0 * extent.x, 0.03, 0.09),
				RAIL
			)


## The barrier stands open; its arm would close over the lane towards the road's middle.
func _barrier(length: float) -> void:
	_box(Vector3(-0.6, 0.4, 0), Vector3(0.45, 0.9 + FOOT_M, 0.45), WHITE)
	var pieces := 5
	for i in pieces:
		var y := 1.0 + (i + 0.5) * length / pieces
		_box(
			Vector3(-0.6, y, 0), Vector3(0.07, length / pieces, 0.14), RED if i % 2 == 0 else WHITE
		)


## St Andrew's cross facing +x, with warning lights where the crossing has barriers.
func _cross_sign(lights: bool) -> void:
	_pole(0.0, 2.9, 0.09)
	for way: float in [-1.0, 1.0]:
		for part: Array in [[0.0, 0.42, WHITE], [0.42, 0.62, RED], [-0.42, 0.0, WHITE]]:
			_plank(way, part[0], part[1], part[2])
		_plank(way, -0.62, -0.42, RED)
	if lights:
		_box(Vector3(0.07, 1.85, 0), Vector3(0.08, 0.36, 0.86), DARK)
		for z: float in [-0.24, 0.24]:
			_box(Vector3(0.13, 1.85, z), Vector3(0.05, 0.2, 0.2), LAMP_RED)


## A piece of a board of the cross from `a` to `b` metres along it.
func _plank(way: float, a: float, b: float, colour: Color) -> void:
	var along := Vector3(0, 0.5, 0.866 * way)
	var wide := Vector3(0, 0.866, -0.5 * way) * 0.08
	var middle := Vector3(0.07 + 0.01 * way, 2.6, 0)
	_quad(
		middle + along * a - wide,
		middle + along * b - wide,
		middle + along * b + wide,
		middle + along * a + wide,
		Vector3.RIGHT,
		colour
	)


## A piece of platform between two sections; `extent`: width, whether it begins / ends there.
func _platform(item: RailwayFurniturePlanner.Item) -> void:
	var run := (item.to - item.at).normalized()
	var to_track := item.dir
	var half := item.extent.x * 0.5
	var deep := Vector3.DOWN * (1.6 + FOOT_M)
	var a := Vector3(item.at.x, item.y, item.at.y)
	var b := Vector3(item.to.x, item.to_y, item.to.y)
	var out := Vector3(to_track.x, 0, to_track.y)
	var way := Vector3(run.x, 0, run.y)
	var edge := out * (half - 0.35)
	_world_quad(a - out * half, b - out * half, b + edge, a + edge, Vector3.UP, PAVING)
	_world_quad(a + edge, b + edge, b + out * half, a + out * half, Vector3.UP, EDGE)
	for side: float in [-1.0, 1.0]:
		var top_a := a + out * half * side
		var top_b := b + out * half * side
		_world_quad(top_a, top_b, top_b + deep, top_a + deep, out * side, CONCRETE)
	for end: Array in [[item.extent.y, a, -way], [item.extent.z, b, way]]:
		if end[0] > 0.0:
			var at: Vector3 = end[1]
			var top := [at - out * half, at + out * half]
			_world_quad(top[0], top[1], top[1] + deep, top[0] + deep, end[2], CONCRETE)


func _shelter() -> void:
	_box(Vector3(0, 1.2, 0), Vector3(0.06, 2.1, 6.0), GLASS)
	for z: float in [-3.0, -1.0, 1.0, 3.0]:
		_box(Vector3(0, 1.25, z), Vector3(0.1, 2.5, 0.1), STEEL)
	_box(Vector3(0.55, 2.55, 0), Vector3(1.6, 0.12, 6.6), STEEL)
	_box(Vector3(0.35, 0.45, 0), Vector3(0.4, 0.08, 4.0), EDGE)


func _wire(item: RailwayFurniturePlanner.Item) -> void:
	var a := Vector3(item.at.x, item.y, item.at.y)
	var b := Vector3(item.to.x, item.to_y, item.to.y)
	var way := (b - a).normalized()
	var colour := Color(DARK, 0.0)
	var corners := [[a, -1.0], [b, -1.0], [b, 1.0], [a, -1.0], [b, 1.0], [a, 1.0]]
	for corner: Array in corners:
		_vertex("lines", corner[0], way, colour, Vector2(corner[1], 0.0))


func _fence(item: RailwayFurniturePlanner.Item) -> void:
	var a := Vector3(item.at.x, item.y, item.at.y)
	var b := Vector3(item.to.x, item.to_y, item.to.y)
	var up := Vector3.UP * item.extent.y
	var from := item.extent.x
	# As long as the line's own piece, so the next piece's posts fit on.
	var to := from + RailwayFurniturePlanner.STEP_M
	var corners := [
		[a, from, 0.0],
		[b, to, 0.0],
		[b + up, to, 1.0],
		[a, from, 0.0],
		[b + up, to, 1.0],
		[a + up, from, 1.0]
	]
	for corner: Array in corners:
		_vertex(
			"lines",
			corner[0],
			Vector3.UP,
			Color(STEEL, 1.0),
			Vector2(corner[1], corner[2] * item.extent.y)
		)


# --- parts ---


## A box of `size` centred at `c` in the item's frame; the underside is left out.
func _box(c: Vector3, size: Vector3, colour: Color) -> void:
	var h := size * 0.5
	_quad(
		c + Vector3(-h.x, h.y, -h.z),
		c + Vector3(h.x, h.y, -h.z),
		c + Vector3(h.x, h.y, h.z),
		c + Vector3(-h.x, h.y, h.z),
		Vector3.UP,
		colour
	)
	for n: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
		var across := Vector3(n.z, 0.0, n.x).abs() * h
		var face := c + n * h
		var up := Vector3.UP * h.y
		_quad(
			face - across - up,
			face + across - up,
			face + across + up,
			face - across + up,
			n,
			colour
		)


## A thin strut from `a` to `b` in the item's x-y plane.
func _beam(a: Vector3, b: Vector3, wide: float) -> void:
	var way := (b - a).normalized()
	var side := Vector3(-way.y, way.x, 0.0) * wide * 0.5
	var deep := Vector3.BACK * wide * 0.5
	_quad(a - side, b - side, b + side, a + side, Vector3.BACK, STEEL)
	_quad(a - deep, b - deep, b + deep, a + deep, Vector3(-way.y, way.x, 0.0), STEEL)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, colour: Color) -> void:
	_world_quad(_place(a), _place(b), _place(c), _place(d), _turn(normal), colour)


## `v` of the item's frame (x = dir, y up, z right of it) in metres of the map.
func _place(v: Vector3) -> Vector3:
	return Vector3(_item.at.x, _item.y, _item.at.y) + _turn(v)


func _turn(v: Vector3) -> Vector3:
	var d := _item.dir
	return Vector3(d.x * v.x - d.y * v.z, v.y, d.y * v.x + d.x * v.z)


## Two triangles, both sides drawn (the shader turns the normal).
func _world_quad(
	a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, colour: Color
) -> void:
	for v: Vector3 in [a, b, c, a, c, d]:
		_vertex("solid", v, normal, colour, Vector2.ZERO)


func _vertex(part: String, v: Vector3, normal: Vector3, colour: Color, uv: Vector2) -> void:
	var out: Dictionary = _out[part]
	out["vertices"].append(Vector3(v.x - _origin.x, v.y, v.z - _origin.y) / _mpu)
	out["normals"].append(normal)
	out["colours"].append(colour)
	out["uv"].append(uv)
	var below := 0.0
	var across := 0.0
	if _item.cut.y < RailwayFurniturePlanner.NO_CUT:
		below = maxf(_item.terrain - v.y, 0.0)
		across = _item.across + (Vector2(v.x, v.z) - _item.at).dot(_item.right)
	for value: float in [_item.right.x, _item.right.y, below, across]:
		out["custom0"].append(value)
	for value: float in [_item.cut.x, _item.cut.y]:
		out["custom1"].append(value)
