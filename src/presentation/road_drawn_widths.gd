class_name RoadDrawnWidths
extends RefCounted
## How wide every real road is drawn along its course (TASK-314). OSM cuts a street into many ways
## with widths of different origin (RoadGeometry.run_width_m), so a ribbon drawn from them changes
## its width in blocks. This is the one place that evens them out; whatever draws a carriageway or
## keeps off it asks here: `half_at(run, metres along the course)`, `half(run)` for the widest
## place, `outline` for the course with its widths (what keeps clear of the road) and `sections`
## for the cross sections of the ribbon. The numbers are in RoadStyles
## (data/visuals/road_styles.tres). RoadGeometry and the game rules keep the widths of the data.
##
## 1. A street is a chain of runs of one class and kind (bridge, one-way) whose ends meet without a
##    sharp turn, also across a junction. Measured widths less than a lane apart are one level: its
##    prevailing width by length. A run without data takes the level beside it (unless
##    that is a lane off its class and measured on fewer metres), a short piece that of
##    the parts on both sides unless it is a lane wider (a turn lane).
## 2. Where two levels meet the width changes over `taper_m` in a smooth curve. At a mere joint the
##    taper lies on the wider road (nothing grows out of its place), so the lane begins at the
##    joint; at a junction on the narrower one, so a turn lane is whole up to the junction and
##    the road is as wide on its far side; where it splits into two carriageways both begin with
##    its width, so its outer edges run on. Bridges have no taper, the road before them has it.
## 3. Beside a junction the width stands still (`_hold_m`): its kerb returns meet straight edges.
## 4. No road is drawn wider than its data where that would reach a building (`_clear_of`): its
##    level stops short of it, and a taper that does not fit lies on the other road.
## Between two stations the width runs straight; the ribbon has a cross section at each.
## Made once per map, deterministic, read-only afterwards (any thread).

const JOINT := 1
const JUNCTION := 2
## Widths (halves) this close are the same.
const SAME_M := 0.01
## Stations and sections this close along the road are one.
const NEAR_M := 0.005
## Share of `taper_step_m` a taper uses of it: stations merged with a vertex shift by NEAR_M.
const STEP_SHARE := 0.95
## The longest stretch beside a junction whose width stands still.
const MAX_HOLD_M := 20.0
## A taper gets at least this many metres (or half its room) before the junctions take theirs.
const LEAST_TAPER_M := 8.0
## Cosine of the widest angle at which a road splits into two carriageways.
const SPLIT_DOT := 0.8
## A road that is drawn wider than its data stays this far off a building; how far it is looked for
## and the least step of that look, metres.
const CLEAR_M := 0.1
const LOOK_M := 24.0
const LOOK_STEP_M := 0.5
## Half width, metres, between two points of an outline.
const OUTLINE_STEP_M := 0.25
const CLASSES := 8
const FOOT_CLASS := 6

var _roads: RoadGeometry
var _courses: Array[PackedVector2Array] = []
var _visits := {}
var _styles: RoadStyles
## Per run its level (half width, metres) and its widest place.
var _target := PackedFloat32Array()
var _widest := PackedFloat32Array()
## Tapered run -> its stations: (metres along the course, half width), ascending.
var _stations := {}
## Run -> what `outline` gives; made once, the town paving asks for it at every step of a street.
var _outlines: Array[Array] = []
## Run -> the tapers that lie on it, each a list of stations of its own.
var _tapers := {}
## The buildings (metres, the frame of the roads), null = none.
var _buildings: BuildingFootprints
## Run ends (2 x run + 1 at its last vertex) -> the end that carries the street on, -1 = none.
var _street := PackedInt32Array()
## Run ends -> the end the width runs on to and what lies between (JOINT, JUNCTION).
var _link := PackedInt32Array()
var _link_kind := PackedByteArray()
## (End of a carriageway, end of the road that splits into it and the through one).
var _splits: Array[Vector2i] = []
## Per class the length a junction with such a road holds the width.
var _reach := PackedFloat32Array()


