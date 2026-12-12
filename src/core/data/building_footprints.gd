class_name BuildingFootprints
extends RefCounted
## Where the real buildings stand on the ground (TASK-195b, ADR 0043): a read-only footprint query
## over one BuildingGeometry (`HexGrid.buildings()`, `TacticalLayer.buildings_in`,
## `RegionBuildings.cut`), in the geometry's frame (metres, Vector2(x east, z south)). Pure core,
## for the vegetation mask of the presentation and later unit placement / navigation (TASK-254,
## TASK-263, TASK-206).
##
## A building's footprint is its outer ring minus its holes (courtyards); a point structure
## (FLAG_POINT, a `man_made` node) is a disc of `point_radius_m` around its anchor (by type: silos
## and tanks 4 m, water towers 4 m, towers 2 m, chimneys 1.5 m, anything else 4 m). "Within margin
## m" = the closed footprint grown by m: inside the outer ring or within m of it, but not inside a
## hole farther than m from the hole's ring.
##
## API (building indices are the geometry's indices):
## - `contains(point, margin_m) -> bool`: the point is in some footprint grown by `margin_m`.
## - `overlaps_rect(rect, margin_m) -> bool` / `in_rect(rect, margin_m) -> PackedInt32Array`: the
##   rect touches a footprint grown by `margin_m` (exact distance, not bounds); indices ascending.
## - `signed_distance(point, max_m) -> float`: metres from the point to the nearest footprint
##   boundary, negative inside a footprint, positive outside (in a courtyard: the distance to the
##   hole's ring), capped at `max_m` (only buildings within `max_m` are looked at);
##   `contains(p, m) == (signed_distance(p, m + e) <= m)`.
## - For rasterising (the presentation mask): `candidates(rect) -> PackedInt32Array` (buildings
##   whose bounds touch the rect, from the cell index, ascending), `bounds(i)` (outer ring or disc
##   bounds), `rings(i)`, `is_point(i)`, `anchor(i)`, `point_radius_m(i)`,
##   `signed_distance_to(i, point)` (one building) and `count()`.
## Index: uniform CELL_M cells, each listing the buildings whose bounds touch it (CSR arrays).
## Thread-safe after `_init`: queries only read packed arrays and allocate nothing shared; the
## answers are deterministic (no state, no randomness).

const CELL_M := 64.0
## Disc radius of a point structure by BuildingTags type name; DEFAULT_POINT_RADIUS_M otherwise.
## Mirrors the round masses of BuildingExtras (silo 4 m, tower 2 m, stack 1.5 m, water tower tank
## 2 x tower).
const DEFAULT_POINT_RADIUS_M := 4.0
const POINT_RADII_M := {
	"silo": 4.0,
	"storage_tank": 4.0,
	"slurry_tank": 4.0,
	"digester": 4.0,
	"tower": 2.0,
	"water_tower": 4.0,
	"chimney": 1.5,
}

var _count := 0
var _points := PackedVector2Array()
var _ring_sizes := PackedInt32Array()
var _ring_counts := PackedInt32Array()
## First ring of each building and first point of each ring.
var _first_ring := PackedInt32Array()
var _first_point := PackedInt32Array()
## 0 for a footprint, else the disc radius of the point structure.
var _radius := PackedFloat32Array()
## Bounds per building: min x, min z, max x, max z.
var _box := PackedFloat32Array()
## Cell range per building: x0, z0, x1, z1 (inclusive).
var _cells := PackedInt32Array()
## Cell -> slot; slot `s` lists `_items[_cell_start[s] .. _cell_start[s + 1])`.
var _slot := {}
var _cell_start := PackedInt32Array()
var _items := PackedInt32Array()


func _init(geometry: BuildingGeometry = null) -> void:
	if geometry == null or not geometry.has_data() or geometry.problem() != "":
		return
	_count = geometry.count()
	_points = geometry.points
	_ring_sizes = geometry.ring_sizes
	_ring_counts = geometry.ring_counts
	_fill_starts()
	_fill_bounds(geometry)
	_fill_cells()


