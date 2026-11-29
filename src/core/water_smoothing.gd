class_name WaterSmoothing
extends RefCounted
## One smoothing of the lines of a WaterNetwork (TASK-223e playtest 2, ADR 0034 decision 4): reach
## centre lines and lake / pond shore rings of the data are polylines simplified at a few metres
## (OSM), so a shoreline drawn from them shows corners. After the network is built every reach and
## ring is resampled once along a Catmull-Rom curve through its data points, so every consumer
## (reach mesh, WaterField, terrain conditioning, banks, belts, shore fields) reads the same
## smooth line. Positions of the data points stay (the curve passes through them), so junctions,
## ends on shores do not move; the new vertices take per-vertex values (surface, width, bed depth,
## bank heights and steepness, current) interpolated linearly by curve length, so a surface never
## rises downstream (cut-bank flags: the nearer data vertex). A crossing of the data lies beside
## the smoothed line, not on it: consumers project it onto the line (WaterBridges). Pure and
## deterministic.

const CORNER_DEG := 45.0
const FLAT_DEG := 1.0


## Resamples every shore ring of `net` in place (before the joins snap reach ends to the shores,
## so the ends sit on the smooth shore; the caller indexes the bodies afterwards).
static func smooth_rings(net: WaterNetwork, settings: WaterNetworkSettings) -> void:
	for body in net.bodies:
		for i in body.rings.size():
			body.rings[i] = smooth_ring(
				body.rings[i], settings.smooth_ring_step_m, settings.smooth_ring_max
			)
		body.box = Rect2(body.rings[0][0], Vector2.ZERO)
		for p in body.rings[0]:
			body.box = body.box.expand(p)


## Resamples every reach of `net` in place (after the profile and the banks are solved on the
## data points; the caller re-indexes the reaches).
static func smooth_reaches(net: WaterNetwork, settings: WaterNetworkSettings) -> void:
	for reach in net.reaches:
		_smooth_reach(reach, settings)


## `ring` (closed, implicit last-to-first edge) with every edge split into pieces of about
## `step_m` (at most `max_pieces`) on the Catmull-Rom curve through the ring's points.
static func smooth_ring(
	ring: PackedVector2Array, step_m: float, max_pieces: int
) -> PackedVector2Array:
	var n := ring.size()
	if n < 3 or step_m <= 0.0:
		return ring
	var out := PackedVector2Array()
	for i in n:
		var p1 := ring[i]
		var p2 := ring[(i + 1) % n]
		var control := _controls(ring[(i + n - 1) % n], p1, p2, ring[(i + 2) % n])
		var length := p1.distance_to(p2)
		var pieces := 1
		if not control["straight"]:
			pieces = clampi(ceili(length / step_m), 2 if length > 3.0 else 1, max_pieces)
		for k in pieces:
			out.append(catmull_rom(control["p0"], p1, p2, control["p3"], float(k) / pieces))
	return out