## The drawn widths of `grid`'s real roads (made with the RoadRibbons.courses, kept for the last
## grid). Any thread once those are made.
static func of(grid: HexGrid) -> RoadDrawnWidths:
	return RoadRibbons.widths(grid)


## `nodes`: RoadCurves.smooth_runs' of the `courses`; `buildings`: what no road may
## grow into.
static func make(
	roads: RoadGeometry,
	courses: Array[PackedVector2Array],
	nodes: Dictionary,
	styles: RoadStyles,
	buildings: BuildingFootprints = null
) -> RoadDrawnWidths:
	var out := RoadDrawnWidths.new()
	out._roads = roads
	out._courses = courses
	out._visits = nodes["visits"]
	out._styles = styles
	out._buildings = buildings if buildings != null and buildings.count() > 0 else null
	out._read_widths()
	out._join_ends(nodes["ends"])
	var data := out._target.duplicate()
	out._level_streets()
	out._clear_levels(data)
	out._widest = out._target.duplicate()
	out._taper_all(data)
	out._tapers = {}
	for run in courses.size():
		out._outlines.append(out._make_outline(run))
	out._buildings = null
	out._visits = {}
	out._street = PackedInt32Array()
	out._link = PackedInt32Array()
	return out


## The level of `run`: its half width away from its tapers, metres.
func level(run: int) -> float:
	return _target[run]


## The half width of `run` at its widest place, metres.
func half(run: int) -> float:
	return _widest[run]


## `half` of every run.
func halves() -> PackedFloat32Array:
	return _widest


func is_tapered(run: int) -> bool:
	return _stations.has(run)


## The half width of `run` at `at` metres along its course.
func half_at(run: int, at: float) -> float:
	if not _stations.has(run):
		return _target[run]
	return at_stations(_stations[run], at)


## Stations of `run` (metres along, half width); empty when it has one width.
func stations(run: int) -> PackedVector2Array:
	return _stations.get(run, PackedVector2Array())


## The width at `at` between the `list` of stations.
static func at_stations(list: PackedVector2Array, at: float) -> float:
	var lo := 0
	var hi := list.size() - 1
	if at <= list[0].x:
		return list[0].y
	if at >= list[hi].x:
		return list[hi].y
	while hi - lo > 1:
		var middle := (lo + hi) >> 1
		if list[middle].x <= at:
			lo = middle
		else:
			hi = middle
	var a := list[lo]
	var b := list[hi]
	return lerpf(a.y, b.y, (at - a.x) / maxf(b.x - a.x, 1e-6))


## The cross sections of `run`: RoadRibbons._densify of its course and one at every station.
func sections(run: int) -> Array:
	var dense := RoadRibbons._densify(_courses[run])
	return with_stations(run, dense[0], dense[1]) if _stations.has(run) else dense


## [points, half width at each] of the course of `run`, for whatever keeps clear of it: along a
## taper only the points that are OUTLINE_STEP_M off the one before. Shared, not to be changed.
func outline(run: int) -> Array:
	return _outlines[run]


func _make_outline(run: int) -> Array:
	var course := _courses[run]
	var widths := PackedFloat32Array()
	if not _stations.has(run) or course.size() < 2:
		widths.resize(course.size())
		widths.fill(_target[run])
		return [course, widths]
	var list := _thinned(_stations[run], OUTLINE_STEP_M)
	var made := _with_places(list, course, _cumulative(course))
	for at: float in made[1]:
		widths.append(half_at(run, at))
	return [made[0], widths]


## Index of the last vertex of the course of `run` (RoadJunctions' key of its end).
func last_vertex(run: int) -> int:
	return _courses[run].size() - 1


## The half width of `run` beside `p` (metres).
func half_beside(run: int, p: Vector2) -> float:
	if not _stations.has(run):
		return _target[run]
	var course := _courses[run]
	var total := 0.0
	var best := INF
	var at := 0.0
	for k in range(1, course.size()):
		var near := Geometry2D.get_closest_point_to_segment(p, course[k - 1], course[k])
		var d := near.distance_squared_to(p)
		if d < best:
			best = d
			at = total + course[k - 1].distance_to(near)
		total += course[k - 1].distance_to(course[k])
	return half_at(run, at)


