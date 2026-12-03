class_name ScatterPolyline
extends RefCounted
## Items placed along a polyline (TASK-236, GPU_SCATTER_PATTERNS §8): road furniture, fence posts,
## railway gear. The "cell" of an item is its slot along the line – slot k covers the distance
## [k, k + 1) x spacing from the first vertex – and everything about the item (does it stand, which
## side, its jitter along the line, its kind) is a pure function of (seed, (k, line id), salt), as
## the grid cells of the other layers. A compute pass runs one thread per slot of the stretch near
## the camera (cell_window) and calls scatter_polyline_at (assets/shaders/scatter_polyline.
## gdshaderinc), the twin of point_at below.
##
## The line goes to the GPU as vec4 (x, z, distance from the first vertex, 0) per vertex (packed()).
## Pure, thread-safe; the GDScript reference the tests use.


## The distance of every vertex from the first along the line (world units).
static func cumulative(points: PackedVector2Array) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	result.resize(points.size())
	var total := 0.0
	for n in points.size():
		if n > 0:
			total += points[n - 1].distance_to(points[n])
		result[n] = total
	return result


## The line as the shader reads it: vec4 (x, z, cumulative distance, 0) per vertex.
static func packed(points: PackedVector2Array) -> PackedVector4Array:
	var along := cumulative(points)
	var result := PackedVector4Array()
	for n in points.size():
		result.append(Vector4(points[n].x, points[n].y, along[n], 0.0))
	return result


## The point and the unit tangent at distance `s` along the line `line` (packed()): x, z of the
## point, x, z of the tangent. `s` is clamped to the line. Binary search over the vertices, as
## scatter_polyline_at.
static func point_at(line: PackedVector4Array, s: float) -> Vector4:
	var count := line.size()
	if count == 0:
		return Vector4.ZERO
	if count == 1:
		return Vector4(line[0].x, line[0].y, 1.0, 0.0)
	var d := clampf(s, 0.0, line[count - 1].z)
	# The last vertex whose distance is <= d, at most the second to last.
	var lo := 0
	var hi := count - 2
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if line[mid].z <= d:
			lo = mid
		else:
			hi = mid - 1
	var a := line[lo]
	var b := line[lo + 1]
	var length := b.z - a.z
	var t := 0.0 if length <= 0.0 else (d - a.z) / length
	var dir := Vector2(b.x - a.x, b.y - a.y)
	dir = dir / maxf(dir.length(), 1.0e-9)
	return Vector4(lerpf(a.x, b.x, t), lerpf(a.y, b.y, t), dir.x, dir.y)


## The slots of `spacing` along the line (packed()) that may hold an item within `reach` of
## `centre` (XZ): the first slot (x) and the slot count (y; 0: none). One range over the whole
## stretch between the first and the last vertex within reach of the centre (a line that leaves
## and comes back is covered in one stretch: a few idle threads, no second dispatch).
static func cell_window(
	line: PackedVector4Array, spacing: float, centre: Vector2, reach: float
) -> Vector2i:
	var first := INF
	var last := -INF
	for n in line.size() - 1:
		var a := Vector2(line[n].x, line[n].y)
		var b := Vector2(line[n + 1].x, line[n + 1].y)
		var closest := Geometry2D.get_closest_point_to_segment(centre, a, b)
		if closest.distance_to(centre) > reach:
			continue
		first = minf(first, line[n].z)
		last = maxf(last, line[n + 1].z)
	if first == INF:
		return Vector2i.ZERO
	var from := floori(first / spacing)
	var to := ceili(last / spacing)
	return Vector2i(from, maxi(to - from, 1))


## The point of slot `cell` of line `line_id` for a layer of `spacing` and `jitter` (a share of the
## spacing the item may move along the line) with seed and salt, sideways `offset` to the left (+)
## or right (-) of the direction of travel: x, z of the point, x, z of the tangent. Twin of
## scatter_polyline_slot.
static func slot_point(
	line: PackedVector4Array,
	line_id: int,
	cell: int,
	spacing: float,
	jitter: float,
	offset: float,
	seed_value: int,
	salt: int
) -> Vector4:
	var h := VegetationHash.cell_hash(seed_value, Vector2i(cell, line_id), salt)
	var s := (float(cell) + 0.5 + jitter * (VegetationHash.unit(h, 0) - 0.5)) * spacing
	var at := point_at(line, s)
	# Left of the direction of travel (tx, tz) is (tz, -tx): heading -Z, left is -X.
	return Vector4(at.x + at.w * offset, at.y - at.z * offset, at.z, at.w)
