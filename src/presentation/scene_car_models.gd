class_name SceneCarModels
extends RefCounted
## The parked civilian cars of the battle look (TASK-317f): bodies lofted from the numbers of
## SceneLife (hatchbacks, a saloon, an estate, a tall one, a small van), no make and no marks. Every
## type has the same quads in the same order, so one mesh draws them all: the vertex shader
## (scene_car.gdshader) fetches the place and the normal of its vertex from a small table with two
## rows per type. Two meshes: `near` with wheel arches, wheels and mirrors, `far` for a few pixels.
## Metres; +X is the front, the origin on the ground under the middle.

## SceneLife.car_shapes, distances from the front bumper.
enum Shape {
	LENGTH,
	WIDTH,
	HEIGHT,
	FRONT_WHEEL,
	REAR_WHEEL,
	WHEEL_R,
	COWL,
	ROOF_FRONT,
	PILLAR,
	ROOF_REAR,
	REAR_BASE,
	HOOD_H,
	BELT_H,
	BOOT_H,
	SILL_H,
	GLASS_END
}
## What a vertex belongs to (scene_car.gdshader).
enum Part { PAINT, GLASS, DARK, WHEEL, FRONT, REAR }

const SPOKES := 14
const ARCH_M := 0.055
## Sections of the near model besides the marks of the shape: how far from each bumper (its corners
## are round) and, in radii, from the middle of a wheel (its arch).
const END_CUTS_M: Array[float] = [0.0, 0.05, 0.15, 0.32, 0.58]
const ARCH_CUTS: Array[float] = [-1.0, -0.9, -0.62, 0.0, 0.62, 0.9, 1.0]
const SMOOTH_DOT := 0.8

static var _made := {}


## The corners of a mesh in the making, four a quad.
class Quads:
	extends RefCounted
	var points := PackedVector3Array()
	var parts := PackedByteArray()
	var marks := PackedFloat32Array()

	## A quad seen from `out`; its corners go round.
	func add(corners: Array, out: Vector3, part: int, mark: Array = [0.0, 0.0, 0.0, 0.0]) -> void:
		var normal := (corners[2] - corners[0]).cross(corners[3] - corners[1]) as Vector3
		# Godot's front faces go clockwise.
		var order := [0, 1, 2, 3] if normal.dot(out) < 0.0 else [3, 2, 1, 0]
		for k: int in order:
			points.append(corners[k])
			parts.append(part)
			marks.append(mark[k])


## {near, far: ArrayMesh, near_table, far_table: ImageTexture} of `life`, made once.
static func shipped(life: SceneLife) -> Dictionary:
	if not _made.has(life):
		_made = {
			life:
			{
				"near": mesh(life, true),
				"far": mesh(life, false),
				"near_table": table(life, true),
				"far_table": table(life, false),
			}
		}
	return _made[life]


## The mesh both rows of the table are read for; its own vertices are type 0's.
static func mesh(life: SceneLife, near: bool) -> ArrayMesh:
	var quads := body(life, 0, near)
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	for k in quads.points.size():
		uv.append(Vector2(k, 0.0))
	for q in range(0, quads.points.size(), 4):
		indices.append_array([q, q + 1, q + 2, q, q + 2, q + 3])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = quads.points
	arrays[Mesh.ARRAY_NORMAL] = normals(quads)
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


## Rows 2 t and 2 t + 1: place and Part, normal and mark (a wheel: share of its radius) of type t.
static func table(life: SceneLife, near: bool) -> ImageTexture:
	var values := PackedFloat32Array()
	var width := 0
	for type in life.car_types():
		var quads := body(life, type, near)
		var turned := normals(quads)
		width = quads.points.size()
		for k in width:
			var p := quads.points[k]
			values.append_array([p.x, p.y, p.z, float(quads.parts[k])])
		for k in width:
			var n := turned[k]
			values.append_array([n.x, n.y, n.z, quads.marks[k]])
	var image := Image.create_from_data(
		width, life.car_types() * 2, false, Image.FORMAT_RGBAF, values.to_byte_array()
	)
	return ImageTexture.create_from_image(image)


## Length, height and width of type `type` as built, with its mirrors left out.
static func size_of(life: SceneLife, type: int) -> Vector3:
	var quads := body(life, type, true)
	var box := AABB(quads.points[0], Vector3.ZERO)
	for k in quads.points.size():
		if quads.parts[k] != Part.DARK:
			box = box.expand(quads.points[k])
	return box.size