## [`points`, `along`] with a point at every station of `run`.
func with_stations(run: int, points: PackedVector2Array, along: PackedFloat32Array) -> Array:
	return _with_places(_stations[run], points, along)


## The first and the last station of `list` and as few between them as keep every half width left
## out within `step_m` of the one kept before it.
static func _thinned(list: PackedVector2Array, step_m: float) -> PackedVector2Array:
	var out := PackedVector2Array([list[0]])
	for k in range(1, list.size()):
		if k == list.size() - 1 or absf(list[k + 1].y - out[out.size() - 1].y) > step_m:
			out.append(list[k])
	return out


static func _with_places(
	list: PackedVector2Array, points: PackedVector2Array, along: PackedFloat32Array
) -> Array:
	var out_points := PackedVector2Array()
	var out_along := PackedFloat32Array()
	var s := 0
	for k in points.size():
		while s < list.size() and list[s].x < along[k] - NEAR_M:
			if k > 0 and list[s].x > along[k - 1] + NEAR_M:
				var f := (list[s].x - along[k - 1]) / (along[k] - along[k - 1])
				out_points.append(points[k - 1].lerp(points[k], f))
				out_along.append(list[s].x)
			s += 1
		out_points.append(points[k])
		out_along.append(along[k])
	return [out_points, out_along]


## Runs with a taper (statistics).
func stats() -> Dictionary:
	var count := 0
	for list: PackedVector2Array in _stations.values():
		count += list.size()
	return {"tapered_runs": _stations.size(), "stations": count}


static func _cumulative(points: PackedVector2Array) -> PackedFloat32Array:
	var along := PackedFloat32Array([0.0])
	for k in range(1, points.size()):
		along.append(along[k - 1] + points[k - 1].distance_to(points[k]))
	return along


# --- streets ---


func _read_widths() -> void:
	var by_class := PackedFloat32Array()
	for class_id in 16:
		by_class.append(_styles.width_m(RoadStyles.make_style(class_id, 0)) * 0.5)
	for class_id in CLASSES:
		var radius := _styles.corner_radius_m(RoadStyles.make_style(class_id, 0))
		_reach.append(minf(by_class[class_id] + radius + 1.0, MAX_HOLD_M))
	var count := _roads.run_count()
	_target.resize(count)
	for run in count:
		_target[run] = (
			_roads.run_widths[run] * 0.5
			if _roads.run_width_sources[run] != RoadGeometry.WidthSource.CLASS_DEFAULT
			else by_class[_roads.run_classes[run] & 15]
		)
	_street.resize(2 * count)
	_street.fill(-1)
	_link.resize(2 * count)
	_link.fill(-1)
	_link_kind.resize(2 * count)


## Direction from the run end `end` into its run.
func _into(end: int) -> Vector2:
	var course := _courses[end >> 1]
	if end & 1 == 0:
		return (course[1] - course[0]).normalized()
	var last := course.size() - 1
	return (course[last - 1] - course[last]).normalized()


func _kind(end: int) -> int:
	return (_roads.run_classes[end >> 1] << 4) | (_roads.run_flags[end >> 1] & 7)


func _is_fixed(run: int) -> bool:
	return _roads.run_flags[run] & (RoadGeometry.FLAG_BRIDGE | RoadGeometry.FLAG_TUNNEL) != 0


func _join_ends(ends: Dictionary) -> void:
	var limit := -cos(deg_to_rad(_styles.street_turn_deg))
	for node: Vector2i in ends:
		var list: Array = ends[node]
		if list.size() < 2:
			continue
		var here := PackedInt32Array()
		var into := PackedVector2Array()
		for entry: Vector2i in list:
			here.append(entry.x * 2 + entry.y)
			into.append(_into(here[here.size() - 1]))
		var visits: int = _visits.get(node, 0)
		var alone := here.size() == 2 and visits & RoadCurves.VISITS_MASK == 2
		_pair_streets(here, into, limit, alone)
		if alone:
			_link_joint(here[0], here[1])
		else:
			_link_junction(here, into, visits)


