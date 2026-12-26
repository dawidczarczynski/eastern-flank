class_name BuildingStreets
extends RefCounted
## Which way the street is from a building (TASK-196b, BuildingFacadeLayout: the door goes on the
## wall facing it): a cell index of the real road segments (RoadGeometry, metres in the grid frame,
## the frame of BuildingGeometry) answering `direction(point)`, the unit vector to the nearest road
## point within REACH_M. Made once per battle before BuildingSet's jobs; read-only afterwards, so
## the jobs share it.

const CELL_M := 50.0
const REACH_M := 40.0

var _a := PackedVector2Array()
var _b := PackedVector2Array()
## Vector2i cell -> PackedInt32Array of segment indices.
var _cells := {}


## The index of `roads` (null or empty: no streets, every direction ZERO).
static func make(roads: RoadGeometry) -> BuildingStreets:
	var result := BuildingStreets.new()
	if roads == null or not roads.has_data():
		return result
	# One pass over the points (run_polyline sums the sizes before each run).
	var points := roads.run_points
	var first := 0
	for size in roads.run_sizes:
		for k in range(first + 1, mini(first + size, points.size())):
			result._add(points[k - 1], points[k])
		first += size
	return result


func is_empty() -> bool:
	return _a.is_empty()


func _add(a: Vector2, b: Vector2) -> void:
	var index := _a.size()
	_a.append(a)
	_b.append(b)
	var lo := Vector2i((a.min(b) / CELL_M).floor())
	var hi := Vector2i((a.max(b) / CELL_M).floor())
	for cx in range(lo.x, hi.x + 1):
		for cz in range(lo.y, hi.y + 1):
			var key := Vector2i(cx, cz)
			var list: PackedInt32Array = _cells.get(key, PackedInt32Array())
			list.append(index)
			_cells[key] = list


## Unit vector from `p` (metres) to the nearest road point within REACH_M; ZERO when there is none
## (or the road runs through `p`).
func direction(p: Vector2) -> Vector2:
	var to := nearest(p) - p
	if to.length_squared() < 1e-4:
		return Vector2.ZERO
	return to.normalized()


## The nearest road point to `p` (metres) within REACH_M; `p` itself when there is none.
func nearest(p: Vector2) -> Vector2:
	var found := _find(p)
	return Vector2(found.x, found.y) if found.z < INF else p


## Metres from `p` to the nearest road point within REACH_M (0 on a road), INF when there is none.
func distance_to(p: Vector2) -> float:
	return sqrt(_find(p).z)


## The nearest road point to `p` (x, y) and its distance squared (z: INF when none is in reach).
func _find(p: Vector2) -> Vector3:
	if _a.is_empty():
		return Vector3(p.x, p.y, INF)
	var lo := Vector2i(((p - Vector2(REACH_M, REACH_M)) / CELL_M).floor())
	var hi := Vector2i(((p + Vector2(REACH_M, REACH_M)) / CELL_M).floor())
	var best := REACH_M * REACH_M
	var found := Vector3(p.x, p.y, INF)
	for cx in range(lo.x, hi.x + 1):
		for cz in range(lo.y, hi.y + 1):
			var list: Variant = _cells.get(Vector2i(cx, cz))
			if list == null:
				continue
			for s: int in list:
				var a := _a[s]
				var e := _b[s] - a
				var t := clampf((p - a).dot(e) / maxf(e.length_squared(), 1e-9), 0.0, 1.0)
				var q := a + e * t
				var d := q.distance_squared_to(p)
				if d < best:
					best = d
					found = Vector3(q.x, q.y, d)
	return found