## The disc radius of a point structure of type id `type_id`.
static func point_radius_for(type_id: int) -> float:
	var name := BuildingTags.shipped().type_name(type_id)
	return float(POINT_RADII_M.get(name, DEFAULT_POINT_RADIUS_M))


func count() -> int:
	return _count


func is_point(index: int) -> bool:
	return _radius[index] > 0.0


## Disc radius of a point structure (0 for a footprint).
func point_radius_m(index: int) -> float:
	return _radius[index]


func anchor(index: int) -> Vector2:
	return _points[_first_point[_first_ring[index]]]


## Bounds of the outer ring (of the disc for a point structure).
func bounds(index: int) -> Rect2:
	var k := index * 4
	return Rect2(_box[k], _box[k + 1], _box[k + 2] - _box[k], _box[k + 3] - _box[k + 1])


## The outer ring first, then the holes (one vertex for a point structure).
func rings(index: int) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var ring := _first_ring[index]
	for r in _ring_counts[index]:
		var first := _first_point[ring + r]
		out.append(_points.slice(first, first + _ring_sizes[ring + r]))
	return out


func contains(point: Vector2, margin_m: float) -> bool:
	if _count == 0:
		return false
	var x0 := _cell_of(point.x - margin_m)
	var x1 := _cell_of(point.x + margin_m)
	var z0 := _cell_of(point.y - margin_m)
	var z1 := _cell_of(point.y + margin_m)
	for cz in range(z0, z1 + 1):
		for cx in range(x0, x1 + 1):
			var slot: int = _slot.get(Vector2i(cx, cz), -1)
			if slot < 0:
				continue
			for k in range(_cell_start[slot], _cell_start[slot + 1]):
				var i := _items[k]
				if not _near_box(i, point, margin_m):
					continue
				if signed_distance_to(i, point) <= margin_m:
					return true
	return false


func overlaps_rect(rect: Rect2, margin_m: float) -> bool:
	return not _query_rect(rect, margin_m, true).is_empty()


func in_rect(rect: Rect2, margin_m: float) -> PackedInt32Array:
	return _query_rect(rect, margin_m, false)


## Buildings whose bounds touch `rect` (no exact test), ascending.
func candidates(rect: Rect2) -> PackedInt32Array:
	var out := PackedInt32Array()
	if _count == 0:
		return out
	var q := _cell_range(rect, 0.0)
	for cz in range(q[1], q[3] + 1):
		for cx in range(q[0], q[2] + 1):
			var slot: int = _slot.get(Vector2i(cx, cz), -1)
			if slot < 0:
				continue
			for k in range(_cell_start[slot], _cell_start[slot + 1]):
				var i := _items[k]
				if _first_cell(i, cx, cz, q) and _box_touches(i, rect, 0.0):
					out.append(i)
	out.sort()
	return out


## Signed metres to the nearest footprint boundary (negative inside), capped at `max_m`.
func signed_distance(point: Vector2, max_m: float) -> float:
	var best := max_m
	if _count == 0:
		return best
	var x0 := _cell_of(point.x - max_m)
	var x1 := _cell_of(point.x + max_m)
	var z0 := _cell_of(point.y - max_m)
	var z1 := _cell_of(point.y + max_m)
	for cz in range(z0, z1 + 1):
		for cx in range(x0, x1 + 1):
			var slot: int = _slot.get(Vector2i(cx, cz), -1)
			if slot < 0:
				continue
			for k in range(_cell_start[slot], _cell_start[slot + 1]):
				var i := _items[k]
				if _near_box(i, point, best):
					best = minf(best, signed_distance_to(i, point))
	return best


## Signed metres from `point` to the footprint of building `index` (negative inside; inside a
## hole: the distance to the hole's ring, positive).
func signed_distance_to(index: int, point: Vector2) -> float:
	if _radius[index] > 0.0:
		return point.distance_to(anchor(index)) - _radius[index]
	var ring := _first_ring[index]
	var hit := _ring_test(ring, point)
	var nearest := absf(hit)
	if hit > 0.0:
		return nearest
	for r in range(1, _ring_counts[index]):
		var hole := _ring_test(ring + r, point)
		if hole < 0.0:
			return -hole
		nearest = minf(nearest, hole)
	return -nearest