## Pairs the ends at one node that carry the same street on, the straightest first.
func _pair_streets(
	here: PackedInt32Array, into: PackedVector2Array, limit: float, alone: bool
) -> void:
	if alone:
		if _kind(here[0]) == _kind(here[1]) and into[0].dot(into[1]) < limit:
			_street[here[0]] = here[1]
			_street[here[1]] = here[0]
		return
	while true:
		var best := limit
		var pair := Vector2i(-1, -1)
		for i in here.size():
			for j in range(i + 1, here.size()):
				if _street[here[i]] >= 0 or _street[here[j]] >= 0 or here[i] >> 1 == here[j] >> 1:
					continue
				var turn := into[i].dot(into[j])
				if turn < best and _kind(here[i]) == _kind(here[j]):
					best = turn
					pair = Vector2i(here[i], here[j])
		if pair.x < 0:
			return
		_street[pair.x] = pair.y
		_street[pair.y] = pair.x


func _link_joint(a: int, b: int) -> void:
	# A path at the end of a road does not make the road narrow.
	var foot_a := _roads.run_classes[a >> 1] == FOOT_CLASS
	var foot_b := _roads.run_classes[b >> 1] == FOOT_CLASS
	if foot_a == foot_b:
		_set_link(a, b, JOINT)


func _set_link(a: int, b: int, kind: int) -> void:
	_link[a] = b
	_link[b] = a
	_link_kind[a] = kind
	_link_kind[b] = kind


## Links the two ends that are the through road of a junction (RoadJunctions rule 2), if there is
## one.
func _link_junction(here: PackedInt32Array, into: PackedVector2Array, visits: int) -> void:
	var top := 0
	for class_id in range(1, CLASSES):
		if _visits_of(visits, class_id) > 0:
			top = class_id
			break
	var own := PackedInt32Array()
	for i in here.size():
		if _roads.run_classes[here[i] >> 1] == top:
			own.append(i)
	if own.size() < 2 or own.size() != _visits_of(visits, top):
		return
	var limit := cos(deg_to_rad(RoadJunctions.THROUGH_MIN_DEG))
	var pairs: Array[Vector2i] = []
	var best := Vector2i(-1, -1)
	var straightest := limit
	for i in own.size():
		for j in range(i + 1, own.size()):
			var turn := into[own[i]].dot(into[own[j]])
			if turn <= limit:
				pairs.append(Vector2i(own[i], own[j]))
				if turn <= straightest:
					straightest = turn
					best = pairs[pairs.size() - 1]
	if best.x < 0:
		return
	for pair in pairs:
		if pair.x != best.x and pair.x != best.y and pair.y != best.x and pair.y != best.y:
			return
	_set_link(here[best.x], here[best.y], JUNCTION)
	# Where a road splits into two carriageways the second one begins as wide as the first.
	for root: int in [best.x, best.y]:
		if _is_one_way(here[root]):
			continue
		for i in own:
			if i != best.x and i != best.y and _is_one_way(here[i]):
				if into[i].dot(into[root]) < -SPLIT_DOT:
					_splits.append(Vector2i(here[i], here[root]))


func _is_one_way(end: int) -> bool:
	return _roads.run_flags[end >> 1] & RoadGeometry.FLAG_ONEWAY != 0


static func _visits_of(visits: int, class_id: int) -> int:
	return (
		(visits >> (RoadCurves.CLASS_SHIFT + RoadCurves.CLASS_BITS * class_id))
		& ((1 << RoadCurves.CLASS_BITS) - 1)
	)


