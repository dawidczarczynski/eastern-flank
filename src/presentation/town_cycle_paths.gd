class_name TownCyclePaths
extends RefCounted
## Where the cycle paths carry their painted bicycle (TASK-314): every `cycle_symbol_every_m` metres
## of a path, counted over all the OSM ways it is cut into, so neither a split nor a chunk border
## moves one; none within `cycle_symbol_junction_m` of a junction. TownPavingMesh writes the
## metres to the symbol into the vertices, road.gdshader draws it. Metres; made with TownPaving,
## read-only after it (any thread).

## Two ways carry each other on when they turn by less than a right angle.
const ON_DOT := 0.0
## A path shorter than this has no symbol.
const SHORTEST_M := 12.0
const NODE_M := 0.2

## The paving that owns this object: held weakly, or neither would ever be freed (TASK-329).
var _paving: TownPaving:
	get:
		return _paving_ref.get_ref() as TownPaving
var _paving_ref: WeakRef
## Cycle run -> [metres of the path before it, length of the path, length of the run, whether the
## path runs against it].
var _places := {}


func _init(paving: TownPaving, runs: PackedInt32Array) -> void:
	_paving_ref = weakref(paving)
	var ends := {}
	for run in runs:
		var course := paving.course(run)
		for end in 2:
			var tip := course[course.size() - 1] if end == 1 else course[0]
			(ends.get_or_add(RoadCurves.key(tip), []) as Array).append(2 * run + end)
	var next := {}
	for node: Vector2i in ends:
		_join(ends[node], next)
	for run in runs:
		if not _places.has(run):
			_walk(run, next)


func _into(end: int) -> Vector2:
	var course := _paving.course(end >> 1)
	return TownPaving._direction(course, 0 if end & 1 == 0 else course.size() - 1)


## Pairs the ends `here` of one node in `next`, the straightest first.
func _join(here: Array, next: Dictionary) -> void:
	while true:
		var best := ON_DOT
		var pair := Vector2i(-1, -1)
		for i in here.size():
			for j in range(i + 1, here.size()):
				if next.has(here[i]) or next.has(here[j]) or here[i] >> 1 == here[j] >> 1:
					continue
				var turn := _into(here[i]).dot(_into(here[j]))
				if turn < best:
					best = turn
					pair = Vector2i(here[i], here[j])
		if pair.x < 0:
			return
		next[pair.x] = pair.y
		next[pair.y] = pair.x


## Measures the path of `run`.
func _walk(run: int, next: Dictionary) -> void:
	var start := 2 * run
	while next.has(start):
		var before: int = next[start] ^ 1
		if before >> 1 == run:
			break
		start = before
	var path: Array = []
	var total := 0.0
	var end := start
	while end >= 0 and not _places.has(end >> 1):
		var length := _paving._length(end >> 1)
		var place := [total, 0.0, length, end & 1 == 1]
		_places[end >> 1] = place
		path.append(place)
		total += length
		end = next.get(end ^ 1, -1)
	for place: Array in path:
		place[1] = total


## Whether the path of `run` goes against it: its bicycles face along the path, whichever way
## its OSM ways are drawn.
func runs_against(run: int) -> bool:
	return _places.has(run) and _places[run][3]


## Metres along `run` of the middle of its symbols, ascending; also of one just beyond its ends (the
## symbol lies across the joint).
func symbols(run: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var place: Array = _places.get(run, [])
	if place.is_empty() or place[1] < SHORTEST_M:
		return out
	var rules := _paving.rules
	var every := rules.cycle_symbol_every_m
	var first := minf(every, place[1]) * 0.5
	var beside := rules.cycle_symbol_m.y * 0.5
	var from: float = place[0]
	var length: float = place[2]
	var n := maxi(ceili((from - beside - first) / every), 0)
	while first + n * every <= minf(from + length + beside, place[1]):
		var at := first + n * every - from
		n += 1
		if place[3]:
			at = length - at
		if not _at_junction(run, at, length):
			out.append(at)
	out.sort()
	return out


## Whether a junction lies within cycle_symbol_junction_m of the place `at` metres along `run`.
func _at_junction(run: int, at: float, length: float) -> bool:
	var course := _paving.course(run)
	var p := course[course.size() - 1]
	var left := clampf(at, 0.0, length)
	for k in range(1, course.size()):
		var leg := course[k - 1].distance_to(course[k])
		if left <= leg and leg > 0.0:
			p = course[k - 1].lerp(course[k], left / leg)
			break
		left -= leg
	var reach := _paving.rules.cycle_symbol_junction_m
	var far := (reach + absf(at - clampf(at, 0.0, length))) ** 2.0
	var arms := {}
	for other in _paving.runs_near(Rect2(p, Vector2.ZERO).grow(reach + NODE_M)):
		var line := _paving.course(other)
		if line.size() < 2 or _paving.roads().run_has_flag(other, RoadGeometry.FLAG_TUNNEL):
			continue
		for k in line.size():
			if line[k].distance_squared_to(p) > far:
				continue
			var along := 0.0
			for j in range(1, k + 1):
				along += line[j - 1].distance_to(line[j])
			var node := RoadCurves.key(line[k])
			for step: int in [-1, 1]:
				if k + step < 0 or k + step >= line.size():
					continue
				# A foot way that is not drawn is no junction. (No look of a cycle path here: it
				# would ask for this one's.)
				var foot := _paving.roads().run_classes[other] == TownPaving.FOOT_CLASS
				if foot and not _paving.is_cycle(other) and _paving.dropped(other, along, step):
					continue
				arms[node] = int(arms.get(node, 0)) + 1
				if arms[node] > 2:
					return true
	return false
