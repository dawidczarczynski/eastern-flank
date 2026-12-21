class_name WaterGeom
extends RefCounted
## Small pure 2D geometry helpers of WaterNetwork (TASK-223c): projection onto a segment, the
## even-odd point-in-polygon test over rings with holes, where a straight segment is inside such a
## polygon, and the cross-section normal of a polyline vertex.


## Parameter 0..1 of the point of segment `a`-`b` nearest to `p`.
static func project(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	return 0.0 if len2 < 1e-12 else clampf((p - a).dot(ab) / len2, 0.0, 1.0)


## Whether `p` is inside the polygon of `rings` (outer ring and holes, even-odd).
static func inside(p: Vector2, rings: Array[PackedVector2Array]) -> bool:
	var odd := false
	for ring in rings:
		var n := ring.size()
		var j := n - 1
		for i in n:
			var a := ring[i]
			var b := ring[j]
			if (a.y > p.y) != (b.y > p.y):
				var x := a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x)
				if p.x < x:
					odd = not odd
			j = i
	return odd


## The parts of segment `a`-`b` inside the polygon of `rings`: pairs (t0, t1) flattened, 0..1 along
## the segment, in order.
static func segment_intervals(
	a: Vector2, b: Vector2, rings: Array[PackedVector2Array]
) -> PackedFloat32Array:
	var ts := PackedFloat32Array()
	var ab := b - a
	for ring in rings:
		var n := ring.size()
		for i in n:
			var c := ring[i]
			var d := ring[(i + 1) % n]
			var cd := d - c
			var den := ab.cross(cd)
			if absf(den) < 1e-12:
				continue
			var t := (c - a).cross(cd) / den
			var u := (c - a).cross(ab) / den
			if t > 0.0 and t < 1.0 and u >= 0.0 and u < 1.0:
				ts.append(t)
	ts.sort()
	var out := PackedFloat32Array()
	var state := inside(a, rings)
	var opened := 0.0
	for t in ts:
		if state:
			out.append(opened)
			out.append(t)
		else:
			opened = t
		state = not state
	if state:
		out.append(opened)
		out.append(1.0)
	return out


## The part (t0, t1) of segment `a`-`b` inside the convex polygon `poly` (either winding),
## flattened; empty when it misses. A segment along an edge counts as inside (Cyrus-Beck clipping).
static func convex_interval(a: Vector2, b: Vector2, poly: PackedVector2Array) -> PackedFloat32Array:
	var n := poly.size()
	var area := 0.0
	for i in n:
		area += poly[i].cross(poly[(i + 1) % n])
	var t0 := 0.0
	var t1 := 1.0
	var ab := b - a
	for i in n:
		var c := poly[i]
		var edge := poly[(i + 1) % n] - c
		if edge.length_squared() < 1e-12:
			continue
		# Inward normal: to the left of the edge for a counter-clockwise ring (area > 0).
		var inward := Vector2(-edge.y, edge.x) if area > 0.0 else Vector2(edge.y, -edge.x)
		var start := (a - c).dot(inward)
		var rate := ab.dot(inward)
		if absf(rate) < 1e-12:
			if start < 0.0:
				return PackedFloat32Array()
			continue
		var t := -start / rate
		if rate > 0.0:
			t0 = maxf(t0, t)
		else:
			t1 = minf(t1, t)
		if t0 > t1:
			return PackedFloat32Array()
	return PackedFloat32Array([t0, t1])


## Pairs (t0, t1) flattened, merged where they overlap or touch: Vector2(t0, t1) in order.
static func union_intervals(pairs: PackedFloat32Array) -> Array[Vector2]:
	var list: Array[Vector2] = []
	for k in range(0, pairs.size() - 1, 2):
		if pairs[k + 1] > pairs[k]:
			list.append(Vector2(pairs[k], pairs[k + 1]))
	list.sort_custom(func(x: Vector2, y: Vector2) -> bool: return x.x < y.x)
	var out: Array[Vector2] = []
	for v in list:
		var last := out.size() - 1
		if last >= 0 and v.x <= out[last].y + 1e-5:
			out[last] = Vector2(out[last].x, maxf(out[last].y, v.y))
		else:
			out.append(v)
	return out


## Unit normal to the left of the flow (x east, z south) at vertex `i`: the mean of its segments'.
static func vertex_normal(points: PackedVector2Array, i: int) -> Vector2:
	var before := points[maxi(i - 1, 0)]
	var after := points[mini(i + 1, points.size() - 1)]
	var along := (after - before).normalized()
	return Vector2(along.y, -along.x)


## Point at distance `s` along a polyline with cumulative distances `along`.
static func point_along(points: PackedVector2Array, along: PackedFloat32Array, s: float) -> Vector2:
	var n := points.size()
	if s <= 0.0:
		return points[0]
	if s >= along[n - 1]:
		return points[n - 1]
	var i := along.bsearch(s) - 1
	i = clampi(i, 0, n - 2)
	var span := along[i + 1] - along[i]
	var t := 0.0 if span <= 0.0 else (s - along[i]) / span
	return points[i].lerp(points[i + 1], t)


## `ring` without the vertices closer than `step` to the last one kept (at least a triangle).
static func coarse_ring(ring: PackedVector2Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array([ring[0]])
	for i in range(1, ring.size()):
		if ring[i].distance_to(out[out.size() - 1]) >= step:
			out.append(ring[i])
	return out if out.size() >= 3 else ring


## `ring` wound so that the water lies to the left of each edge (cross(edge, p - a) > 0): an outer
## ring with a positive area, an island (hole) with a negative one.
static func oriented(ring: PackedVector2Array, outer: bool) -> PackedVector2Array:
	var area2 := 0.0
	var n := ring.size()
	for i in n:
		area2 += ring[i].cross(ring[(i + 1) % n])
	if (area2 > 0.0) == outer:
		return ring
	var out := ring.duplicate()
	out.reverse()
	return out


## Unit normal towards the water (WaterTerrain's shore edges) of edge `a` -> `b` (ZERO for a
## degenerate edge).
static func water_normal(a: Vector2, b: Vector2) -> Vector2:
	var ab := b - a
	return Vector2(-ab.y, ab.x).normalized()