## Rule 1, street by street.
func _level_streets() -> void:
	var done := PackedByteArray()
	done.resize(_roads.run_count())
	for run in done.size():
		if done[run] != 0 or (_street[2 * run] < 0 and _street[2 * run + 1] < 0):
			continue
		var from := 2 * run
		while _street[from] >= 0:
			var before := _street[from]
			if before >> 1 == run:
				break
			from = before ^ 1
		var street := PackedInt32Array()
		var least := INF
		var most := 0.0
		var at := from
		while at >= 0 and done[at >> 1] == 0:
			done[at >> 1] = 1
			street.append(at >> 1)
			least = minf(least, _target[at >> 1])
			most = maxf(most, _target[at >> 1])
			at = _street[at ^ 1]
		if most - least > SAME_M * 0.5:
			_level_street(street)


## A part of a street with one width.
class Level:
	extends RefCounted
	## First and last run (positions in the street) and the length, metres.
	var first := 0
	var last := 0
	var length := 0.0
	## The prevailing width.
	var width := 0.0


func _level_street(street: PackedInt32Array) -> void:
	var count := street.size()
	var widths := PackedFloat32Array()
	var lengths := PackedFloat32Array()
	var known := PackedByteArray()
	for run in street:
		widths.append(_target[run] * 2.0)
		var along := _cumulative(_courses[run])
		lengths.append(along[along.size() - 1])
		var source := _roads.run_width_sources[run]
		known.append(0 if source == RoadGeometry.WidthSource.CLASS_DEFAULT else 1)
	if known.count(1) == 0:
		return
	var levels := _first_levels(widths, known)
	for part in levels:
		_measure(part, widths, lengths, known)
	if _believe_classes(levels, widths, lengths, known):
		levels = _first_levels(widths, known)
		for part in levels:
			_measure(part, widths, lengths, known)
	while _merge_once(levels, widths, lengths, known):
		pass
	for part in levels:
		for n in range(part.first, part.last + 1):
			_target[street[n]] = part.width * 0.5
		# A short piece a lane wider stays, also where the lane is less than `lane_m`.
		var from := part.first
		while from <= part.last:
			var wide := (
				known[from] != 0 and widths[from] >= part.width + _styles.extra_lane_m - 0.001
			)
			var to := from
			var length := lengths[from]
			while wide and to < part.last and known[to + 1] != 0 and widths[to + 1] == widths[from]:
				to += 1
				length += lengths[to]
			if wide and length < _styles.short_piece_m:
				for n in range(from, to + 1):
					_target[street[n]] = widths[n] * 0.5
			from = to + 1


## The runs of a street in levels: measured widths less than a lane apart, each run without data
## with the level beside it that is nearer to its class's width.
func _first_levels(widths: PackedFloat32Array, known: PackedByteArray) -> Array[Level]:
	var levels: Array[Level] = []
	var least := 0.0
	var most := 0.0
	for n in widths.size():
		if known[n] == 0:
			continue
		var part: Level = levels[levels.size() - 1] if not levels.is_empty() else null
		if part != null and maxf(most, widths[n]) - minf(least, widths[n]) < _styles.lane_m - 0.001:
			least = minf(least, widths[n])
			most = maxf(most, widths[n])
			part.last = n
			continue
		var made := Level.new()
		made.first = n
		made.last = n
		if part == null:
			made.first = 0
		elif n - part.last > 1:
			var own := widths[part.last + 1]
			if absf(widths[n] - own) < absf(widths[part.last] - own):
				made.first = part.last + 1
			else:
				part.last = n - 1
		least = widths[n]
		most = widths[n]
		levels.append(made)
	levels[levels.size() - 1].last = widths.size() - 1
	return levels


## Where a level is a lane or more off the width of the class, but fewer metres of it are measured
## than not (one tagged turn lane in a long street), the runs without data keep the width of
## the class: they count as known from then on. Whether there were any.
func _believe_classes(
	levels: Array[Level],
	widths: PackedFloat32Array,
	lengths: PackedFloat32Array,
	known: PackedByteArray
) -> bool:
	var found := false
	for part in levels:
		var unknown := PackedInt32Array()
		var measured := part.length
		for n in range(part.first, part.last + 1):
			if known[n] == 0:
				unknown.append(n)
				measured -= lengths[n]
		if unknown.is_empty() or part.length - measured <= measured:
			continue
		if absf(widths[unknown[0]] - part.width) < _styles.lane_m - 0.001:
			continue
		found = true
		for n in unknown:
			known[n] = 1
	return found


