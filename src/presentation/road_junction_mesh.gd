class_name RoadJunctionMesh
extends RefCounted
## The parts of one junction site (RoadJunctionSites, TASK-218b) as vertex-coloured triangles in
## metres: a roundabout is a ring of asphalt, a grassy island with a curb and yield signs on the
## arms; a signalised crossing is a pole with a signal head on each arm. A site costs a few hundred
## triangles and a chunk has a handful, so this is one mesh per chunk (RoadJunctionProps), not a
## GPU layer: the repeated work (guardrails, signs along the road) stays in the furniture layer.
## Pure, thread-safe: `build` returns arrays ({vertices, normals, colours, signs, poles}).

const SEGMENTS := 28
## Linear albedo; the alpha is the part's level for junction_props.gdshader (1 stands up, RING and
## ISLAND are pulled over the road ribbons).
const RING_A := 0.5
const ISLAND_A := 0.25
const ASPHALT := Color(0.12, 0.12, 0.13, RING_A)
const GRASS := Color(0.1, 0.17, 0.06, ISLAND_A)
const CURB := Color(0.45, 0.44, 0.42, ISLAND_A)
const STEEL := Color(0.2, 0.21, 0.22)
const DARK := Color(0.04, 0.04, 0.045)
const SIGN_RED := Color(0.55, 0.02, 0.02)
const SIGN_WHITE := Color(0.8, 0.8, 0.76)
const LAMP_RED := Color(0.9, 0.04, 0.03)
const LAMP_AMBER := Color(0.3, 0.15, 0.01)
const LAMP_GREEN := Color(0.02, 0.12, 0.04)
## Thickness of a pole and of the curb ring, metres.
const POLE_M := 0.14
const CURB_M := 0.4
const PLATE_M := 0.9
const HEAD_SIZE := Vector3(0.4, 1.1, 0.35)

var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colours := PackedColorArray()
var _signs := 0
var _poles := 0


## The parts of `site` for junction row `row`; `ground` = Callable(Vector2 metres) -> height (m).
static func build(site: Dictionary, row: JunctionRule, ground: Callable) -> Dictionary:
	var mesh := RoadJunctionMesh.new()
	var at: Vector2 = site["position"]
	match row.type:
		JunctionRule.Type.ROUNDABOUT:
			mesh._roundabout(at, site["arms"], row, ground)
		JunctionRule.Type.SIGNAL:
			mesh._signals(at, site["arms"], row, ground)
	return {
		"vertices": mesh._vertices,
		"normals": mesh._normals,
		"colours": mesh._colours,
		"signs": mesh._signs,
		"poles": mesh._poles,
	}


func _roundabout(at: Vector2, arms: Array, row: JunctionRule, ground: Callable) -> void:
	var inner := row.island_radius_m
	var outer := inner + row.ring_width_m
	var top := float(ground.call(at))
	for i in SEGMENTS:
		top = maxf(top, float(ground.call(at + _circle(i) * inner)))
	top += row.island_lift_m
	for i in SEGMENTS:
		var j := (i + 1) % SEGMENTS
		var a := _circle(i)
		var b := _circle(j)
		var ring_a := row.ring_lift_m
		# The ring (asphalt), draped on the ground.
		_quad(
			_p(at, a * inner, ground, ring_a),
			_p(at, a * outer, ground, ring_a),
			_p(at, b * outer, ground, ring_a),
			_p(at, b * inner, ground, ring_a),
			ASPHALT
		)
		# The island: curb wall, curb top, grass top.
		var foot_a := _p(at, a * inner, ground, ring_a)
		var foot_b := _p(at, b * inner, ground, ring_a)
		_quad(
			foot_a,
			Vector3(foot_a.x, top, foot_a.z),
			Vector3(foot_b.x, top, foot_b.z),
			foot_b,
			CURB,
			Vector3(a.x + b.x, 0, a.y + b.y)
		)
		var curb_in := inner - CURB_M
		_quad(
			Vector3(at.x + a.x * inner, top, at.y + a.y * inner),
			Vector3(at.x + a.x * curb_in, top, at.y + a.y * curb_in),
			Vector3(at.x + b.x * curb_in, top, at.y + b.y * curb_in),
			Vector3(at.x + b.x * inner, top, at.y + b.y * inner),
			CURB
		)
		_tri(
			Vector3(at.x, top, at.y),
			Vector3(at.x + b.x * curb_in, top, at.y + b.y * curb_in),
			Vector3(at.x + a.x * curb_in, top, at.y + a.y * curb_in),
			GRASS
		)
	var arm_list := arms.filter(func(arm: Dictionary) -> bool: return arm["class"] <= row.max_class)
	for k in mini(row.sign_count, arm_list.size()):
		var arm: Dictionary = arm_list[k]
		var dir: Vector2 = arm["dir"]
		var along := outer + row.arm_offset_m
		var edge := float(arm["half_m"]) + row.side_offset_m
		var base := at + dir * along + _right_of_approach(dir) * edge
		_yield_sign(base, dir, row.pole_height_m, ground)


