class_name TownFenceLines
extends RefCounted
## The fences and walls around areas and schools (TASK-274f), one at a time and whole (TownFences
## keeps them). An area's border is its polygon moved a little inwards, further where a road or a
## house lies on it; it is open where something crosses, where a higher fence of a neighbour stands
## and at one gate towards the nearest road. A school has no grounds in the data: a rectangle around
## its buildings, each side moved back from roads and other buildings.

## The samples a side of a polygon is tried with, their distance and how many at most.
const PROBE_M := 4.0
const PROBES := 25
const GOOD_SHARE := 0.95
## Points looked at for the gate, then the step around the best.
const GATE_POINTS := 32
const STREETS: PackedInt32Array = [2, 3, 4, 5]
## A side of a school is moved back by this step.
const BACK_M := 1.0

var _fences: TownFences
var _rules: TownFenceRules
var _space: TownFenceSpace


func _init(fences: TownFences) -> void:
	_fences = fences
	_rules = fences.rules
	_space = TownFenceSpace.new(fences)


# --- borders ---


## The fence of border `n` of the index.
func border(n: int) -> Array[TownFences.Line]:
	var own := _fences.index.borders[n]
	var out: Array[TownFences.Line] = []
	var line := _fences.border_line(n)
	if line.size() < 4:
		return out
	var crowd := TownFenceCrowd.new()
	crowd.add_lines(_higher(n), _rules.shared_m, own.box)
	var none: Array[Vector2] = []
	var pieces := _space.cut(
		line, _rules.road_side_m, _rules.clear_m, none, _rules.min_piece_m, crowd
	)
	pieces = with_gate(line, pieces)
	for piece in pieces:
		var points := TownFences.part_of(line, piece.x, piece.y)
		out.append(TownFences.Line.new(points, own.style, TownFences.Kind.BORDER))
	return out


## The whole closed line the fence of border `n` is cut from, empty without one.
func moved(n: int) -> PackedVector2Array:
	var own := _fences.index.borders[n]
	var ring := simplified(own.area.rings[0], _rules.border_simplify_m)
	return _moved(ring, own) if ring.size() >= 3 else ring


## The lines of the neighbours that go before that of border `n`: of higher fences, or as high and
## of a lower number. Whole lines, whatever stands of them: where a neighbour's fence is open for a
## road or a gate this one is too, and no border has to be made before another.
func _higher(n: int) -> Array[TownFences.Line]:
	var index := _fences.index
	var mine := _rules.styles[index.borders[n].style].height_m
	var out: Array[TownFences.Line] = []
	var box := index.borders[n].box.grow(_rules.shared_m)
	for other in index.borders_in(box):
		if other == n:
			continue
		var style := index.borders[other].style
		var theirs := _rules.styles[style].height_m
		if theirs > mine or (theirs == mine and other < n):
			var line := _fences.border_line(other)
			if line.size() >= 4:
				out.append(TownFences.Line.new(line, style, TownFences.Kind.BORDER))
	return out