## Length and prevailing width of `part`.
static func _measure(
	part: Level, widths: PackedFloat32Array, lengths: PackedFloat32Array, known: PackedByteArray
) -> void:
	part.length = 0.0
	var by_width := {}
	for n in range(part.first, part.last + 1):
		part.length += lengths[n]
		if known[n] != 0:
			var name := roundi(widths[n] * 10.0)
			by_width[name] = float(by_width.get(name, 0.0)) + lengths[n]
	var best := -1
	for name: int in by_width:
		var more: float = by_width[name] - float(by_width.get(best, -1.0))
		if more > 0.0 or (more == 0.0 and name < best):
			best = name
	if best >= 0:
		part.width = best * 0.1


## Joins two levels less than a lane apart, or a short piece with its neighbours; false: none left.
func _merge_once(
	levels: Array[Level],
	widths: PackedFloat32Array,
	lengths: PackedFloat32Array,
	known: PackedByteArray
) -> bool:
	var lane := _styles.lane_m - 0.001
	for n in range(1, levels.size()):
		var a := levels[n - 1]
		var b := levels[n]
		if absf(a.width - b.width) < lane:
			a.last = b.last
			levels.remove_at(n)
			_measure(a, widths, lengths, known)
			return true
		if n + 1 >= levels.size() or b.length >= _styles.short_piece_m:
			continue
		var c := levels[n + 1]
		if absf(a.width - c.width) >= lane:
			continue
		if b.width >= maxf(a.width, c.width) + _styles.extra_lane_m - 0.001:
			continue
		var width := a.width if a.length >= c.length else c.width
		a.last = c.last
		a.length += b.length + c.length
		a.width = width
		levels.remove_at(n + 1)
		levels.remove_at(n)
		return true
	return false


# --- buildings ---


## Rule 4 for the levels: a road wider than its half width in the `data` stops short of a building.
func _clear_levels(data: PackedFloat32Array) -> void:
	if _buildings == null:
		return
	for run in data.size():
		if _target[run] > data[run] + SAME_M:
			_target[run] = _clear_of(run, data[run], _target[run])


## The widest half width from `least` to `most` with which `run` stays CLEAR_M off the buildings.
## The nearest building is metres away from most places, so the next look is that far along.
func _clear_of(run: int, least: float, most: float) -> float:
	var course := _courses[run]
	var wide := most
	var skip := 0.0
	for k in range(1, course.size()):
		var length := course[k - 1].distance_to(course[k])
		while skip <= length:
			var p := course[k - 1].lerp(course[k], skip / maxf(length, 1e-6))
			var free := _buildings.signed_distance(p, LOOK_M) - CLEAR_M
			if free < wide:
				wide = free
				if wide <= least:
					return least
			skip += maxf(free - wide, LOOK_STEP_M)
		skip -= length
	return wide


## Whether `run` drawn with the stations `list` stays off the buildings wherever it is wider than
## `data`.
func _fits(run: int, list: PackedVector2Array, data: float) -> bool:
	var course := _courses[run]
	var widest := data
	for station in list:
		widest = maxf(widest, station.y)
	var passed := 0.0
	var skip := 0.0
	for k in range(1, course.size()):
		var length := course[k - 1].distance_to(course[k])
		while skip <= length:
			var p := course[k - 1].lerp(course[k], skip / maxf(length, 1e-6))
			var free := _buildings.signed_distance(p, LOOK_M)
			var half := at_stations(list, passed + skip)
			if half > data + SAME_M and free < half:
				return false
			skip += maxf(free - widest, LOOK_STEP_M)
		skip -= length
		passed += length
	return true