func _signals(at: Vector2, arms: Array, row: JunctionRule, ground: Callable) -> void:
	for arm: Dictionary in arms:
		if arm["class"] > row.max_class:
			continue
		var dir: Vector2 = arm["dir"]
		var edge := float(arm["half_m"]) + float(arm["verge_m"]) * 0.5 + row.side_offset_m
		var base := at + dir * row.signal_distance_m + _right_of_approach(dir) * edge
		_signal_pole(base, dir, row.pole_height_m, ground)


## The side of an arm (unit, away from the node) on the right of a driver coming to the node.
static func _right_of_approach(dir: Vector2) -> Vector2:
	return Vector2(dir.y, -dir.x)


static func _circle(i: int) -> Vector2:
	var a := TAU * float(i) / SEGMENTS
	return Vector2(cos(a), sin(a))


static func _p(at: Vector2, offset: Vector2, ground: Callable, lift: float) -> Vector3:
	var p := at + offset
	return Vector3(p.x, float(ground.call(p)) + lift, p.y)


## A pole with a down-pointing yield triangle facing the traffic that comes along `dir` (towards
## the node, so the plate faces `dir`).
func _yield_sign(base: Vector2, dir: Vector2, height: float, ground: Callable) -> void:
	var y := float(ground.call(base))
	var foot := Vector3(base.x, y, base.y)
	_box(
		foot + Vector3(0, height * 0.5, 0), Vector3(POLE_M, height, POLE_M), Vector3.UP, dir, STEEL
	)
	var f := Vector3(dir.x, 0, dir.y)
	var r := Vector3(-dir.y, 0, dir.x)
	var c := foot + Vector3(0, height, 0) + f * (POLE_M * 0.5 + 0.02)
	var half := PLATE_M * 0.5
	var tip := c + Vector3(0, -half * 0.8, 0)
	_tri(
		c + r * half + Vector3(0, half * 0.7, 0),
		c - r * half + Vector3(0, half * 0.7, 0),
		tip,
		SIGN_RED,
		f
	)
	var c2 := c + f * 0.01
	var inner := half * 0.62
	_tri(
		c2 + r * inner + Vector3(0, half * 0.55, 0),
		c2 - r * inner + Vector3(0, half * 0.55, 0),
		c2 + Vector3(0, -half * 0.38, 0),
		SIGN_WHITE,
		f
	)
	_signs += 1


## A pole with a signal head (red lit, amber and green dim) facing `dir`.
func _signal_pole(base: Vector2, dir: Vector2, height: float, ground: Callable) -> void:
	var y := float(ground.call(base))
	var foot := Vector3(base.x, y, base.y)
	_box(
		foot + Vector3(0, height * 0.5, 0), Vector3(POLE_M, height, POLE_M), Vector3.UP, dir, STEEL
	)
	var f := Vector3(dir.x, 0, dir.y)
	var head := (
		foot + Vector3(0, height - HEAD_SIZE.y * 0.5, 0) + f * (HEAD_SIZE.z * 0.5 + POLE_M * 0.5)
	)
	_box(head, HEAD_SIZE, Vector3.UP, dir, DARK)
	var lamp := HEAD_SIZE.x * 0.55
	var colours := [LAMP_RED, LAMP_AMBER, LAMP_GREEN]
	for k in 3:
		var centre := (
			head + f * (HEAD_SIZE.z * 0.5 + 0.01) + Vector3(0, (1 - k) * HEAD_SIZE.y * 0.3, 0)
		)
		_box(centre, Vector3(lamp, lamp, 0.02), Vector3.UP, dir, colours[k])
	_poles += 1


## An oriented box: `size` = (across, up, along `dir`), centred at `c`.
func _box(c: Vector3, size: Vector3, up: Vector3, dir: Vector2, colour: Color) -> void:
	var f := Vector3(dir.x, 0, dir.y) * (size.z * 0.5)
	var r := Vector3(-dir.y, 0, dir.x) * (size.x * 0.5)
	var u := up * (size.y * 0.5)
	var corners := [
		c - r - u - f,
		c + r - u - f,
		c + r + u - f,
		c - r + u - f,
		c - r - u + f,
		c + r - u + f,
		c + r + u + f,
		c - r + u + f,
	]
	# Faces (counter-clockwise seen from outside): back, front, left, right, bottom, top.
	for face: Array in [
		[0, 3, 2, 1], [4, 5, 6, 7], [0, 4, 7, 3], [1, 2, 6, 5], [0, 1, 5, 4], [3, 7, 6, 2]
	]:
		var mid: Vector3 = (corners[face[0]] + corners[face[2]]) * 0.5 - c
		_quad(corners[face[0]], corners[face[1]], corners[face[2]], corners[face[3]], colour, mid)


## A triangle whose normal points to `hint`'s side (Godot's front faces wind clockwise).
func _tri(a: Vector3, b: Vector3, c: Vector3, colour: Color, hint := Vector3.UP) -> void:
	var normal := (b - a).cross(c - a).normalized()
	if normal.dot(hint) < 0.0:
		normal = -normal
	else:
		var swap := b
		b = c
		c = swap
	for v: Vector3 in [a, b, c]:
		_vertices.append(v)
		_normals.append(normal)
		_colours.append(colour)


func _quad(
	a: Vector3, b: Vector3, c: Vector3, d: Vector3, colour: Color, hint := Vector3.UP
) -> void:
	_tri(a, b, c, colour, hint)
	_tri(a, c, d, colour, hint)
