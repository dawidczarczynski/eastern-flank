class_name TownPavingRoom
extends RefCounted
## How much room a street has on both sides (TASK-274b, TownPaving): per interval between two cross
## sections the distance from the carriageway's edge to the nearest obstacle beside it. Instead of a
## distance query per point every obstacle edge is laid once over the straight leg of the course it
## stands beside. Pure, any thread.

## Metres of course whose obstacles are gathered at once.
const GATHER_M := 64.0
## Longest reach past the end of a leg at a bend (the wedge outside the bend).
const MAX_WEDGE_M := 8.0


## Obstacle edges: `points` in pairs, `pads` = half the thickness of each.
class Edges:
	extends RefCounted
	var points := PackedVector2Array()
	var pads := PackedFloat32Array()

	func add_ring(ring: PackedVector2Array) -> void:
		var count := ring.size()
		for k in count:
			points.append(ring[k])
			points.append(ring[(k + 1) % count])
			pads.append(0.0)

	func add_line(line: PackedVector2Array, pad: float, box: Rect2) -> void:
		var near := box.grow(pad)
		for k in range(1, line.size()):
			var a := line[k - 1]
			var b := line[k]
			if Rect2(a.min(b), (b - a).abs()).intersects(near, true):
				points.append(a)
				points.append(b)
				pads.append(pad)

	## A line whose thickness changes: `pads` at its points, `most` the largest of them.
	func add_outline(
		line: PackedVector2Array, line_pads: PackedFloat32Array, most: float, box: Rect2
	) -> void:
		var near := box.grow(most)
		for k in range(1, line.size()):
			var a := line[k - 1]
			var b := line[k]
			if Rect2(a.min(b), (b - a).abs()).intersects(near, true):
				points.append(a)
				points.append(b)
				pads.append(maxf(line_pads[k - 1], line_pads[k]))


## [left, right] room per interval of the sections `points`, at most `reach` metres, for a
## carriageway `half` metres to each side. `gather`: Callable(box: Rect2) -> Edges.
## `parallel_dot` > 0: only edges that run along the course count (a second carriageway).
static func beside(
	points: PackedVector2Array, half: float, reach: float, gather: Callable, parallel_dot := 0.0
) -> Array[PackedFloat32Array]:
	var count := maxi(points.size() - 1, 0)
	var left := PackedFloat32Array()
	left.resize(count)
	left.fill(reach)
	var right := left.duplicate()
	var legs := _legs(points)
	var first := 0
	while first < legs.size():
		# The legs of the next GATHER_M metres share their obstacles.
		var last := first
		var box := Rect2(points[legs[first].x], Vector2.ZERO)
		var length := 0.0
		while last < legs.size() and (last == first or length < GATHER_M):
			var leg := legs[last]
			box = box.expand(points[leg.x]).expand(points[leg.y])
			length += points[leg.x].distance_to(points[leg.y])
			last += 1
		var edges: Edges = gather.call(box.grow(half + reach))
		if not edges.pads.is_empty():
			for n in range(first, last):
				_lay(points, legs, n, half, reach, edges, parallel_dot, left, right)
		first = last
	return [left, right]


## The straight legs of the course: (first section, last section).
static func _legs(points: PackedVector2Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var from := 0
	for k in range(1, points.size()):
		if k == points.size() - 1:
			out.append(Vector2i(from, k))
			break
		var a := points[k] - points[from]
		var b := points[k + 1] - points[k]
		if absf(a.cross(b)) > 1e-3 * a.length() * b.length() or a.dot(b) <= 0.0:
			out.append(Vector2i(from, k))
			from = k
	return out


static func _lay(
	points: PackedVector2Array,
	legs: Array[Vector2i],
	n: int,
	half: float,
	reach: float,
	edges: Edges,
	parallel_dot: float,
	left: PackedFloat32Array,
	right: PackedFloat32Array
) -> void:
	var leg := legs[n]
	var origin := points[leg.x]
	var length := origin.distance_to(points[leg.y])
	if length < 1e-4:
		return
	var t := (points[leg.y] - origin) / length
	var far := half + reach
	var before := _wedge(points, legs, n - 1, n, far)
	var after := _wedge(points, legs, n, n + 1, far)
	var count := leg.y - leg.x
	var xs := PackedFloat32Array()
	for k in count + 1:
		xs.append((points[leg.x + k] - origin).dot(t))
	xs[0] = -before
	xs[count] = length + after
	var ends := edges.points
	for e in edges.pads.size():
		var pad := edges.pads[e]
		var ra := ends[2 * e] - origin
		var rb := ends[2 * e + 1] - origin
		var ya := t.cross(ra)
		var yb := t.cross(rb)
		if (ya - pad > far and yb - pad > far) or (ya + pad < -far and yb + pad < -far):
			continue
		var xa := ra.dot(t)
		var xb := rb.dot(t)
		if xa > xb:
			var swap := xa
			xa = xb
			xb = swap
			swap = ya
			ya = yb
			yb = swap
		# A second carriageway counts only beside the course, not where it carries it on.
		var along := 0.0 if parallel_dot > 0.0 else pad
		if xb + along < xs[0] or xa - along > xs[count]:
			continue
		if parallel_dot > 0.0:
			if xb - xa < parallel_dot * Vector2(xb - xa, yb - ya).length():
				continue
			if absf(ya) < half or absf(yb) < half:
				continue
		var slope := (yb - ya) / (xb - xa) if xb - xa > 1e-6 else 0.0
		for k in count:
			var from := xs[k] - along
			var to := xs[k + 1] + along
			if xb < from or xa > to:
				continue
			var y0 := ya if xa >= from else ya + slope * (from - xa)
			var y1 := yb if xb <= to else ya + slope * (to - xa)
			var low := minf(y0, y1) - pad
			var high := maxf(y0, y1) + pad
			var at := leg.x + k
			if high > 0.0:
				right[at] = minf(right[at], maxf(low, 0.0) - half)
			if low < 0.0:
				left[at] = minf(left[at], maxf(-high, 0.0) - half)


## How far the lanes `far` metres out of the leg `a` reach past its end at the bend to leg `b`.
static func _wedge(
	points: PackedVector2Array, legs: Array[Vector2i], a: int, b: int, far: float
) -> float:
	if a < 0 or b >= legs.size():
		return 0.0
	var u := points[legs[a].y] - points[legs[a].x]
	var v := points[legs[b].y] - points[legs[b].x]
	var turn := absf(u.angle_to(v))
	return minf(far * tan(minf(turn, 2.6) * 0.5), MAX_WEDGE_M)