# --- tapers ---


## Rule 2 for every pair of ends with different levels; `data`: the half widths of the data.
func _taper_all(data: PackedFloat32Array) -> void:
	for end in _link.size():
		var other := _link[end]
		if other <= end or other >> 1 == end >> 1:
			continue
		if absf(_target[end >> 1] - _target[other >> 1]) <= SAME_M:
			continue
		var wide := end if _target[end >> 1] > _target[other >> 1] else other
		var narrow := other if wide == end else end
		var on := wide if _link_kind[end] == JOINT else narrow
		if _is_fixed(on >> 1):
			on = narrow if on == wide else wide
		if _is_fixed(on >> 1):
			continue
		if not _taper(on, _target[_link[on] >> 1], data) and not _is_fixed(wide >> 1):
			_taper(wide, _target[narrow >> 1], data)
	for split in _splits:
		var from := _target[split.y >> 1]
		if from > _target[split.x >> 1] + SAME_M and not _is_fixed(split.x >> 1):
			_taper(split.x, from, data)
	for run: int in _tapers:
		var list := _joined(run, _tapers[run])
		_stations[run] = list
		for at in list:
			_widest[run] = maxf(_widest[run], at.y)


## The tapers `lists` of `run` as one course of the width: at every place the largest widening and
## the largest narrowing of them (each is nothing where its taper has ended).
func _joined(run: int, lists: Array) -> PackedVector2Array:
	if lists.size() == 1:
		return lists[0]
	var places := PackedFloat32Array()
	for list: PackedVector2Array in lists:
		for station in list:
			places.append(station.x)
	places.sort()
	var level := _target[run]
	var width_at := func(at: float) -> float:
		var more := 0.0
		var less := 0.0
		for list: PackedVector2Array in lists:
			var off := at_stations(list, at) - level
			more = maxf(more, off)
			less = minf(less, off)
		return level + more + less
	var out := PackedVector2Array()
	for at in places:
		if not out.is_empty() and at <= out[out.size() - 1].x + NEAR_M:
			continue
		var next := Vector2(at, width_at.call(at))
		if not out.is_empty():
			# One taper up and one down over the same stretch change it faster than each alone.
			var last := out[out.size() - 1]
			var steps := ceili(2.0 * absf(next.y - last.y) / _styles.taper_step_m)
			for step in range(1, steps):
				var x := lerpf(last.x, next.x, float(step) / steps)
				out.append(Vector2(x, width_at.call(x)))
		out.append(next)
	return out


## Runs the width from `from` at the run end `start` to the level of its run, on over the runs that
## carry it on with the same level; false (and nothing done): a building is in the way.
func _taper(start: int, from: float, data: PackedFloat32Array) -> bool:
	var to := _target[start >> 1]
	# The way: per run [end it is entered at, metres from `start`, length].
	var way: Array = []
	var total := 0.0
	var changes := false
	var at := start
	while true:
		var along := _cumulative(_courses[at >> 1])
		var length := along[along.size() - 1]
		way.append([at, total, length, along])
		total += length
		var next := _link[at ^ 1]
		if total >= 2.0 * _styles.taper_m or next < 0 or next >> 1 == start >> 1:
			break
		if absf(_target[next >> 1] - to) > SAME_M:
			changes = true
			break
		if _is_fixed(next >> 1):
			break
		at = next
	var room := minf(_styles.taper_m, total * 0.5 if changes else total)
	if room <= NEAR_M:
		return true
	var holds := _holds(way, room)
	var free := PackedVector2Array()
	var least := minf(LEAST_TAPER_M, room * 0.5)
	for share: float in [1.0, 0.5, 0.0]:
		free = _free_parts(holds, share, room)
		var length := 0.0
		for part in free:
			length += part.y - part.x
		if length >= least:
			break
	var lists := _on_runs(way, _curve(free, from, to), room)
	if _buildings != null and from > to:
		for run: int in lists:
			if not _fits(run, lists[run], data[run]):
				return false
	for run: int in lists:
		(_tapers.get_or_add(run, []) as Array).append(lists[run])
	return true