## Centripetal Catmull-Rom point between `p1` and `p2` (t 0..1): passes through the points and,
## unlike the uniform curve, never loops or overshoots next to a short edge (Barry-Goldman form).
static func catmull_rom(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t0 := 0.0
	var t1 := t0 + maxf(p0.distance_to(p1), 1e-3) ** 0.5
	var t2 := t1 + maxf(p1.distance_to(p2), 1e-3) ** 0.5
	var t3 := t2 + maxf(p2.distance_to(p3), 1e-3) ** 0.5
	var u := lerpf(t1, t2, t)
	var a1 := p0.lerp(p1, (u - t0) / (t1 - t0))
	var a2 := p1.lerp(p2, (u - t1) / (t2 - t1))
	var a3 := p2.lerp(p3, (u - t2) / (t3 - t2))
	var b1 := a1.lerp(a2, (u - t0) / (t2 - t0))
	var b2 := a2.lerp(a3, (u - t1) / (t3 - t1))
	return b1.lerp(b2, (u - t1) / (t2 - t1))


## The control points of the edge p1-p2 with neighbours p0, p3: a corner (a turn over CORNER_DEG)
## is kept, the curve leaves it along the edge (the neighbour is replaced by the edge's own
## continuation), so a polygon with real corners keeps its straight sides; "straight" is set
## when the edge and both its neighbours are nearly collinear (nothing to smooth).
static func _controls(
	p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, corner_deg := CORNER_DEG
) -> Dictionary:
	var turn_a := _turn(p0, p1, p2)
	var turn_b := _turn(p1, p2, p3)
	if turn_a > corner_deg:
		p0 = 2.0 * p1 - p2
		turn_a = 0.0
	if turn_b > corner_deg:
		p3 = 2.0 * p2 - p1
		turn_b = 0.0
	return {"p0": p0, "p3": p3, "straight": turn_a < FLAT_DEG and turn_b < FLAT_DEG}


## Turn at `b` of the path a-b-c, degrees (0 for a degenerate edge).
static func _turn(a: Vector2, b: Vector2, c: Vector2) -> float:
	var u := b - a
	var v := c - b
	if u.length_squared() < 1e-9 or v.length_squared() < 1e-9:
		return 0.0
	return rad_to_deg(absf(u.angle_to(v)))


static func _smooth_reach(reach: WaterNetwork.Reach, settings: WaterNetworkSettings) -> void:
	var n := reach.points.size()
	if n < 2 or settings.smooth_reach_step_m <= 0.0:
		return
	# (segment, t) of every new vertex; the last data point closes the list.
	var seg := PackedInt32Array()
	var ts := PackedFloat32Array()
	var points := PackedVector2Array()
	for i in n - 1:
		var p1 := reach.points[i]
		var p2 := reach.points[i + 1]
		# A reach has no polygon sides to keep: corners are rounded too.
		var control := _controls(
			reach.points[maxi(i - 1, 0)], p1, p2, reach.points[mini(i + 2, n - 1)], 180.0
		)
		var p0: Vector2 = control["p0"]
		var p3: Vector2 = control["p3"]
		var pieces := 1
		if not control["straight"]:
			pieces = clampi(
				ceili(p1.distance_to(p2) / settings.smooth_reach_step_m),
				1,
				settings.smooth_reach_max
			)
		# Values are interpolated by the share of the curve's length, so the gradient of the
		# surface stays even along a segment (a curve is not walked at a constant speed).
		var first := points.size()
		for k in pieces:
			seg.append(i)
			ts.append(0.0)
			points.append(catmull_rom(p0, p1, p2, p3, float(k) / pieces))
		var total := 0.0
		for k in range(first + 1, points.size()):
			total += points[k].distance_to(points[k - 1])
		total += points[points.size() - 1].distance_to(p2)
		var run := 0.0
		for k in range(first + 1, points.size()):
			run += points[k].distance_to(points[k - 1])
			ts[k] = run / maxf(total, 1e-6)
	seg.append(n - 2)
	ts.append(1.0)
	points.append(reach.points[n - 1])
	var count := points.size()
	reach.width = _resampled(reach.width, seg, ts, n)
	reach.surface = _resampled(reach.surface, seg, ts, n)
	reach.bed_depth = _resampled(reach.bed_depth, seg, ts, n)
	reach.bank_height_left = _resampled(reach.bank_height_left, seg, ts, n)
	reach.bank_height_right = _resampled(reach.bank_height_right, seg, ts, n)
	reach.bank_steepness_left = _resampled(reach.bank_steepness_left, seg, ts, n)
	reach.bank_steepness_right = _resampled(reach.bank_steepness_right, seg, ts, n)
	reach.current = _resampled(reach.current, seg, ts, n)
	reach.width_source = _picked(reach.width_source, seg, ts, n)
	reach.cut_bank_left = _picked(reach.cut_bank_left, seg, ts, n)
	reach.cut_bank_right = _picked(reach.cut_bank_right, seg, ts, n)
	reach.points = points
	var along := PackedFloat32Array([0.0])
	for i in range(1, count):
		along.append(along[i - 1] + points[i].distance_to(points[i - 1]))
	reach.along = along


static func _resampled(
	values: PackedFloat32Array, seg: PackedInt32Array, ts: PackedFloat32Array, n: int
) -> PackedFloat32Array:
	if values.size() != n:
		return values
	var out := PackedFloat32Array()
	for k in seg.size():
		out.append(lerpf(values[seg[k]], values[seg[k] + 1], ts[k]))
	return out


static func _picked(
	values: PackedByteArray, seg: PackedInt32Array, ts: PackedFloat32Array, n: int
) -> PackedByteArray:
	if values.size() != n:
		return values
	var out := PackedByteArray()
	for k in seg.size():
		out.append(values[seg[k] + (1 if ts[k] >= 0.5 else 0)])
	return out
