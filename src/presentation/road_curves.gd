class_name RoadCurves
extends RefCounted
## Smooth courses of the real roads (TASK-202 follow-up): the OSM polylines bend only at their
## vertices, so drawn as they are a road kinks at every node. Each bend vertex is replaced by a
## circular arc tangent to both segments (a fillet) of the run class's `curve_radius_m`
## (data/visuals/road_styles.tres), shrunk so the arc takes at most half of each segment: dense OSM
## curves come out as one smooth bend, a sparse corner as a rounded one.
##
## Junctions stay sharp: a vertex that another run (or the same run again) also passes through is
## kept as it is. Where exactly two run ends meet and nothing else touches the node (one road split
## into two OSM ways) the bend is rounded across the joint: both runs build the same arc (smaller
## radius of the two, built in run-id order so the floats agree) and meet at its middle, whose
## tangent is the joint tangent RoadRibbons gives both strips. Ends of runs stay where they are.
## Pure and deterministic.

## Largest turn of one arc step, radians.
const MAX_ARC_STEP := 0.1
## A bend below this turn (radians) is left as a vertex.
const MIN_TURN := 0.004
## Share of a segment one fillet may use (the rest is left to the fillet at its other end).
const SEGMENT_SHARE := 0.5
## Consecutive vertices of a run closer than this (metres) are one.
const DUPLICATE_M := 0.01
## Distance, metres, within which two vertices count as one OSM node (RoadRibbons.NODE_KEY_SCALE).
const NODE_KEY_SCALE := 10.0
## The numbers of `visits` (smooth_runs).
const VISITS_MASK := 255
const CLASS_SHIFT := 8
const CLASS_BITS := 5


static func key(p: Vector2) -> Vector2i:
	return Vector2i(roundi(p.x * NODE_KEY_SCALE), roundi(p.y * NODE_KEY_SCALE))


## Smoothed polyline of every run of `roads` (index = run index), metres; `radii[i]` = the curve
## radius of run i in metres (0 = keep the run as it is). Repeated vertices are dropped.
## `nodes` takes the nodes found on the way (RoadDrawnWidths): "visits": key -> how many vertices
## lie there (VISITS_MASK) and, from bit CLASS_SHIFT on, CLASS_BITS bits with their number per road
## class; "ends": key -> [Vector2i(run, 0 at its start / 1 at its end)].
static func smooth_runs(
	roads: RoadGeometry, radii: PackedFloat32Array, nodes := {}
) -> Array[PackedVector2Array]:
	var polys: Array[PackedVector2Array] = []
	var visits := {}
	var ends := {}
	nodes["visits"] = visits
	nodes["ends"] = ends
	for i in roads.run_count():
		var poly := _without_repeats(roads.run_polyline(i))
		polys.append(poly)
		var visit := 1 | (1 << (CLASS_SHIFT + CLASS_BITS * clampi(roads.run_classes[i], 0, 7)))
		for p in poly:
			var k := key(p)
			visits[k] = int(visits.get(k, 0)) + visit
		if poly.size() >= 2:
			(ends.get_or_add(key(poly[0]), []) as Array).append(Vector2i(i, 0))
			(ends.get_or_add(key(poly[poly.size() - 1]), []) as Array).append(Vector2i(i, 1))
	var result: Array[PackedVector2Array] = []
	for i in polys.size():
		result.append(_smooth_run(polys, radii, visits, ends, i))
	return result


