class_name BuildingFootprint
extends RefCounted
## Footprint geometry of the building masses (TASK-194a): ring cleaning, area, convex hull, the
## minimal-area bounding rectangle (rotating calipers over the hull edges) and the decomposition of
## a rectilinear footprint into 1-3 rectangles (an L-house = main body + annex). Points are
## Vector2(x east, z south) in metres, the BuildingGeometry frame. Pure functions, safe on any
## thread.

## Points closer than this are one point.
const MERGE_M := 0.05
## A vertex this far (or less) off the line of its neighbours is dropped.
const COLLINEAR_M := 0.02
## A ring filling at least this share of its minimal rectangle is that rectangle.
const RECT_FILL := 0.95
## An edge whose offset across the rectangle's axes is at most max(this, 8 % of its length) runs
## along an axis (the importer simplifies with 0.2 m).
const AXIS_TOLERANCE_M := 0.4
## Coordinates of a rectilinear ring closer than this are one grid line.
const GRID_MERGE_M := 0.6
## Most grid lines per axis the decomposition tries (rings with more are not decomposed).
const MAX_GRID_LINES := 9
## The decomposed rectangles must cover the ring's area within this share.
const COVER_TOLERANCE := 0.08


## A rectangle: centre, unit `axis` (the direction `half.x` is measured along) and half sizes.
class Box:
	extends RefCounted
	var centre: Vector2
	var axis: Vector2
	var half: Vector2

	func _init(c: Vector2, a: Vector2, h: Vector2) -> void:
		centre = c
		axis = a
		half = h

	## The axis across (`half.y` is measured along it).
	func across() -> Vector2:
		return Vector2(-axis.y, axis.x)

	func area() -> float:
		return 4.0 * half.x * half.y

	## Corner `k` (0..3) grown by `grow` metres on every side, in ring order.
	func corner(k: int, grow := 0.0) -> Vector2:
		var sx := 1.0 if k == 1 or k == 2 else -1.0
		var sy := 1.0 if k >= 2 else -1.0
		return centre + axis * sx * (half.x + grow) + across() * sy * (half.y + grow)

	## The same box with `axis` along its longer side.
	func long_axis() -> Box:
		if half.x >= half.y:
			return Box.new(centre, axis, half)
		return Box.new(centre, across(), Vector2(half.y, half.x))

	## The same box turned a quarter (axis across).
	func turned() -> Box:
		return Box.new(centre, across(), Vector2(half.y, half.x))

	## True when `p` lies inside the box grown by `grow`.
	func has_point(p: Vector2, grow := 0.0) -> bool:
		var d := p - centre
		return absf(d.dot(axis)) <= half.x + grow and absf(d.dot(across())) <= half.y + grow


## Shoelace sum (negative for a counter-clockwise ring seen from above with north up, as
## BuildingGeometry._signed_area).
static func signed_area(ring: PackedVector2Array) -> float:
	var sum := 0.0
	var n := ring.size()
	if n < 3:
		return 0.0
	var a := ring[n - 1]
	for k in n:
		var b := ring[k]
		sum += a.x * b.y - b.x * a.y
		a = b
	return 0.5 * sum


static func area(ring: PackedVector2Array) -> float:
	return absf(signed_area(ring))


