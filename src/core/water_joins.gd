class_name WaterJoins
extends RefCounted
## How rivers meet lakes in a WaterNetwork (TASK-223h, ADR 0034 decisions 1, 2), before the surface
## is solved: a reach drawn across a lake is split at the shores (the part inside the lake goes, its
## water is the lake's), and a reach end that stops short of a lake or pond - no confluence, within
## `lake_snap_m` of the shore - is extended to the shore, so WaterProfile pins it to the lake level
## as an inflow / outflow. Pure and deterministic.

## A piece of a split reach shorter than this (metres) is dropped; one that leaves a lake and
## returns to the same lake (a notch in the shore) when shorter than SAME_LAKE_PIECE_M.
const MIN_PIECE_M := 1.0
const SAME_LAKE_PIECE_M := 20.0
## An end this close to a shore (metres) already lies on it.
const ON_SHORE_M := 0.5


## Splits every reach of `net` at the shores of the lakes it crosses (`net`'s bodies indexed).
static func split_at_lakes(net: WaterNetwork) -> void:
	var out: Array[WaterNetwork.Reach] = []
	for reach in net.reaches:
		out.append_array(_split(net, reach))
	net.reaches = out


## Extends the reach ends that stop short of a lake to its shore (`net`'s reaches and bodies
## indexed); returns how many ends moved.
static func snap_ends(net: WaterNetwork, s: WaterNetworkSettings) -> int:
	var plans: Array[Dictionary] = []
	for r in net.reaches.size():
		var reach := net.reaches[r]
		var n := reach.points.size()
		if n < 2:
			continue  # no direction to extend along
		for at_start: bool in [true, false]:
			var p := reach.points[0] if at_start else reach.points[n - 1]
			var q := reach.points[1] if at_start else reach.points[n - 2]
			var shore := _shore_for(net, r, p, (p - q).normalized(), s)
			if not is_nan(shore.x):
				plans.append({"reach": r, "at_start": at_start, "point": shore})
	for plan in plans:
		_extend(net.reaches[plan["reach"]], plan["at_start"], plan["point"])
	return plans.size()


## The shore point an end at `p` (flowing out along `direction`) is extended to, NAN when it is
## joined already (on a lake, or on another reach) or no lake lies within `lake_snap_m`. Straight
## ahead when that hits a lake no farther than twice the shortest way to a shore, else the shortest
## way.
static func _shore_for(
	net: WaterNetwork, r: int, p: Vector2, direction: Vector2, s: WaterNetworkSettings
) -> Vector2:
	var none := Vector2(NAN, NAN)
	if s.lake_snap_m <= 0.0 or not net.nearest_body(p, ON_SHORE_M).is_empty():
		return none
	if not net.nearest_reach(p, s.join_m, r).is_empty():
		return none
	var nearest := net.nearest_body(p, s.lake_snap_m)
	if nearest.is_empty():
		return none
	var shortest := float(nearest["distance"])
	var tip := p + direction * s.lake_snap_m
	var box := Rect2(p, Vector2.ZERO).expand(tip)
	var best_t := INF
	for body in net.bodies:
		if body.kind != WaterGeometry.PolygonKind.STILL or not body.box.intersects(box, true):
			continue
		var intervals := WaterGeom.segment_intervals(p, tip, body.rings)
		if not intervals.is_empty():
			best_t = minf(best_t, intervals[0])
	if best_t < INF and best_t * s.lake_snap_m <= 2.0 * shortest:
		return p.lerp(tip, best_t)
	return nearest["point"]


static func _extend(reach: WaterNetwork.Reach, at_start: bool, point: Vector2) -> void:
	if at_start:
		reach.points.insert(0, point)
		reach.width.insert(0, reach.width[0])
		reach.width_source.insert(0, reach.width_source[0])
	else:
		reach.points.append(point)
		reach.width.append(reach.width[reach.width.size() - 1])
		reach.width_source.append(reach.width_source[reach.width_source.size() - 1])
	_measure(reach)


static func _measure(reach: WaterNetwork.Reach) -> void:
	reach.along = PackedFloat32Array([0.0])
	for i in range(1, reach.points.size()):
		reach.along.append(reach.along[i - 1] + reach.points[i].distance_to(reach.points[i - 1]))


## The dry pieces of `reach`: the line with a vertex added at every shore crossing, cut where a
## segment lies in a lake. The reach itself when it crosses none.
static func _split(net: WaterNetwork, reach: WaterNetwork.Reach) -> Array[WaterNetwork.Reach]:
	var points := PackedVector2Array([reach.points[0]])
	var widths := PackedFloat32Array([reach.width[0]])
	var sources := PackedByteArray([reach.width_source[0]])
	var shores := PackedInt32Array([-1])  # per point of `points`: the lake whose shore it is on, or -1
	var wet := PackedByteArray()  # per segment of `points`: 1 = in a lake
	var any_wet := false
	for i in reach.points.size() - 1:
		var a := reach.points[i]
		var b := reach.points[i + 1]
		var crossings := _shore_crossings(net, a, b)
		var cuts := PackedFloat32Array()
		var lakes := PackedInt32Array()
		for k in range(0, crossings.size(), 2):
			cuts.append(crossings[k])
			lakes.append(int(crossings[k + 1]))
		cuts.append(1.0)
		lakes.append(-1)
		var previous := 0.0
		for c in cuts.size():
			var t := cuts[c]
			if t - previous < 1e-6:
				continue
			var in_lake := net.body_at(a.lerp(b, (previous + t) * 0.5), true) >= 0
			any_wet = any_wet or in_lake
			wet.append(1 if in_lake else 0)
			points.append(a.lerp(b, t))
			widths.append(lerpf(reach.width[i], reach.width[i + 1], t))
			sources.append(reach.width_source[i if t < 0.5 else i + 1])
			shores.append(lakes[c])
			previous = t
	if not any_wet:
		return [reach] as Array[WaterNetwork.Reach]
	var pieces: Array[WaterNetwork.Reach] = []
	var k := 0
	while k < wet.size():
		if wet[k] == 1:
			k += 1
			continue
		var first := k
		while k < wet.size() and wet[k] == 0:
			k += 1
		var piece := WaterNetwork.Reach.new()
		piece.id = reach.id
		piece.start = reach.start
		piece.reach_class = reach.reach_class
		piece.name = reach.name
		piece.intermittent = reach.intermittent
		piece.points = points.slice(first, k + 1)
		piece.width = widths.slice(first, k + 1)
		piece.width_source = sources.slice(first, k + 1)
		_measure(piece)
		var notch := shores[first] >= 0 and shores[first] == shores[k]
		if piece.length() >= (SAME_LAKE_PIECE_M if notch else MIN_PIECE_M):
			pieces.append(piece)
	return pieces


## Where segment `a`-`b` crosses the shore of a lake or pond: pairs (t, body index) flattened,
## 0 < t < 1 ascending.
static func _shore_crossings(net: WaterNetwork, a: Vector2, b: Vector2) -> PackedFloat32Array:
	var box := Rect2(a, Vector2.ZERO).expand(b)
	var found: Array[Vector2] = []
	for i in net.bodies.size():
		var body := net.bodies[i]
		if body.kind != WaterGeometry.PolygonKind.STILL or not body.box.intersects(box, true):
			continue
		for t in WaterGeom.segment_intervals(a, b, body.rings):
			if t > 0.0 and t < 1.0:
				found.append(Vector2(t, i))
	found.sort()
	var out := PackedFloat32Array()
	for f in found:
		out.append(f.x)
		out.append(f.y)
	return out
