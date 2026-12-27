class_name SceneCarRoads
extends RefCounted
## The roads and railways near one tile of parked cars (TASK-317f, SceneCarPlan), read once and cut
## to it: every question a yard car asks – which road is nearest, does the car stand on a
## carriageway, a sidewalk or a rail bed – looks at the few legs beside it instead of walking whole
## runs. The answers are those of TownPaving. Metres; made and asked on one worker thread.

## Side of a square of the index (metres).
const BUCKET_M := 40.0
## The run of a leg of a railway.
const RAIL := -1

var _paving: TownPaving
## Per leg: its ends, half width of the carriageway or the rail bed, its run, its interval in the
## run's TownPavingLook (-1: none).
var _from := PackedVector2Array()
var _to := PackedVector2Array()
var _half := PackedFloat32Array()
var _run := PackedInt32Array()
var _interval := PackedInt32Array()
## Vector2i square -> PackedInt32Array of the legs whose box touches it.
var _squares := {}
## How far from a course its paving reaches at most.
var _widest := 0.0


## Everything within `box`.
func _init(paving: TownPaving, box: Rect2) -> void:
	_paving = paving
	for run in paving.runs_near(box):
		if paving.skips(run):
			continue
		var look := paving.look(run)
		var line := look.points if look != null else paving.course(run)
		var half := paving.half_width(run)
		for k in range(1, line.size()):
			var wide := maxf(half, look.half_most(k - 1)) if look != null else half
			_add(line[k - 1], line[k], wide, run, k - 1 if look != null else -1, box)
	for rail: Array in paving.rails:
		if not (rail[2] as Rect2).intersects(box, true):
			continue
		var line: PackedVector2Array = rail[0]
		for k in range(1, line.size()):
			_add(line[k - 1], line[k], rail[1], RAIL, -1, box)
	_widest += paving.rules.widest_reach_m(2) + TownPaving.TRUNK_M


func _add(a: Vector2, b: Vector2, half: float, run: int, interval: int, box: Rect2) -> void:
	var around := Rect2(a, Vector2.ZERO).expand(b)
	if not around.intersects(box, true):
		return
	var leg := _from.size()
	_from.append(a)
	_to.append(b)
	_half.append(half)
	_run.append(run)
	_interval.append(interval)
	_widest = maxf(_widest, half)
	var first := Vector2i((around.position / BUCKET_M).floor())
	var last := Vector2i((around.end / BUCKET_M).floor())
	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			var key := Vector2i(x, y)
			var legs: PackedInt32Array = _squares.get(key, PackedInt32Array())
			legs.append(leg)
			_squares[key] = legs


## The nearest place on a road (no foot way) within `reach` of `p`; Vector2.INF without one.
func nearest_road(p: Vector2, reach: float) -> Vector2:
	var best := Vector2.INF
	var least := reach * reach
	var middle := Vector2i((p / BUCKET_M).floor())
	for ring in ceili(reach / BUCKET_M) + 1:
		# A square of this ring is at least so far away.
		if ring > 0 and pow((ring - 1) * BUCKET_M, 2.0) >= least:
			break
		for x in range(-ring, ring + 1):
			var step := 1 if absi(x) == ring else maxi(2 * ring, 1)
			for y in range(-ring, ring + 1, step):
				for leg: int in _squares.get(middle + Vector2i(x, y), PackedInt32Array()):
					var run := _run[leg]
					if run == RAIL or _paving.roads().run_classes[run] == TownPaving.FOOT_CLASS:
						continue
					var near := Geometry2D.get_closest_point_to_segment(p, _from[leg], _to[leg])
					var off := near.distance_squared_to(p)
					if off < least:
						least = off
						best = near
	return best


## Whether something stands on a road, a railway or their paving whose middle is `at` and whose
## outline is `points`, all within `radius` of it.
func meets(at: Vector2, radius: float, points: PackedVector2Array) -> bool:
	var near := PackedInt32Array()
	var reach := radius + _widest
	var most := reach * reach
	var first := Vector2i(((at - Vector2(reach, reach)) / BUCKET_M).floor())
	var last := Vector2i(((at + Vector2(reach, reach)) / BUCKET_M).floor())
	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			for leg: int in _squares.get(Vector2i(x, y), PackedInt32Array()):
				var on_leg := Geometry2D.get_closest_point_to_segment(at, _from[leg], _to[leg])
				var off := at.distance_squared_to(on_leg)
				if off >= most:
					continue
				if off >= pow(_half[leg] + radius, 2.0):
					# (a leg of two squares may come twice, which changes nothing)
					if _interval[leg] >= 0:
						near.append(leg)
				elif _run[leg] != RAIL or _crosses_bed(leg, points):
					return true
	if near.is_empty():
		return false
	for p in points:
		if _on_paving(p, near):
			return true
	return false


func _crosses_bed(leg: int, points: PackedVector2Array) -> bool:
	var last := points[points.size() - 1]
	for p in points:
		var ends := Geometry2D.get_closest_points_between_segments(last, p, _from[leg], _to[leg])
		if ends[0].distance_to(ends[1]) < _half[leg]:
			return true
		last = p
	return false


## TownPaving.paved_at of the roads: beside the nearest leg of each run only.
func _on_paving(p: Vector2, legs: PackedInt32Array) -> bool:
	var nearest := {}
	for leg in legs:
		var off := p.distance_squared_to(
			Geometry2D.get_closest_point_to_segment(p, _from[leg], _to[leg])
		)
		var best: Vector2 = nearest.get(_run[leg], Vector2(INF, 0.0))
		if off < best.x:
			nearest[_run[leg]] = Vector2(off, leg)
	for run: int in nearest:
		if _paving.paved_beside(run, _interval[int((nearest[run] as Vector2).y)], p):
			return true
	return false