static func body(life: SceneLife, type: int, near: bool) -> Quads:
	var s := PackedFloat32Array()
	for field in SceneLife.SHAPE_FIELDS:
		s.append(life.shape(type, field))
	var out := Quads.new()
	var cuts := _stations(s, near)
	var rings: Array[PackedVector3Array] = []
	for at in cuts:
		rings.append(_ring(s, at, near))
	for i in cuts.size() - 1:
		_band(out, s, rings[i], rings[i + 1], (cuts[i] + cuts[i + 1]) * 0.5, near)
	_cap(out, rings[0], Vector3.RIGHT, Part.FRONT, near)
	_cap(out, rings[-1], Vector3.LEFT, Part.REAR, near)
	for front: bool in [true, false]:
		var at := s[Shape.LENGTH] * 0.5 - s[Shape.FRONT_WHEEL if front else Shape.REAR_WHEEL]
		for side: float in [-1.0, 1.0]:
			if near:
				_wheel(out, s, at, side)
			else:
				_far_wheel(out, s, at, side)
	if near:
		for side: float in [-1.0, 1.0]:
			_mirror(out, s, side)
	return out


## The cross sections (metres from the front bumper), as many for every type.
static func _stations(s: PackedFloat32Array, near: bool) -> PackedFloat32Array:
	var length := s[Shape.LENGTH]
	var cuts := PackedFloat32Array()
	for key: int in [Shape.COWL, Shape.ROOF_FRONT, Shape.ROOF_REAR, Shape.REAR_BASE]:
		cuts.append(s[key])
	if near:
		for off in END_CUTS_M:
			cuts.append(off)
			cuts.append(length - off)
		cuts.append((s[Shape.ROOF_FRONT] + s[Shape.ROOF_REAR]) * 0.5)
		var r := s[Shape.WHEEL_R] + ARCH_M
		for wheel: int in [Shape.FRONT_WHEEL, Shape.REAR_WHEEL]:
			for k in ARCH_CUTS:
				cuts.append(s[wheel] + k * r)
	else:
		cuts.append_array([0.0, 0.2, length])
	# (snapped: two marks a hair apart would leave a sliver with a normal of its own)
	for k in cuts.size():
		cuts[k] = snappedf(cuts[k], 0.001)
	cuts.sort()
	return cuts


## The right half of the section at `at`, from under the floor to the middle of the top: floor,
## sill, lower side, the widest place, shoulder, belt, the head of the side window, the rail over
## it and two points of the top.
static func _ring(s: PackedFloat32Array, at: float, near: bool) -> PackedVector3Array:
	var length := s[Shape.LENGTH]
	# Seen from above the bumpers are bowed and their corners round.
	var front := clampf(1.0 - at / END_CUTS_M[-1], 0.0, 1.0)
	var rear := clampf(1.0 - (length - at) / END_CUTS_M[-1], 0.0, 1.0)
	var half := s[Shape.WIDTH] * 0.5
	half *= 1.0 - 0.24 * (1.0 - sqrt(1.0 - 0.96 * front * front))
	half *= 1.0 - 0.17 * (1.0 - sqrt(1.0 - 0.96 * rear * rear))
	var top := _top(s, at)
	var hood := s[Shape.HOOD_H]
	var cabin := at > s[Shape.COWL] and at < s[Shape.REAR_BASE]
	var rise := clampf((top - hood) / (s[Shape.HEIGHT] - hood), 0.0, 1.0) if cabin else 0.0
	var sill := s[Shape.SILL_H] + 0.1 * maxf(front, rear) * maxf(front, rear)
	if near:
		var r := s[Shape.WHEEL_R] + ARCH_M
		for wheel: int in [Shape.FRONT_WHEEL, Shape.REAR_WHEEL]:
			var off := absf(at - s[wheel])
			if off <= r + 0.001:
				sill = maxf(sill, s[Shape.WHEEL_R] + sqrt(maxf(r * r - off * off, 0.0)))
	var belt := minf(s[Shape.BELT_H], top - lerpf(0.07, 0.05, rise))
	var wide := maxf(minf(0.6, belt - 0.12), sill + 0.05)
	var shoulder := maxf(belt - 0.055, wide + 0.01)
	belt = maxf(belt, shoulder + 0.01)
	var rail := top - lerpf(0.03, 0.055, rise)
	var head := maxf(rail - lerpf(0.018, 0.06, rise), belt + 0.005)
	rail = maxf(rail, head + 0.005)
	var x := length * 0.5 - at
	return PackedVector3Array(
		[
			Vector3(x, maxf(s[Shape.SILL_H], sill - 0.02), 0.0),
			Vector3(x, sill, half * 0.935),
			Vector3(x, lerpf(sill, wide, 0.45), half * 0.985),
			Vector3(x, wide, half),
			Vector3(x, shoulder, half * 0.975),
			Vector3(x, belt, half * 0.93),
			Vector3(x, head, half * lerpf(0.86, 0.755, rise)),
			Vector3(x, rail, half * lerpf(0.76, 0.69, rise)),
			Vector3(x, top - 0.012, half * lerpf(0.52, 0.5, rise)),
			Vector3(x, top, 0.0),
		]
	)