## `poly` without vertices that repeat the one before (within DUPLICATE_M): the data has a few, and
## a repeated vertex would count as a node the run passes twice (a false junction).
static func _without_repeats(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in poly:
		if out.is_empty() or out[out.size() - 1].distance_to(p) > DUPLICATE_M:
			out.append(p)
	if out.size() < 2 and poly.size() >= 2:
		return poly
	return out


## One fillet of the bend prev -> p -> next with `radius`, metres: the arc points from where it
## leaves the incoming segment to where it joins the outgoing one, an even number of steps (so the
## middle is a point); just [p] when the bend is too slight or a segment has no length.
static func fillet(prev: Vector2, p: Vector2, next: Vector2, radius: float) -> PackedVector2Array:
	var len_in := prev.distance_to(p)
	var len_out := p.distance_to(next)
	if radius <= 0.0 or len_in < 1e-4 or len_out < 1e-4:
		return PackedVector2Array([p])
	var a := (p - prev) / len_in
	var b := (next - p) / len_out
	var turn := acos(clampf(a.dot(b), -1.0, 1.0))
	if turn < MIN_TURN:
		return PackedVector2Array([p])
	var reach := minf(len_in, len_out) * SEGMENT_SHARE
	var t := minf(radius * tan(turn * 0.5), reach)
	var r := t / tan(turn * 0.5)
	var side := 1.0 if a.cross(b) >= 0.0 else -1.0
	var start := p - a * t
	var centre := start + Vector2(-a.y, a.x) * side * r
	var steps := maxi(2, ceili(turn / MAX_ARC_STEP))
	steps += steps % 2
	var arc := PackedVector2Array()
	var spoke := start - centre
	for s in steps + 1:
		arc.append(centre + spoke.rotated(side * turn * s / steps))
	arc[steps] = p + b * t
	return arc


static func _smooth_run(
	polys: Array[PackedVector2Array],
	radii: PackedFloat32Array,
	visits: Dictionary,
	ends: Dictionary,
	run: int
) -> PackedVector2Array:
	var poly := polys[run]
	var n := poly.size()
	var radius := radii[run]
	if n < 2 or radius <= 0.0:
		return poly
	var out := PackedVector2Array()
	var joint_start := _joint_arc(polys, radii, visits, ends, run, false)
	if joint_start.size() > 1:
		out.append_array(joint_start.slice(joint_start.size() / 2))
	else:
		out.append(poly[0])
	for k in range(1, n - 1):
		if int(visits.get(key(poly[k]), 0)) & VISITS_MASK > 1:
			out.append(poly[k])
		else:
			out.append_array(fillet(poly[k - 1], poly[k], poly[k + 1], radius))
	var joint_end := _joint_arc(polys, radii, visits, ends, run, true)
	if joint_end.size() > 1:
		out.append_array(joint_end.slice(0, joint_end.size() / 2 + 1))
	else:
		out.append(poly[n - 1])
	# Two neighbouring fillets that each take half of their shared segment meet on one point.
	return _without_repeats(out)


## The arc across the node at the start (`last` false) or end of `run` when exactly two run ends of
## two runs meet there and nothing else passes through it, ordered along `run`; else empty.
static func _joint_arc(
	polys: Array[PackedVector2Array],
	radii: PackedFloat32Array,
	visits: Dictionary,
	ends: Dictionary,
	run: int,
	last: bool
) -> PackedVector2Array:
	var poly := polys[run]
	var at := poly[poly.size() - 1] if last else poly[0]
	var k := key(at)
	var list: Array = ends.get(k, [])
	if list.size() != 2 or int(visits.get(k, 0)) & VISITS_MASK != 2:
		return PackedVector2Array()
	var other: Vector2i = list[0] if (list[0] as Vector2i).x != run else list[1]
	if other.x == run or radii[other.x] <= 0.0:
		return PackedVector2Array()
	var other_poly := polys[other.x]
	var other_next := other_poly[other_poly.size() - 2] if other.y == 1 else other_poly[1]
	var mine_next := poly[poly.size() - 2] if last else poly[1]
	var radius := minf(radii[run], radii[other.x])
	# Built from the lower run id towards the higher one, so both runs get the same floats.
	var lower_next := mine_next if run < other.x else other_next
	var higher_next := other_next if run < other.x else mine_next
	var arc := fillet(lower_next, at, higher_next, radius)
	# Along `run`: its own side first at its end, last at its start.
	var mine_first := run < other.x
	if mine_first != last:
		arc.reverse()
	return arc