## The junctions on the first `room` metres of `way`: (metres from its start, how far the width
## stands still to both sides).
func _holds(way: Array, room: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for part: Array in way:
		var run: int = part[0] >> 1
		var course := _courses[run]
		var along: PackedFloat32Array = part[3]
		var last := course.size() - 1
		for k in course.size():
			var at: float = part[1] + (along[k] if part[0] & 1 == 0 else part[2] - along[k])
			if at > room + MAX_HOLD_M:
				continue
			var visits: int = _visits.get(RoadCurves.key(course[k]), 0)
			var tip := k == 0 or k == last
			if visits & RoadCurves.VISITS_MASK <= (2 if tip else 1):
				continue
			out.append(Vector2(at, _hold_m(visits, _roads.run_classes[run], 2 if tip else 1)))
	return out


## How far the widest road that meets a road of `class_id` in a node with `visits` (`own` of them
## its own) reaches along it.
func _hold_m(visits: int, class_id: int, own: int) -> float:
	var reach := 0.0
	for other in CLASSES:
		if _visits_of(visits, other) > (own if other == class_id else 0):
			reach = maxf(reach, _reach[other])
	return reach


## What the `holds` (times `share`) leave of 0 .. `room`: (from, to) ascending.
static func _free_parts(holds: PackedVector2Array, share: float, room: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var sorted := PackedVector2Array()
	for hold in holds:
		sorted.append(Vector2(hold.x - hold.y * share, hold.x + hold.y * share))
	sorted.sort()
	var at := 0.0
	for hold in sorted:
		if hold.x > at + NEAR_M:
			out.append(Vector2(at, minf(hold.x, room)))
		at = maxf(at, hold.y)
		if at >= room:
			return out
	if room > at + NEAR_M:
		out.append(Vector2(at, room))
	return out


## The stations of a smooth change from `from` to `to` over the `free` parts of the way: (metres
## from its start, half width).
func _curve(free: PackedVector2Array, from: float, to: float) -> PackedVector2Array:
	var length := 0.0
	for part in free:
		length += part.y - part.x
	var out := PackedVector2Array([Vector2(0.0, from)])
	var steps := maxi(ceili(2.0 * absf(to - from) / (_styles.taper_step_m * STEP_SHARE)), 1)
	var passed := 0.0
	var step := 1
	for part in free:
		var span := part.y - part.x
		out.append(Vector2(part.x, lerpf(from, to, smoothstep(0.0, length, passed))))
		while step < steps:
			# The place where the smooth curve has done `step` of its steps.
			var share := float(step) / steps
			var x := length * (0.5 - sin(asin(1.0 - 2.0 * share) / 3.0))
			if x >= passed + span:
				break
			out.append(Vector2(part.x + x - passed, lerpf(from, to, share)))
			step += 1
		passed += span
		out.append(Vector2(part.y, lerpf(from, to, smoothstep(0.0, length, passed))))
	return out


## The stations `curve` (metres from the start of `way`) on each of its runs: run -> its stations.
static func _on_runs(way: Array, curve: PackedVector2Array, room: float) -> Dictionary:
	var out := {}
	for part: Array in way:
		var begin: float = part[1]
		var length: float = part[2]
		if begin >= room:
			break
		var here := PackedVector2Array([Vector2(0.0, at_stations(curve, begin))])
		for station in curve:
			var at := station.x - begin
			if at > here[here.size() - 1].x + NEAR_M and at < length - NEAR_M:
				here.append(Vector2(at, station.y))
		here.append(Vector2(length, at_stations(curve, begin + length)))
		if here[here.size() - 2].y == here[here.size() - 1].y:
			here.remove_at(here.size() - 1)
		var list := PackedVector2Array()
		for station in here:
			list.append(station if part[0] & 1 == 0 else Vector2(length - station.x, station.y))
		list.sort()
		out[part[0] >> 1] = list
	return out