## Height of the outline over the middle at `at`.
static func _top(s: PackedFloat32Array, at: float) -> float:
	var hood := s[Shape.HOOD_H]
	var roof := s[Shape.HEIGHT] - 0.03
	var boot := s[Shape.BOOT_H]
	var cowl := s[Shape.COWL]
	if at <= cowl:
		return lerpf(hood * 0.66, hood, pow(clampf(at / cowl, 0.0, 1.0), 0.36))
	if at <= s[Shape.ROOF_FRONT]:
		return lerpf(hood, roof, (at - cowl) / (s[Shape.ROOF_FRONT] - cowl))
	if at <= s[Shape.ROOF_REAR]:
		var t := (at - s[Shape.ROOF_FRONT]) / (s[Shape.ROOF_REAR] - s[Shape.ROOF_FRONT])
		return roof + 0.03 * sin(PI * t) - 0.02 * t
	if at <= s[Shape.REAR_BASE]:
		var t := (at - s[Shape.ROOF_REAR]) / (s[Shape.REAR_BASE] - s[Shape.ROOF_REAR])
		return lerpf(roof - 0.02, boot, t)
	var rest := (at - s[Shape.REAR_BASE]) / maxf(s[Shape.LENGTH] - s[Shape.REAR_BASE], 0.01)
	return boot - 0.09 * rest * rest * rest


## The skin between two sections, both sides.
static func _band(
	out: Quads,
	s: PackedFloat32Array,
	a: PackedVector3Array,
	b: PackedVector3Array,
	middle: float,
	near: bool
) -> void:
	var cabin := middle > s[Shape.COWL] and middle < s[Shape.REAR_BASE]
	var side_part := Part.GLASS if cabin and middle < s[Shape.GLASS_END] else Part.PAINT
	var screen := middle > s[Shape.COWL] and middle < s[Shape.ROOF_FRONT]
	screen = screen or (middle > s[Shape.ROOF_REAR] and middle < s[Shape.REAR_BASE])
	var top_part := Part.GLASS if screen else Part.PAINT
	# [lower corner, upper corner, part]; the far model has one strip for the side and no floor.
	# The rail over the side windows is paint, so pillars run up beside the windscreen.
	var strips: Array = [[1, 5, Part.PAINT], [5, 7, side_part], [7, 9, top_part]]
	if near:
		strips = [[0, 1, Part.DARK]]
		for k in range(1, 5):
			strips.append([k, k + 1, Part.PAINT])
		strips.append_array(
			[[5, 6, side_part], [6, 7, Part.PAINT], [7, 8, top_part], [8, 9, top_part]]
		)
	for side: float in [-1.0, 1.0]:
		var flip := Vector3(1.0, 1.0, side)
		for strip: Array in strips:
			var low: int = strip[0]
			var high: int = strip[1]
			var outward := Vector3(0.0, 1.0, 0.3 * side)
			if low == 0:
				outward = Vector3.DOWN
			elif high <= 7:
				outward = Vector3(0.0, 0.2, side)
			out.add(
				[a[low] * flip, b[low] * flip, b[high] * flip, a[high] * flip], outward, strip[2]
			)