## `ring` without the closing duplicate, repeated points and collinear vertices.
static func clean(ring: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in ring:
		if out.is_empty() or out[out.size() - 1].distance_to(p) > MERGE_M:
			out.append(p)
	while out.size() > 1 and out[0].distance_to(out[out.size() - 1]) <= MERGE_M:
		out.remove_at(out.size() - 1)
	var changed := true
	while changed and out.size() >= 3:
		changed = false
		var k := 0
		while k < out.size() and out.size() >= 3:
			var a := out[(k + out.size() - 1) % out.size()]
			var b := out[k]
			var c := out[(k + 1) % out.size()]
			var ac := c - a
			var length := ac.length()
			var off := absf(ac.cross(b - a)) / length if length > MERGE_M else a.distance_to(b)
			# Collinear, a spike folding back on itself, or a repeated point.
			if off <= COLLINEAR_M or b.distance_to(c) <= MERGE_M:
				out.remove_at(k)
				changed = true
			else:
				k += 1
	return out


static func convex_hull(ring: PackedVector2Array) -> PackedVector2Array:
	var hull := Geometry2D.convex_hull(ring)
	if hull.size() > 1 and hull[0] == hull[hull.size() - 1]:
		hull.remove_at(hull.size() - 1)
	return hull


## Minimal-area bounding rectangle of `ring` (rotating calipers: one of its sides lies on a hull
## edge), `axis` along the longer side; null for fewer than 3 distinct points.
static func min_rect(ring: PackedVector2Array) -> Box:
	# A triangle or quadrilateral is tried over its own edges (the hull of a concave one is a
	# triangle whose sides are among them, but for one bridging edge; good enough for a roof).
	var hull := ring if ring.size() <= 4 else convex_hull(ring)
	if hull.size() < 3:
		return null
	# Projections relative to the first vertex (single-precision Vector2, kilometre coordinates).
	var origin := hull[0]
	var best: Box = null
	var best_area := INF
	for k in hull.size():
		var edge := hull[(k + 1) % hull.size()] - hull[k]
		if edge.length_squared() < 1e-8:
			continue
		var u := edge.normalized()
		var v := Vector2(-u.y, u.x)
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for p in hull:
			var q := Vector2((p - origin).dot(u), (p - origin).dot(v))
			lo = lo.min(q)
			hi = hi.max(q)
		var size := hi - lo
		var a := size.x * size.y
		if a < best_area - 1e-6:
			best_area = a
			var mid := (lo + hi) * 0.5
			best = Box.new(origin + u * mid.x + v * mid.y, u, size * 0.5)
	if best == null:
		return null
	best = best.long_axis()
	# A stable direction: the axis points east-ish (or south when exactly north-south).
	if best.axis.x < -1e-9 or absf(best.axis.x) <= 1e-9 and best.axis.y < 0.0:
		best.axis = -best.axis
	return best


## `ring` reduced to at most `max_vertices` points by dropping, one at a time, the vertex whose
## triangle with its neighbours is smallest (Visvalingam); the westmost, eastmost, northmost and
## southmost vertices are kept, so the bounding box does not change.
static func simplify(ring: PackedVector2Array, max_vertices: int) -> PackedVector2Array:
	var out := ring.duplicate()
	if out.size() <= max_vertices:
		return out
	var keep := {}
	var lo := 0
	var hi := 0
	var top := 0
	var bottom := 0
	for k in out.size():
		lo = k if out[k].x < out[lo].x else lo
		hi = k if out[k].x > out[hi].x else hi
		top = k if out[k].y < out[top].y else top
		bottom = k if out[k].y > out[bottom].y else bottom
	for k in [lo, hi, top, bottom]:
		keep[out[k]] = true
	while out.size() > max_vertices:
		var best := -1
		var best_area := INF
		var n := out.size()
		for k in n:
			if keep.has(out[k]):
				continue
			var a := out[(k + n - 1) % n]
			var c := out[(k + 1) % n]
			var t := absf((out[k] - a).cross(c - a))
			if t < best_area:
				best_area = t
				best = k
		if best < 0:
			break
		out.remove_at(best)
	return out


static func is_convex(ring: PackedVector2Array) -> bool:
	var n := ring.size()
	if n < 3:
		return false
	var sign := 0.0
	for k in n:
		var a := ring[k]
		var b := ring[(k + 1) % n]
		var c := ring[(k + 2) % n]
		var turn := (b - a).cross(c - b)
		if absf(turn) < 1e-6:
			continue
		if sign == 0.0:
			sign = signf(turn)
		elif signf(turn) != sign:
			return false
	return true


## The ring as 1-3 rectangles (largest piece first, in `rect`'s axes; `rect` = min_rect(ring)), or
## empty when it is not a rectilinear shape of at most `max_boxes` rectangles.
static func decompose(ring: PackedVector2Array, rect: Box, max_boxes := 3) -> Array[Box]:
	var out: Array[Box] = []
	if rect == null:
		return out
	var ring_area := area(ring)
	if ring_area >= RECT_FILL * rect.area():
		out.append(rect)
		return out
	var u := rect.axis
	var v := rect.across()
	var local := PackedVector2Array()
	local.resize(ring.size())
	for k in ring.size():
		var d := ring[k] - rect.centre
		local[k] = Vector2(d.dot(u), d.dot(v))
	for k in local.size():
		var e := local[(k + 1) % local.size()] - local[k]
		var off := minf(absf(e.x), absf(e.y))
		if off > maxf(AXIS_TOLERANCE_M, 0.08 * e.length()):
			return out
	var xs := _grid_lines(local, 0)
	var ys := _grid_lines(local, 1)
	if xs.size() > MAX_GRID_LINES or ys.size() > MAX_GRID_LINES or xs.size() < 2 or ys.size() < 2:
		return out
	var nx := xs.size() - 1
	var ny := ys.size() - 1
	var free := PackedByteArray()
	free.resize(nx * ny)
	for j in ny:
		for i in nx:
			var mid := Vector2((xs[i] + xs[i + 1]) * 0.5, (ys[j] + ys[j + 1]) * 0.5)
			free[j * nx + i] = 1 if Geometry2D.is_point_in_polygon(mid, local) else 0
	var pieces: Array[Box] = []
	var covered := 0.0
	while true:
		var best := _largest_block(free, nx, ny, xs, ys)
		if best.is_empty():
			break
		for j in range(best[1], best[3]):
			for i in range(best[0], best[2]):
				free[j * nx + i] = 0
		var lo := Vector2(xs[best[0]], ys[best[1]])
		var hi := Vector2(xs[best[2]], ys[best[3]])
		var mid := (lo + hi) * 0.5
		var box := Box.new(rect.centre + u * mid.x + v * mid.y, u, (hi - lo) * 0.5)
		# Slivers of the simplification (thin and small) are left out.
		if minf(hi.x - lo.x, hi.y - lo.y) < 2.0 and box.area() < 0.06 * ring_area:
			continue
		pieces.append(box)
		covered += box.area()
		if pieces.size() > max_boxes:
			return out
	if pieces.is_empty() or absf(covered - ring_area) > COVER_TOLERANCE * ring_area:
		return out
	return pieces


## Sorted, merged coordinates (axis 0 = x, 1 = y) of the ring's vertices.
static func _grid_lines(local: PackedVector2Array, axis: int) -> PackedFloat32Array:
	var values := PackedFloat32Array()
	for p in local:
		values.append(p.x if axis == 0 else p.y)
	values.sort()
	var out := PackedFloat32Array()
	var sum := 0.0
	var count := 0
	for k in values.size():
		if count > 0 and values[k] - values[k - 1] > GRID_MERGE_M:
			out.append(sum / count)
			sum = 0.0
			count = 0
		sum += values[k]
		count += 1
	out.append(sum / count)
	return out


## [i0, j0, i1, j1) of the largest all-free block of cells (ties: the wider short side, then the
## first found), or [] when no cell is free.
static func _largest_block(
	free: PackedByteArray, nx: int, ny: int, xs: PackedFloat32Array, ys: PackedFloat32Array
) -> Array[int]:
	var best: Array[int] = []
	var best_area := 0.0
	var best_short := 0.0
	for j0 in ny:
		for i0 in nx:
			if free[j0 * nx + i0] == 0:
				continue
			var i_end := nx
			for j1 in range(j0 + 1, ny + 1):
				# Widest run of free cells from i0 in row j1 - 1, limited by the rows above.
				var i := i0
				while i < i_end and free[(j1 - 1) * nx + i] != 0:
					i += 1
				i_end = i
				if i_end == i0:
					break
				var w := xs[i_end] - xs[i0]
				var h := ys[j1] - ys[j0]
				var a := w * h
				var short := minf(w, h)
				if (
					a > best_area + 1e-6
					or absf(a - best_area) <= 1e-6 and short > best_short + 1e-6
				):
					best_area = a
					best_short = short
					best = [i0, j0, i_end, j1]
	return best