func _query_rect(rect: Rect2, margin_m: float, first_only: bool) -> PackedInt32Array:
	var out := PackedInt32Array()
	if _count == 0:
		return out
	var q := _cell_range(rect, margin_m)
	for cz in range(q[1], q[3] + 1):
		for cx in range(q[0], q[2] + 1):
			var slot: int = _slot.get(Vector2i(cx, cz), -1)
			if slot < 0:
				continue
			for k in range(_cell_start[slot], _cell_start[slot + 1]):
				var i := _items[k]
				if not _first_cell(i, cx, cz, q) or not _box_touches(i, rect, margin_m):
					continue
				if _touches_rect(i, rect, margin_m):
					out.append(i)
					if first_only:
						return out
	out.sort()
	return out


## Whether the footprint of `index` grown by `margin_m` touches `rect`.
func _touches_rect(index: int, rect: Rect2, margin_m: float) -> bool:
	if _radius[index] > 0.0:
		return _point_rect_distance(anchor(index), rect) <= _radius[index] + margin_m
	var ring := _first_ring[index]
	for r in _ring_counts[index]:
		var first := _first_point[ring + r]
		var n := _ring_sizes[ring + r]
		for e in n:
			var a := _points[first + (e + n - 1) % n]
			var b := _points[first + e]
			if _segment_rect_distance(a, b, rect) <= margin_m:
				return true
	# No boundary near the rect: it lies wholly inside the footprint or wholly outside.
	return signed_distance_to(index, rect.get_center()) <= 0.0


## Distance from `point` to ring `ring`, negative when inside it (even-odd rule).
func _ring_test(ring: int, point: Vector2) -> float:
	var first := _first_point[ring]
	var n := _ring_sizes[ring]
	var inside := false
	var best := INF
	var a := _points[first + n - 1]
	for e in n:
		var b := _points[first + e]
		if (a.y > point.y) != (b.y > point.y):
			var x := a.x + (point.y - a.y) * (b.x - a.x) / (b.y - a.y)
			if point.x < x:
				inside = not inside
		var ab := b - a
		var len2 := ab.length_squared()
		var t := 0.0 if len2 <= 0.0 else clampf((point - a).dot(ab) / len2, 0.0, 1.0)
		best = minf(best, (a + ab * t).distance_squared_to(point))
		a = b
	var d := sqrt(best)
	return -d if inside else d


func _near_box(index: int, point: Vector2, margin_m: float) -> bool:
	var k := index * 4
	return (
		point.x >= _box[k] - margin_m
		and point.x <= _box[k + 2] + margin_m
		and point.y >= _box[k + 1] - margin_m
		and point.y <= _box[k + 3] + margin_m
	)


func _box_touches(index: int, rect: Rect2, margin_m: float) -> bool:
	var k := index * 4
	var end := rect.end
	return (
		_box[k] - margin_m <= end.x
		and _box[k + 2] + margin_m >= rect.position.x
		and _box[k + 1] - margin_m <= end.y
		and _box[k + 3] + margin_m >= rect.position.y
	)


## Whether cell (cx, cz) is the first cell of query range `q` that building `index` lists in, so a
## building over several cells is answered once.
func _first_cell(index: int, cx: int, cz: int, q: PackedInt32Array) -> bool:
	var k := index * 4
	return cx == maxi(_cells[k], q[0]) and cz == maxi(_cells[k + 1], q[1])


func _cell_range(rect: Rect2, margin_m: float) -> PackedInt32Array:
	return PackedInt32Array(
		[
			_cell_of(rect.position.x - margin_m),
			_cell_of(rect.position.y - margin_m),
			_cell_of(rect.end.x + margin_m),
			_cell_of(rect.end.y + margin_m),
		]
	)


