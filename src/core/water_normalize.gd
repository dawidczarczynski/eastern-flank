class_name WaterNormalize
extends RefCounted
## Normalises the water bodies of the data (TASK-229, ADR 0034 addendum) right after they are read,
## before anything else uses them. OSM draws the same water more than once: a lake as a multipolygon
## and again as `natural=water` inside it, a lake and the wider water area round it, a river area
## running into a lake (Suwalki theatre: 8 overlapping lake pairs sharing 2.7 km2, three with levels
## 0.3 m+ apart). Overlapping bodies made two surfaces at two levels over one water and confused
## every "which water is this point in" question. So:
##  - lakes that overlap are one lake: the union of their outlines at the level of the largest;
##    an island stays land unless another of the lakes covers it;
##  - river areas that overlap are one area;
##  - a river area ends at a lake (a lake's water is the lake's): it is cut by every lake.
## Pure and deterministic.

## Overlaps smaller than this (m2) are slivers of digitising, not shared water.
const MIN_OVERLAP_M2 := 1.0
## Pieces smaller than this (m2) left by a cut are dropped.
const MIN_PIECE_M2 := 4.0


## Normalises `net.bodies` in place; returns how many bodies were merged into others or cut.
static func bodies(net: WaterNetwork) -> int:
	var changed := 0
	for kind: int in [WaterGeometry.PolygonKind.STILL, WaterGeometry.PolygonKind.RIVER]:
		changed += _merge_overlapping(net, kind)
	changed += _cut_areas_by_lakes(net)
	return changed


## Merges every group of overlapping bodies of `kind`; returns how many bodies went.
static func _merge_overlapping(net: WaterNetwork, kind: int) -> int:
	var members: Array[int] = []
	for b in net.bodies.size():
		if net.bodies[b].kind == kind:
			members.append(b)
	var parent := {}
	for b in members:
		parent[b] = b
	for i in members.size():
		for j in range(i + 1, members.size()):
			var a := net.bodies[members[i]]
			var c := net.bodies[members[j]]
			if not a.box.intersects(c.box) or _overlap(a.rings[0], c.rings[0]) < MIN_OVERLAP_M2:
				continue
			parent[_root(parent, members[j])] = _root(parent, members[i])
	var groups := {}
	for b in members:
		var root := _root(parent, b)
		var list: Array = groups.get(root, [])
		list.append(b)
		groups[root] = list
	var gone := {}
	for root: int in groups:
		var group: Array = groups[root]
		if group.size() < 2:
			continue
		var merged := _merged(net, group)
		if merged == null:
			continue
		net.bodies[group[0]] = merged
		for k in range(1, group.size()):
			gone[group[k]] = true
	if gone.is_empty():
		return 0
	var kept: Array[WaterNetwork.Body] = []
	for b in net.bodies.size():
		if not gone.has(b):
			kept.append(net.bodies[b])
	net.bodies = kept
	return gone.size()


## One body of the bodies `group` (indices, ascending): the union of their outlines with the
## islands no other member covers, the level and id of the largest. Null when the union fails.
static func _merged(net: WaterNetwork, group: Array) -> WaterNetwork.Body:
	var largest: WaterNetwork.Body = null
	var largest_area := -1.0
	var outer := PackedVector2Array()
	var holes: Array[PackedVector2Array] = []
	for b: int in group:
		var body := net.bodies[b]
		var area := _area(body.rings[0])
		if area > largest_area:
			largest_area = area
			largest = body
		if outer.is_empty():
			outer = _ccw(body.rings[0])
			continue
		var parts := Geometry2D.merge_polygons(outer, _ccw(body.rings[0]))
		var next := _largest(parts)
		if next.is_empty():
			return null
		outer = next
		for part in parts:
			if Geometry2D.is_polygon_clockwise(part):
				holes.append(part)  # land enclosed by the union (between the two outlines)
	for b: int in group:
		for ri in range(1, net.bodies[b].rings.size()):
			var island := _ccw(net.bodies[b].rings[ri])
			var pieces: Array[PackedVector2Array] = [island]
			for other: int in group:
				if other == b:
					continue
				var left: Array[PackedVector2Array] = []
				for piece in pieces:
					for rest in Geometry2D.clip_polygons(piece, _ccw(net.bodies[other].rings[0])):
						if (
							not Geometry2D.is_polygon_clockwise(rest)
							and _area(rest) >= MIN_PIECE_M2
						):
							left.append(rest)
				pieces = left
			holes.append_array(pieces)
	var body := WaterNetwork.Body.new()
	body.id = largest.id
	body.kind = largest.kind
	body.level = largest.level
	body.rings = [outer]
	for hole in holes:
		if _area(hole) >= MIN_PIECE_M2:
			body.rings.append(hole)
	body.box = _box(outer)
	return body