## A ring without its double points and the vertices nearer than `within` to the line between
## their neighbours; clockwise on the map (the inside to the right of every side).
static func simplified(ring: PackedVector2Array, within: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for p in ring:
		if points.is_empty() or p.distance_to(points[points.size() - 1]) > 0.1:
			points.append(p)
	if points.size() > 1 and points[0].distance_to(points[points.size() - 1]) <= 0.1:
		points.remove_at(points.size() - 1)
	var k := 0
	var kept := 0
	while points.size() > 3 and kept < points.size():
		var a := points[(k + points.size() - 1) % points.size()]
		var b := points[(k + 1) % points.size()]
		if Geometry2D.get_closest_point_to_segment(points[k], a, b).distance_to(points[k]) < within:
			points.remove_at(k)
			k = k % points.size()
			kept = 0
		else:
			k = (k + 1) % points.size()
			kept += 1
	var twice := 0.0
	for i in points.size():
		twice += (points[i] - points[0]).cross(points[(i + 1) % points.size()] - points[0])
	if twice < 0.0:
		points.reverse()
	return points


## The closed line of the fence: every side of the ring moved inwards until it is free.
func _moved(ring: PackedVector2Array, own: TownFenceIndex.Border) -> PackedVector2Array:
	var count := ring.size()
	var most := sqrt(own.m2) * _rules.border_shift_share
	var shifts := PackedFloat32Array()
	for k in count:
		shifts.append(_shift_of(ring[k], ring[(k + 1) % count], most))
	for k in count:
		if ring[k].distance_to(ring[(k + 1) % count]) < _rules.border_short_side_m:
			shifts[k] = maxf(shifts[(k + count - 1) % count], shifts[(k + 1) % count])
	var out := PackedVector2Array()
	for k in count:
		_add_corner(out, ring, shifts, k)
	out.append(out[0])
	return out


## How far the side from `a` to `b` goes inwards: the least shift that is free nearly everywhere,
## else the best one.
func _shift_of(a: Vector2, b: Vector2, most: float) -> float:
	var length := a.distance_to(b)
	var inwards := TownFences.out_of((b - a) / length, 1)
	var probes := clampi(ceili(length / PROBE_M), 1, PROBES)
	var best := _rules.border_shifts_m[0]
	var good := -1
	for shift in _rules.border_shifts_m:
		if shift > maxf(most, _rules.border_shifts_m[0]):
			break
		var free := 0
		for n in probes:
			var p := a.lerp(b, (n + 0.5) / probes) + inwards * shift
			if _space.slack(p, _rules.road_side_m, _rules.clear_m) >= 0.0:
				free += 1
		# Further in only for something worth it: a fifth more of the side.
		if good < 0 or free > good + probes / 5.0:
			good = free
			best = shift
		if free >= probes * GOOD_SHARE:
			break
	return best


## Appends the corner `k` of the moved ring: where its two moved sides meet, or the end of one and
## the beginning of the other where they meet too far away.
static func _add_corner(
	out: PackedVector2Array, ring: PackedVector2Array, shifts: PackedFloat32Array, k: int
) -> void:
	var count := ring.size()
	var before := (k + count - 1) % count
	var p := ring[k]
	var to_here := (p - ring[before]).normalized()
	var on := (ring[(k + 1) % count] - p).normalized()
	var a := p + TownFences.out_of(to_here, 1) * shifts[before]
	var b := p + TownFences.out_of(on, 1) * shifts[k]
	var meet: Variant = Geometry2D.line_intersects_line(a, to_here, b, on)
	var reach := 2.5 * maxf(shifts[before], shifts[k])
	if meet != null and (meet as Vector2).distance_to(p) <= reach:
		out.append(meet)
	else:
		out.append(a)
		if a.distance_to(b) > 0.05:
			out.append(b)


## `pieces` of the closed `line` with a gate where they come nearest to a road.
func with_gate(line: PackedVector2Array, pieces: Array[Vector2]) -> Array[Vector2]:
	var total := 0.0
	for piece in pieces:
		total += piece.y - piece.x
	if total <= _rules.gate_m:
		return pieces
	var packed := ScatterPolyline.packed(line)
	var best := INF
	var at := pieces[0].x
	var longest := 0.0
	for piece in pieces:
		if piece.y - piece.x > longest and best == INF:
			longest = piece.y - piece.x
			at = (piece.x + piece.y) * 0.5
		var steps := maxi(ceili((piece.y - piece.x) / total * GATE_POINTS), 1)
		for n in steps:
			var s := lerpf(piece.x, piece.y, (n + 0.5) / steps)
			var p := ScatterPolyline.point_at(packed, s)
			var reach := minf(best, _rules.gate_reach_m)
			var road := _fences.index.nearest(Vector2(p.x, p.y), reach, STREETS)
			if not road.is_empty() and float(road[3]) < best - 0.5:
				best = road[3]
				at = s
	var half := _rules.gate_m * 0.5
	var gates: Array[Vector2] = [Vector2(at - half, at + half)]
	# The line is closed: a gate at its first point goes on before its last.
	var length := packed[packed.size() - 1].z
	if at < half:
		gates.append(Vector2(at - half + length, length))
	elif at > length - half:
		gates.append(Vector2(0.0, at + half - length))
	return TownFenceSpace.without(pieces, gates, _rules.min_piece_m)


# --- schools ---


## The fence of the school `n` of the index.
func school(n: int) -> Array[TownFences.Line]:
	var out: Array[TownFences.Line] = []
	var members := _fences.index.schools[n]
	var footprints := _fences.town.footprints
	var points := PackedVector2Array()
	var along := Vector2.RIGHT
	var largest := 0.0
	for i in members:
		var ring: PackedVector2Array = footprints.rings(i)[0]
		points.append_array(ring)
		if footprints.bounds(i).get_area() > largest:
			largest = footprints.bounds(i).get_area()
			along = _longest_side(ring)
	# The buildings' extent in the frame of the largest one's longest side.
	var across := along.orthogonal()
	var lo := Vector2(INF, INF)
	var hi := -lo
	for p in points:
		var at := Vector2(p.dot(along), p.dot(across))
		lo = lo.min(at)
		hi = hi.max(at)
	var core := Rect2(lo, hi - lo)
	var room := PackedFloat32Array()
	var frame := Transform2D(along, across, Vector2.ZERO)
	for side in 4:
		room.append(_side_room(core, frame, side, members))
	var grounds := core.grow_individual(room[3], room[0], room[1], room[2])
	var line := PackedVector2Array()
	for corner: Vector2 in [Vector2.ZERO, Vector2(1, 0), Vector2.ONE, Vector2(0, 1), Vector2.ZERO]:
		line.append(frame * (grounds.position + grounds.size * corner))
	var gaps := _closed_sides(room, grounds.size)
	var box := _fences.index.school_boxes[n]
	var crowd := TownFenceCrowd.new()
	crowd.add_lines(_fences.lines_in(box, TownFences.Kind.SCHOOL), _rules.shared_m, box)
	var pieces := _space.cut(
		line, _rules.road_side_m, _rules.clear_m, gaps, _rules.min_piece_m, crowd
	)
	pieces = pieces.filter(func(piece: Vector2) -> bool: return _reached(line, piece, core, frame))
	var total := 0.0
	for piece in pieces:
		total += piece.y - piece.x
	if total < _rules.school_min_share * 2.0 * (grounds.size.x + grounds.size.y):
		return out
	for piece in with_gate(line, pieces):
		var part := TownFences.part_of(line, piece.x, piece.y)
		out.append(TownFences.Line.new(part, _rules.school_style, TownFences.Kind.SCHOOL))
	return out


static func _longest_side(ring: PackedVector2Array) -> Vector2:
	var best := Vector2.RIGHT
	var length := 0.0
	for k in ring.size():
		var side := ring[(k + 1) % ring.size()] - ring[k]
		if side.length() > length:
			length = side.length()
			best = side / length
	return best


## Metres the side `side` (0 top, 1 right, 2 bottom, 3 left of the core in its frame) may stand off
## the buildings: outwards until too much of it is blocked.
func _side_room(core: Rect2, frame: Transform2D, side: int, members: PackedInt32Array) -> float:
	var corners: Array[Vector2] = [
		core.position,
		Vector2(core.end.x, core.position.y),
		core.end,
		Vector2(core.position.x, core.end.y)
	]
	var outs: Array[Vector2] = [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]
	var a := corners[side]
	var b := corners[(side + 1) % 4]
	var probes := clampi(ceili(a.distance_to(b) / PROBE_M), 2, PROBES)
	var off := 0.0
	while off < _rules.school_off_m:
		var next := minf(off + BACK_M, _rules.school_off_m)
		var free := 0
		for n in probes:
			var p := frame * (a.lerp(b, (n + 0.5) / probes) + outs[side] * next)
			if _open_for(p, members):
				free += 1
		if free < probes * _rules.school_clear_share:
			break
		off = next
	return off


## Whether `p` is free of roads, water, railways and the buildings that are not of the school.
func _open_for(p: Vector2, members: PackedInt32Array) -> bool:
	if _space.slack(p, _rules.road_side_m, _rules.clear_m) >= 0.0:
		return true
	if _space.road_room(p) < _rules.road_side_m:
		return false
	var footprints := _fences.town.footprints
	for i in members:
		if footprints.signed_distance_to(i, p) < _rules.clear_m:
			return true
	return false


## The stretches of the rectangle's line whose side has too little room for a fence.
func _closed_sides(room: PackedFloat32Array, size: Vector2) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var at := 0.0
	for side in 4:
		var length := size.x if side % 2 == 0 else size.y
		if room[side] < _rules.school_room_m:
			out.append(Vector2(at, at + length))
		at += length
	return out


## Whether nothing paved lies between the buildings and the middle of `piece`: a corner cut off by
## a road is not part of the grounds.
func _reached(line: PackedVector2Array, piece: Vector2, core: Rect2, frame: Transform2D) -> bool:
	var packed := ScatterPolyline.packed(line)
	for share: float in [0.1, 0.5, 0.9]:
		var at := ScatterPolyline.point_at(packed, lerpf(piece.x, piece.y, share))
		var p := Vector2(at.x, at.y)
		var local := frame.affine_inverse() * p
		var inner := frame * local.clamp(core.position, core.end)
		var steps := ceili(p.distance_to(inner) / BACK_M)
		for n in steps:
			if _space.road_room(p.lerp(inner, float(n) / steps)) < 0.0:
				return false
	return true