static func _cell_of(v: float) -> int:
	return floori(v / CELL_M)


static func _point_rect_distance(p: Vector2, rect: Rect2) -> float:
	var end := rect.end
	var dx := maxf(maxf(rect.position.x - p.x, 0.0), p.x - end.x)
	var dz := maxf(maxf(rect.position.y - p.y, 0.0), p.y - end.y)
	return sqrt(dx * dx + dz * dz)


static func _point_segment_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	var t := 0.0 if len2 <= 0.0 else clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func _segment_rect_distance(a: Vector2, b: Vector2, rect: Rect2) -> float:
	if rect.has_point(a) or rect.has_point(b):
		return 0.0
	var c0 := rect.position
	var c2 := rect.end
	var c1 := Vector2(c2.x, c0.y)
	var c3 := Vector2(c0.x, c2.y)
	var corners: Array[Vector2] = [c0, c1, c2, c3]
	for e in 4:
		if Geometry2D.segment_intersects_segment(a, b, corners[e], corners[(e + 1) % 4]) != null:
			return 0.0
	var best := minf(_point_rect_distance(a, rect), _point_rect_distance(b, rect))
	for c in corners:
		best = minf(best, _point_segment_distance(c, a, b))
	return best


func _fill_starts() -> void:
	_first_ring.resize(_count)
	var at := 0
	for i in _count:
		_first_ring[i] = at
		at += _ring_counts[i]
	_first_point.resize(_ring_sizes.size())
	at = 0
	for r in _ring_sizes.size():
		_first_point[r] = at
		at += _ring_sizes[r]


func _fill_bounds(geometry: BuildingGeometry) -> void:
	_radius.resize(_count)
	_box.resize(_count * 4)
	var flags := geometry.flags
	var types := geometry.types
	for i in _count:
		var first := _first_point[_first_ring[i]]
		var p := _points[first]
		var lo := p
		var hi := p
		var radius := 0.0
		if flags[i] & BuildingGeometry.FLAG_POINT != 0:
			radius = point_radius_for(int(types[i]))
			lo -= Vector2(radius, radius)
			hi += Vector2(radius, radius)
		else:
			for k in range(first + 1, first + _ring_sizes[_first_ring[i]]):
				var q := _points[k]
				lo = Vector2(minf(lo.x, q.x), minf(lo.y, q.y))
				hi = Vector2(maxf(hi.x, q.x), maxf(hi.y, q.y))
		_radius[i] = radius
		var b := i * 4
		_box[b] = lo.x
		_box[b + 1] = lo.y
		_box[b + 2] = hi.x
		_box[b + 3] = hi.y


## Two passes: count the buildings per cell (slots in first-seen order), then fill the lists.
func _fill_cells() -> void:
	_cells.resize(_count * 4)
	var counts := PackedInt32Array()
	for i in _count:
		var b := i * 4
		var x0 := _cell_of(_box[b])
		var z0 := _cell_of(_box[b + 1])
		var x1 := _cell_of(_box[b + 2])
		var z1 := _cell_of(_box[b + 3])
		_cells[b] = x0
		_cells[b + 1] = z0
		_cells[b + 2] = x1
		_cells[b + 3] = z1
		for cz in range(z0, z1 + 1):
			for cx in range(x0, x1 + 1):
				var key := Vector2i(cx, cz)
				var slot: int = _slot.get(key, -1)
				if slot < 0:
					slot = counts.size()
					_slot[key] = slot
					counts.append(0)
				counts[slot] += 1
	_cell_start.resize(counts.size() + 1)
	var at := 0
	for s in counts.size():
		_cell_start[s] = at
		at += counts[s]
	_cell_start[counts.size()] = at
	_items.resize(at)
	var fill := _cell_start.duplicate()
	for i in _count:
		var b := i * 4
		for cz in range(_cells[b + 1], _cells[b + 3] + 1):
			for cx in range(_cells[b], _cells[b + 2] + 1):
				var slot: int = _slot[Vector2i(cx, cz)]
				_items[fill[slot]] = i
				fill[slot] += 1