## Cuts every river area by every lake it overlaps (a piece per part left); returns how many areas
## were cut.
static func _cut_areas_by_lakes(net: WaterNetwork) -> int:
	var cut := 0
	var out: Array[WaterNetwork.Body] = []
	for body in net.bodies:
		if body.kind != WaterGeometry.PolygonKind.RIVER:
			out.append(body)
			continue
		var pieces: Array[PackedVector2Array] = [_ccw(body.rings[0])]
		var touched := false
		for lake in net.bodies:
			if lake.kind != WaterGeometry.PolygonKind.STILL or not lake.box.intersects(body.box):
				continue
			if _overlap(body.rings[0], lake.rings[0]) < MIN_OVERLAP_M2:
				continue
			touched = true
			var left: Array[PackedVector2Array] = []
			for piece in pieces:
				for rest in Geometry2D.clip_polygons(piece, _ccw(lake.rings[0])):
					if not Geometry2D.is_polygon_clockwise(rest) and _area(rest) >= MIN_PIECE_M2:
						left.append(rest)
			pieces = left
		if not touched:
			out.append(body)
			continue
		cut += 1
		for piece in pieces:
			var part := WaterNetwork.Body.new()
			part.id = body.id
			part.kind = body.kind
			part.level = body.level
			part.rings = [piece]
			for ri in range(1, body.rings.size()):
				if WaterGeom.inside(body.rings[ri][0], [piece]):
					part.rings.append(body.rings[ri])
			part.box = _box(piece)
			out.append(part)
	net.bodies = out
	return cut


static func _root(parent: Dictionary, b: int) -> int:
	while parent[b] != b:
		parent[b] = parent[parent[b]]
		b = parent[b]
	return b


static func _overlap(a: PackedVector2Array, b: PackedVector2Array) -> float:
	var total := 0.0
	for part in Geometry2D.intersect_polygons(_ccw(a), _ccw(b)):
		if not Geometry2D.is_polygon_clockwise(part):
			total += _area(part)
	return total


static func _largest(polygons: Array[PackedVector2Array]) -> PackedVector2Array:
	var best := PackedVector2Array()
	var best_area := 0.0
	for p in polygons:
		if Geometry2D.is_polygon_clockwise(p):
			continue
		var area := _area(p)
		if area > best_area:
			best_area = area
			best = p
	return best


static func _ccw(ring: PackedVector2Array) -> PackedVector2Array:
	if not Geometry2D.is_polygon_clockwise(ring):
		return ring
	var copy := ring.duplicate()
	copy.reverse()
	return copy


static func _area(ring: PackedVector2Array) -> float:
	var total := 0.0
	for i in ring.size():
		total += ring[i].cross(ring[(i + 1) % ring.size()])
	return absf(total) * 0.5


static func _box(ring: PackedVector2Array) -> Rect2:
	var box := Rect2(ring[0], Vector2.ZERO)
	for p in ring:
		box = box.expand(p)
	return box