## The front or the rear end over the section `ring`.
static func _cap(
	out: Quads, ring: PackedVector3Array, outward: Vector3, part: int, near: bool
) -> void:
	var flip := Vector3(1.0, 1.0, -1.0)
	var steps := [1, 2, 3, 4, 5, 7, 8] if near else [1, 3, 5, 8]
	for k in steps.size() - 1:
		var low := ring[steps[k]]
		var high := ring[steps[k + 1]]
		out.add([low, high, high * flip, low * flip], outward, part)


static func _wheel(out: Quads, s: PackedFloat32Array, x: float, side: float) -> void:
	var r := s[Shape.WHEEL_R]
	var outer := s[Shape.WIDTH] * 0.5 * 0.955 * side
	var inner := outer - 0.2 * side
	var at: Array[Vector3] = []
	for k in SPOKES:
		var a := TAU * k / SPOKES
		at.append(Vector3(x + cos(a) * r, r + sin(a) * r, 0.0))
	var z_out := Vector3(0.0, 0.0, outer)
	var z_in := Vector3(0.0, 0.0, inner)
	var centre := Vector3(x, r, 0.0)
	for k in SPOKES:
		var next := (k + 1) % SPOKES
		out.add(
			[at[k] + z_out, at[next] + z_out, at[next] + z_in, at[k] + z_in],
			at[k] + at[next] - centre * 2.0,
			Part.WHEEL,
			[1.0, 1.0, 1.0, 1.0]
		)
	for k in range(0, SPOKES, 2):
		(
			out
			. add(
				[
					centre + z_out,
					at[k] + z_out,
					at[k + 1] + z_out,
					at[(k + 2) % SPOKES] + z_out,
				],
				Vector3(0.0, 0.0, side),
				Part.WHEEL,
				[0.0, 1.0, 1.0, 1.0]
			)
		)


static func _far_wheel(out: Quads, s: PackedFloat32Array, x: float, side: float) -> void:
	var r := s[Shape.WHEEL_R]
	var z := (s[Shape.WIDTH] * 0.5 + 0.01) * side
	out.add(
		[
			Vector3(x - r * 0.9, 0.0, z),
			Vector3(x + r * 0.9, 0.0, z),
			Vector3(x + r * 0.9, r * 1.8, z),
			Vector3(x - r * 0.9, r * 1.8, z)
		],
		Vector3(0.0, 0.0, side),
		Part.WHEEL,
		[1.0, 1.0, 1.0, 1.0]
	)


static func _mirror(out: Quads, s: PackedFloat32Array, side: float) -> void:
	var x := s[Shape.LENGTH] * 0.5 - s[Shape.COWL] - 0.32
	var low := Vector3(x - 0.05, s[Shape.BELT_H] + 0.01, s[Shape.WIDTH] * 0.5 - 0.18)
	var high := low + Vector3(0.1, 0.13, 0.3)
	for face in 5:
		var axis: int = [0, 0, 1, 1, 2][face]
		var sign: float = [-1.0, 1.0, -1.0, 1.0, 1.0][face]
		var outward := Vector3.ZERO
		outward[axis] = sign
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		var corners: Array = []
		for step: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			var p := low
			p[axis] = high[axis] if sign > 0.0 else low[axis]
			p[u] = high[u] if step.x > 0.0 else low[u]
			p[v] = high[v] if step.y > 0.0 else low[v]
			corners.append(p * Vector3(1.0, 1.0, side))
		out.add(corners, outward * Vector3(1.0, 1.0, side), Part.DARK)


## Vertex normals: a corner is smoothed over the faces that meet there at a small angle.
static func normals(quads: Quads) -> PackedVector3Array:
	var faces := PackedVector3Array()
	var meeting := {}
	for q in range(0, quads.points.size(), 4):
		var p := quads.points
		faces.append((p[q + 3] - p[q + 1]).cross(p[q + 2] - p[q]))
		for k in 4:
			var key := Vector3i((p[q + k] * 1000.0).round())
			var list: PackedInt32Array = meeting.get(key, PackedInt32Array())
			list.append(q / 4)
			meeting[key] = list
	var out := PackedVector3Array()
	for v in quads.points.size():
		var own := faces[v / 4].normalized()
		var sum := Vector3.ZERO
		for f in meeting[Vector3i((quads.points[v] * 1000.0).round())] as PackedInt32Array:
			if faces[f].normalized().dot(own) > SMOOTH_DOT:
				sum += faces[f]
		out.append(sum.normalized() if sum.length_squared() > 1e-12 else Vector3.UP)
	return out
