# gdlint: disable=max-file-lines,max-public-methods
class_name TownPaving
extends RefCounted
## What is paved beside and on the real roads of the towns (TASK-274b): sidewalks with kerbs, green
## strips and street bays from the zones of TownGround (ADR 0048) and the rules of
## data/visuals/town_paving.tres; which foot ways are left out; the cycle and park paths.
## Pure geometry in metres on the RoadRibbons courses, no randomness but hashes. RoadRibbonChunks
## asks it while it plans a cell: `look(run)` (null = the run is drawn as before), `arm` for
## RoadJunctions. TownPavingMesh draws the looks, TownParking the car parks.
##
## A street is cut into its cross sections (RoadRibbons, at most 4 m apart); every interval gets
## what the zone's row allows in the room beside it (TownPavingRoom: footprints, railway beds, a
## second carriageway), then widths are smoothed so that they never exceed the room of an interval.
## Made on the main thread, `prepare` on a worker; read-only after it but for the caches (any
## thread).

const LANE := TownPavingLook.Lane
const PAINT := TownPavingLook.Paint
const ZONE := TownGroundRules.Zone
## Bisections of a border crossing on a 4 m interval (0.25 mm).
const CUT_STEPS := 14
## Cosine of the angle within which another road runs along beside a street.
const PARALLEL_DOT := 0.9
const FOOT_CLASS := 6
## Foot ways planned by one part of warm_foot_ways.
const FOOT_WAYS_PER_PART := 64
## A tree this near to a paved edge still stands on it (metres).
const TRUNK_M := 0.3
const SERVICE_CLASS := 5
## Cosine of the bend up to which one street carries another on at their common end.
const JOINT_DOT := 0.85
## A stretch of a village road is followed over at most this many run ends.
const MAX_JOINTS := 64
const HASH_X := 73856093
const HASH_Y := 19349663

var rules: TownPavingRules
var ground: TownGround
var footprints: BuildingFootprints
## Railways: Array of [PackedVector2Array line, bed half width, Rect2 around both], metres.
var rails: Array = []
## Callable(point: Vector2 metres) -> bool, thread-safe; invalid: no water.
var water := Callable()
## Per run (after `prepare`): 1 = no part of it is drawn; what RoadJunctions leaves out.
var skip := PackedByteArray()
## The markings of the car parks and squares (after `prepare`).
var parking: TownParking
var pitches: TownPitches

var _roads: RoadGeometry
var _courses: Array[PackedVector2Array] = []
var _widths: RoadDrawnWidths
var _elevation: RoadElevation
## Callable(box: Rect2, metres) -> PackedInt32Array of the runs near it.
var _runs_in := Callable()
var _cycle := {}
var _cycle_paths: TownCyclePaths
var _parks: Array[TownArea] = []
var _park_boxes: Array[Rect2] = []
## Run -> TownPavingLook or null.
var _looks := {}
var _mutex := Mutex.new()
var _ready_mutex := Mutex.new()
var _prepared := false
var _based := false
var _tried := false
## The foot ways that may be skipped (_may_skip).
var _foot_ways := PackedInt32Array()
## Arms of the streets (class 1-4) and of all roads (1-5) per node key; ends of the streets.
var _street_arms := {}
var _road_arms := {}
var _street_ends := {}
## Vector3i(node key, run) of a village stretch -> its side.
var _village_sides := {}


## The paving of `town` over the footprints `buildings` (null: none); null without town ground.
static func of(
	town: TownGround, buildings: BuildingFootprints, table: TownPavingRules = null
) -> TownPaving:
	if town == null or not town.has_data():
		return null
	var out := TownPaving.new()
	out.rules = table if table != null else TownPavingRules.shipped()
	out.ground = town
	out.footprints = buildings
	TownGroundRules.shipped()
	return out


## A railway along `line` whose bed reaches `half` metres to both sides.
func add_rail(line: PackedVector2Array, half: float) -> void:
	if line.is_empty():
		return
	var box := Rect2(line[0], Vector2.ZERO)
	for p in line:
		box = box.expand(p)
	rails.append([line, half, box.grow(half)])


## Reads the roads of `index` once, before its first plan (any thread; later calls return at once).
func prepare(index: RoadRibbonChunks) -> void:
	prepare_for(index.roads(), index.courses(), index.widths(), index.runs_in, index.elevation())


func prepare_for(
	roads: RoadGeometry,
	courses: Array[PackedVector2Array],
	widths: RoadDrawnWidths,
	runs_in: Callable,
	elevation: RoadElevation = null
) -> void:
	_base_once(_make_base.bind(roads, courses, widths, runs_in, elevation))
	if _prepared:
		return
	# Outside the lock: the looks are cached, two threads find the same.
	var found := _find_skipped()
	_ready_mutex.lock()
	if not _prepared:
		skip = found
		_prepared = true
	_ready_mutex.unlock()


## The first part of prepare: after it look() works, on any thread. The foot ways that may be
## skipped are then planned on the whole pool (warm_foot_ways) and prepare finds their looks made.
func prepare_base(index: RoadRibbonChunks) -> void:
	if not _based:
		_base_once(
			_make_base.bind(
				index.roads(), index.courses(), index.widths(), index.runs_in, index.elevation()
			)
		)


## Runs `make` on the first thread that comes; the others wait for it. The lock only spans this one
## call: a script error in `make` ends `make`, not this function, so the lock is always given back
## (and the work is not tried again).
func _base_once(make: Callable) -> void:
	if _based:
		return
	_ready_mutex.lock()
	if not _tried:
		_tried = true
		make.call()
		_based = true
	_ready_mutex.unlock()


func _make_base(
	roads: RoadGeometry,
	courses: Array[PackedVector2Array],
	widths: RoadDrawnWidths,
	runs_in: Callable,
	elevation: RoadElevation
) -> void:
	_roads = roads
	_courses = courses
	_widths = widths
	_runs_in = runs_in
	_elevation = elevation
	_cycle = ground.cycle_ways()
	var kinds := TownPavingRules.kinds_of(rules.park_tags)
	for area in ground.areas():
		if area.kind in kinds:
			_parks.append(area)
			_park_boxes.append(area.bounds())
	parking = TownParking.new(self)
	pitches = TownPitches.new(ground, TownGreenRules.active())
	_count_arms()
	var cycles := PackedInt32Array()
	for run in _roads.run_count():
		if _may_skip(run):
			_foot_ways.append(run)
		elif _roads.run_classes[run] == FOOT_CLASS and is_cycle(run) and _courses[run].size() > 1:
			if not _roads.run_has_flag(run, RoadGeometry.FLAG_TUNNEL):
				cycles.append(run)
	_cycle_paths = TownCyclePaths.new(self, cycles)


## The parts of warm_foot_ways.
func foot_way_parts() -> int:
	return ceili(_foot_ways.size() / float(FOOT_WAYS_PER_PART))


## Plans the looks of part `n` of the foot ways that may be skipped (any thread; look() keeps them).
func warm_foot_ways(n: int) -> void:
	var first := n * FOOT_WAYS_PER_PART
	for i in range(first, mini(first + FOOT_WAYS_PER_PART, _foot_ways.size())):
		look(_foot_ways[i])


func _count_arms() -> void:
	for run in _roads.run_count():
		var class_id := _roads.run_classes[run]
		var course := _courses[run]
		if class_id < 1 or class_id > SERVICE_CLASS or course.size() < 2:
			continue
		if _roads.run_has_flag(run, RoadGeometry.FLAG_TUNNEL):
			continue
		var last := course.size() - 1
		for k in course.size():
			var node := RoadCurves.key(course[k])
			var arms := 1 if k == 0 or k == last else 2
			_road_arms[node] = int(_road_arms.get(node, 0)) + arms
			if class_id <= TownPavingRules.LAST_CLASS:
				_street_arms[node] = int(_street_arms.get(node, 0)) + arms
				if arms == 1:
					(_street_ends.get_or_add(node, []) as Array).append(Vector2i(run, k))


## Foot ways no part of which is drawn: their junctions and ends count as if they did not exist.
func _find_skipped() -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(_roads.run_count())
	for run in _foot_ways:
		if look(run).drawn.count(1) == 0:
			out[run] = 1
	return out


## As `skip`, known before prepare has found them all.
func skips(run: int) -> bool:
	if _prepared:
		return skip[run] != 0
	return _may_skip(run) and look(run).drawn.count(1) == 0


## Whether `p` (metres) is on a sidewalk, a street bay, a painted cycle or park path or a row of a
## car park, as drawn. Any thread, after prepare_base.
func paved_at(p: Vector2) -> bool:
	for run: int in _runs_in.call(Rect2(p, Vector2.ZERO).grow(rules.widest_reach_m(2) + 12.0)):
		var found := look(run)
		if found == null:
			continue
		var foot := _roads.run_classes[run] == FOOT_CLASS
		# Beside the nearest stretch only: past the end of another the distance says nothing.
		var nearest := -1
		var least := INF
		for i in found.intervals():
			var off := p.distance_squared_to(
				Geometry2D.get_closest_point_to_segment(p, found.points[i], found.points[i + 1])
			)
			if off < least:
				least = off
				nearest = i
		if nearest >= 0 and found.drawn[nearest] != 0 and _on_paving(found, nearest, foot, p):
			return true
	return in_car_park(p)


## Whether `p` is on what is paved along interval `i` of the look of `run`, the nearest one to `p`.
func paved_beside(run: int, i: int, p: Vector2) -> bool:
	var found := look(run)
	return found.drawn[i] != 0 and _on_paving(found, i, _roads.run_classes[run] == FOOT_CLASS, p)


## Whether `p` is on a row of bays of a car park.
func in_car_park(p: Vector2) -> bool:
	var bay := rules.parking_bay_m
	for n in parking.areas_in(Rect2(p, Vector2.ZERO)):
		for row in parking.rows(n):
			var from := p - row.start
			var at := from.dot(row.along)
			var across := absf(from.dot(row.heads))
			if at >= 0.0 and at <= row.bays * bay.x and across <= bay.y * 0.5 + TRUNK_M:
				return true
	return false


func _on_paving(found: TownPavingLook, i: int, foot: bool, p: Vector2) -> bool:
	var a := found.points[i]
	var b := found.points[i + 1]
	var near := Geometry2D.get_closest_point_to_segment(p, a, b)
	var off := near.distance_to(p)
	if foot:
		return (
			off <= found.half_most(i) + TRUNK_M
			and found.ext[i] >> TownPavingLook.PAINT_SHIFT & 7 != 0
		)
	var side := 1 if (b - a).cross(p - a) >= 0.0 else 0
	var at := found.along[i] + a.distance_to(near)
	var lanes := found.side_at(i, at, side)
	var beside := off - found.half_at(i, at)
	if beside <= 0.0 or lanes[LANE.OUTER] <= 0.0:
		return false
	return (
		beside <= lanes[LANE.BAY]
		or (beside >= lanes[LANE.INNER] - TRUNK_M and beside <= lanes[LANE.OUTER] + TRUNK_M)
	)


## Whether `run` is a foot way in the town with all its vertices: only such a way is worth a look.
func _may_skip(run: int) -> bool:
	if (
		_roads.run_classes[run] != FOOT_CLASS
		or _courses[run].size() < 2
		or _roads.run_has_flag(run, RoadGeometry.FLAG_BRIDGE)
		or _cycle.has(_roads.run_way_ids[run])
	):
		return false
	for p in _courses[run]:
		if rules.drop_foot_ways_by_zone[ground.zone_at(p)] == 0:
			return false
	return true


## Whether `run` is a cycle path.
func is_cycle(run: int) -> bool:
	return _cycle.has(_roads.run_way_ids[run])


## What is paved along `run`; null = drawn as before. Cached; any thread.
func look(run: int) -> TownPavingLook:
	_mutex.lock()
	var known := _looks.has(run)
	var found: TownPavingLook = _looks.get(run)
	_mutex.unlock()
	if known:
		return found
	found = _make(run)
	_mutex.lock()
	if _looks.has(run):
		found = _looks[run]  # another thread was faster: one object for all
	else:
		_looks[run] = found
	_mutex.unlock()
	return found


## How the arm of a junction that leaves `at` metres along `run` in direction `step` (1 / -1) is
## drawn: null (as before) or its look; `dropped(run, at, step)` tells whether it is drawn at all.
func dropped(run: int, at: float, step: int) -> bool:
	var found := look(run)
	return found != null and found.drawn[found.interval_at(at + 0.05 * step, step)] == 0


func _make(run: int) -> TownPavingLook:
	var class_id := _roads.run_classes[run]
	if _courses[run].size() < 2 or class_id < 2 or class_id > FOOT_CLASS:
		return null
	if class_id == FOOT_CLASS:
		return _foot_look(run)
	if _roads.run_has_flag(run, RoadGeometry.FLAG_BRIDGE):
		return null
	return _street_look(run, class_id)


# --- cycle and foot paths ---


## What a foot way meets at a point: its zone, + 16 inside a park of the town.
func _foot_state(p: Vector2) -> int:
	var zone := int(ground.zone_at(p))
	if rules.drop_foot_ways_by_zone[zone] == 0:
		return zone
	return zone + (16 if _in_park(p) else 0)


func _in_park(p: Vector2) -> bool:
	for i in _parks.size():
		if not _park_boxes[i].has_point(p):
			continue
		var inside := false
		for ring in _parks[i].rings:
			if Geometry2D.is_point_in_polygon(p, ring):
				inside = not inside
		if inside:
			return true
	return false


func _foot_look(run: int) -> TownPavingLook:
	var cycle := is_cycle(run)
	var bridge := _roads.run_has_flag(run, RoadGeometry.FLAG_BRIDGE)
	var made := _sectioned(run, _foot_state)
	var out: TownPavingLook = made[0]
	var states: PackedInt32Array = made[1]
	var changed := false
	var surface := _roads.run_surfaces[run]
	for i in states.size():
		var zone := states[i] & 15
		if cycle:
			_paint(out, i, PAINT.CYCLE_PATH)
			out.set_half(i, rules.cycle_m * 0.5)
			changed = true
		elif rules.drop_foot_ways_by_zone[zone] != 0:
			var paved := surface == 0 or surface == RoadStyles.SURFACE_ASPHALT
			if bridge and not paved:
				continue  # as before, also in a town
			if bridge or states[i] >= 16 and paved:
				_paint(out, i, PAINT.PARK_PAVERS if surface == 0 else PAINT.ASPHALT)
				out.set_half(i, rules.park_path_m * 0.5)
			else:
				out.drawn[i] = 0
			changed = true
		elif rules.sides_by_zone[zone] == TownPavingRules.Sides.ONE and not bridge:
			if _beside_walk((out.points[i] + out.points[i + 1]) * 0.5):
				out.drawn[i] = 0
				changed = true
	if cycle:
		_mark_symbols(run, out)
	return out if changed else null


## Gives every interval the painted bicycle that reaches into it (TownCyclePaths).
func _mark_symbols(run: int, out: TownPavingLook) -> void:
	out.symbols.resize(out.intervals())
	out.symbols.fill(INF)
	out.symbols_against = _cycle_paths.runs_against(run)
	var beside := rules.cycle_symbol_m.y * 0.5
	for at in _cycle_paths.symbols(run):
		for i in range(out.interval_at(at - beside), out.interval_at(at + beside, -1) + 1):
			out.symbols[i] = at


static func _paint(out: TownPavingLook, i: int, paint: TownPavingLook.Paint) -> void:
	out.ext[i] = TownPavingLook.CLEAN | (paint << TownPavingLook.PAINT_SHIFT)


## Whether `p` is on or within village_drop_m of a street's sidewalk.
func _beside_walk(p: Vector2) -> bool:
	var reach := rules.village_drop_m + 12.0
	for run: int in _runs_in.call(Rect2(p, Vector2.ZERO).grow(reach)):
		var class_id := _roads.run_classes[run]
		if class_id < TownPavingRules.FIRST_CLASS or class_id > TownPavingRules.LAST_CLASS:
			continue
		var street := look(run)
		if street == null:
			continue
		for i in street.intervals():
			var a := street.points[i]
			var b := street.points[i + 1]
			if not Rect2(a.min(b), (b - a).abs()).grow(reach).has_point(p):
				continue
			var near := Geometry2D.get_closest_point_to_segment(p, a, b)
			var side := 1 if (b - a).cross(p - a) >= 0.0 else 0
			var outer := street.lanes[TownPavingLook.lane(i, side, 0) + LANE.OUTER]
			if (
				outer > 0.0
				and near.distance_to(p) <= street.half_most(i) + outer + rules.village_drop_m
			):
				return true
	return false


# --- streets ---


func _street_look(run: int, class_id: int) -> TownPavingLook:
	var made := _sectioned(run, func(p: Vector2) -> int: return int(ground.zone_at(p)))
	var out: TownPavingLook = made[0]
	var zones: PackedInt32Array = made[1]
	var count := zones.size()
	var clean := false
	var walks := false
	for i in count:
		clean = clean or rules.clean_edge_by_zone[zones[i]] != 0
		walks = walks or rules.walk_width_m(zones[i], class_id) > 0.0
	if not clean and not walks:
		return null
	# A raised road (deck or embankment) keeps the look of the open country and has no sidewalk.
	var profile: RoadElevation.Profile = _elevation.profile(run) if _elevation != null else null
	var raised := PackedByteArray()
	raised.resize(count)
	if profile != null:
		for i in count:
			var middle := (out.along[i] + out.along[i + 1]) * 0.5
			raised[i] = 1 if profile.height_at(middle) > RoadElevation.NONE else 0
	var unpaved := RoadRibbons.styles().surface(_roads.run_style(run))
	for i in count:
		if raised[i] != 0 or rules.clean_edge_by_zone[zones[i]] == 0:
			continue
		if unpaved != RoadStyles.SURFACE_ASPHALT:
			_paint(out, i, _service_paint(run, (out.points[i] + out.points[i + 1]) * 0.5))
		else:
			out.ext[i] = TownPavingLook.CLEAN
	if walks and not _is_link(run, out.along[count]):
		_add_walks(run, class_id, out, zones, raised)
	return out


## Whether `run` only links two carriageways (at a roundabout, a break in the median): its sides are
## islands.
func _is_link(run: int, length: float) -> bool:
	if length >= rules.median_m or not _roads.run_has_flag(run, RoadGeometry.FLAG_ONEWAY):
		return false
	var course := _courses[run]
	for tip in [course[0], course[course.size() - 1]]:
		if int(_street_arms.get(RoadCurves.key(tip), 0)) < 3:
			return false
	return true


## An untagged service road on paved ground is asphalt (the lane of a car park); else town gravel.
func _service_paint(run: int, p: Vector2) -> TownPavingLook.Paint:
	if _roads.run_surfaces[run] != 0:
		return PAINT.GRAVEL
	var at := ground.ground_at(p)
	var paved := at >= TownGroundRules.Ground.SETTS and at <= TownGroundRules.Ground.ASPHALT
	return PAINT.ASPHALT if paved else PAINT.GRAVEL


func _add_walks(
	run: int, class_id: int, out: TownPavingLook, zones: PackedInt32Array, raised: PackedByteArray
) -> void:
	var count := zones.size()
	var reach := maxf(rules.strip_room_m, rules.widest_reach_m(class_id))
	var room := _room(out, reach, _obstacles)
	# A road that runs along beside this one; a crossing one is a mouth, drawn over the sidewalk.
	var parallel := _room(out, reach, _carriageways.bind(run, false), PARALLEL_DOT)
	for side in 2:
		for i in count:
			room[side][i] = minf(room[side][i], parallel[side][i])
	var one_way := _roads.run_has_flag(run, RoadGeometry.FLAG_ONEWAY)
	var median: Array[PackedFloat32Array] = []
	if one_way:
		median = _room(out, rules.median_m, _carriageways.bind(run, true), PARALLEL_DOT)
	var bays := _bays(run, class_id, out, zones, room)
	var crossings := _crossings(run, class_id, out.along[count])
	var ones := {}
	var joints := _joint_steps(run)
	for side in 2:
		# Where the sidewalk begins, its width, and the room (0: no sidewalk).
		var inner := PackedFloat32Array()
		inner.resize(count)
		var widths := inner.duplicate()
		var outer := inner.duplicate()
		var bay := inner.duplicate()
		var low := inner.duplicate()
		var strips := _strips(class_id, out, zones, room[side])
		for i in count:
			var zone := zones[i]
			var width := rules.walk_width_m(zone, class_id)
			for at in crossings:
				var before: bool = out.along[i] <= at + rules.lowered_m
				if before and out.along[i + 1] >= at - rules.lowered_m:
					low[i] = 1.0
			if width <= 0.0 or raised[i] != 0:
				continue
			if one_way and median[side][i] < rules.median_m:
				continue
			if rules.sides_by_zone[zone] == TownPavingRules.Sides.ONE:
				if not ones.has(i):
					ones[i] = _village_side(run, out, i, ones)
				if ones[i] != side:
					continue
			if water.is_valid() and _wet(out, i, side, out.half_most(i) + width):
				continue
			var free := room[side][i]
			var first := 0.0
			if bays[side][i] != 0:
				bay[i] = rules.bay_depth_m
				first = rules.bay_depth_m
			elif strips[i] != 0:
				first = rules.strip_m
			if free < rules.walk_min_m:
				continue
			inner[i] = first
			widths[i] = width
			outer[i] = free
		_drop_islands(out, outer, one_way)
		_smooth(out, side, joints, [inner, widths, outer, bay, low])
	for i in count:
		_mark_walks(out, i, zones[i])


## The sidewalk bits of interval `i` from its lanes.
func _mark_walks(out: TownPavingLook, i: int, zone: int) -> void:
	var left := out.has_walk(i, 0)
	var right := out.has_walk(i, 1)
	if not left and not right:
		return
	var bits := out.ext[i]
	if bits & TownPavingLook.CLEAN == 0:
		bits |= TownPavingLook.CLEAN
		if not left:
			bits |= TownPavingLook.RAW_LEFT
		if not right:
			bits |= TownPavingLook.RAW_RIGHT
	bits |= TownPavingLook.KERB | TownPavingLook.WALK
	out.ext[i] = bits | (rules.surface_by_zone[zone] << TownPavingLook.SURFACE_SHIFT)


## TownPavingRoom.beside for the carriageway of `out` as wide as it is drawn: measured from its
## widest place, the metres it is narrower than that added.
func _room(
	out: TownPavingLook, reach: float, gather: Callable, parallel_dot := 0.0
) -> Array[PackedFloat32Array]:
	if not out.tapered:
		var one := out.half[0] if out.intervals() > 0 else 0.0
		return TownPavingRoom.beside(out.points, one, reach, gather, parallel_dot)
	var most := 0.0
	for i in out.intervals():
		most = maxf(most, out.half_most(i))
	var room := TownPavingRoom.beside(out.points, most, reach, gather, parallel_dot)
	for side in 2:
		for i in out.intervals():
			if room[side][i] < reach:
				room[side][i] = minf(room[side][i] + most - out.half_most(i), reach)
	return room


## Takes away the pieces of a sidewalk shorter than `walk_shortest_m` that do not fill the run, or
## the run too when it is `one_way` (the parts of a roundabout between its arms).
func _drop_islands(out: TownPavingLook, outer: PackedFloat32Array, one_way: bool) -> void:
	var count := outer.size()
	var from := 0
	while from < count:
		var to := from
		while to < count and outer[to] > 0.0:
			to += 1
		var short := out.along[to] - out.along[from] < rules.walk_shortest_m
		if short and (one_way or to - from < count):
			for i in range(from, to):
				outer[i] = 0.0
		from = to + 1


## Whether the outer edge of a sidewalk beside interval `i` stands in water.
func _wet(out: TownPavingLook, i: int, side: int, offset: float) -> bool:
	var a := out.points[i]
	var b := out.points[i + 1]
	var t := (b - a).normalized()
	var normal := Vector2(-t.y, t.x) * (1.0 if side == 1 else -1.0)
	return water.call((a + b) * 0.5 + normal * offset)


## 1 per interval with a green strip: the room holds strip_hold_m to both sides.
func _strips(
	class_id: int, out: TownPavingLook, zones: PackedInt32Array, room: PackedFloat32Array
) -> PackedByteArray:
	var count := zones.size()
	var strips := PackedByteArray()
	strips.resize(count)
	if class_id > rules.strip_last_class:
		return strips
	strips.fill(1)
	for i in count:
		if rules.strip_by_zone[zones[i]] == 0:
			strips[i] = 0
		if room[i] >= rules.strip_room_m:
			continue
		var k := i
		while k >= 0 and out.along[k + 1] > out.along[i] - rules.strip_hold_m:
			strips[k] = 0
			k -= 1
		k = i
		while k < count and out.along[k] < out.along[i + 1] + rules.strip_hold_m:
			strips[k] = 0
			k += 1
	return strips


## How much farther out than on `run` the carriageway's edge lies on the street that carries it on,
## at the start (x) and end (y) of the run; the sidewalks of both meet there.
func _joint_steps(run: int) -> Vector2:
	var steps := Vector2.ZERO
	var course := _courses[run]
	for end in 2:
		var tip := course.size() - 1 if end == 1 else 0
		var away := _direction(course, tip)
		var straightest := -JOINT_DOT
		for other: Vector2i in _street_ends.get(RoadCurves.key(course[tip]), []):
			var turn := away.dot(_direction(_courses[other.x], other.y))
			if other.x != run and turn < straightest:
				straightest = turn
				steps[end] = maxf(_tip_half(other.x, other.y) - _tip_half(run, tip), 0.0)
	return steps


## The half width of `run` at its end `tip` (a vertex of its course).
func _tip_half(run: int, tip: int) -> float:
	return _widths.half_at(run, 0.0 if tip == 0 else INF)


## Direction from the end `tip` of `course` into it.
static func _direction(course: PackedVector2Array, tip: int) -> Vector2:
	return (course[1 if tip == 0 else tip - 1] - course[tip]).normalized()


## Writes the lanes of `side` from the numbers per interval in `wanted` ([where the sidewalk begins,
## its width, the room, depth of the bays, lowered kerb]). The line of the sidewalk shifts gently
## (ease_m; `joints`: to the wider road it meets at the run's ends), it narrows before an obstacle
## over about change_m and ends square next to an unpaved interval. At a lowered kerb it reaches the
## kerb across the green strip.
func _smooth(out: TownPavingLook, side: int, joints: Vector2, wanted: Array) -> void:
	var inner: PackedFloat32Array = wanted[0]
	var widths: PackedFloat32Array = wanted[1]
	var room: PackedFloat32Array = wanted[2]
	var bay: PackedFloat32Array = wanted[3]
	var low: PackedFloat32Array = wanted[4]
	var count := inner.size()
	var fast := rules.change_width_m / rules.change_m
	# (street bays begin with a slanted end)
	var slow := fast if bay.count(0.0) < count else rules.change_width_m / rules.ease_m
	var from := 0
	while from < count:
		if room[from] <= 0.0:
			from += 1
			continue
		var to := from
		while to < count and room[to] > 0.0:
			to += 1
		var line := _eased(out, inner, from, to, slow)
		var wide := _eased(out, widths, from, to, fast)
		var free := _eased(out, room, from, to, fast)
		var flush := PackedFloat32Array()
		for i in range(from, to):
			flush.append(0.0 if low[i] > 0.0 else rules.strip_room_m)
		var paved := _eased(out, flush, 0, to - from, fast, from)
		for i in range(from, to):
			for end in 2:
				var at := TownPavingLook.lane(i, side, end)
				var s := i + end - from
				var first := line[s] + _joint_shift(out, joints, i + end)
				var last := minf(first + wide[s], free[s])
				out.lanes[at + LANE.OUTER] = last
				first = maxf(minf(first, last - rules.walk_min_m), 0.0)
				var next := clampi(i + (1 if end == 1 else -1), from, to - 1)
				if bay[i] > 0.0:
					out.lanes[at + LANE.BAY] = minf(minf(bay[i], bay[next]), minf(line[s], first))
				out.lanes[at + LANE.INNER] = first if bay[i] > 0.0 else minf(first, paved[s])
		from = to
	for i in count:
		for end in 2:
			var next := clampi(i + (1 if end == 1 else -1), 0, count - 1)
			out.lanes[TownPavingLook.lane(i, side, end) + LANE.LOW] = maxf(low[i], low[next])


## Metres the sidewalk lies farther out at section `s` because of `joints` (_joint_steps).
func _joint_shift(out: TownPavingLook, joints: Vector2, s: int) -> float:
	if joints == Vector2.ZERO:
		return 0.0
	var length := out.along[out.along.size() - 1]
	var near := 1.0 - smoothstep(0.0, rules.ease_m, out.along[s])
	var far := 1.0 - smoothstep(0.0, rules.ease_m, length - out.along[s])
	return maxf(joints.x * near, joints.y * far)


## Per section `from` .. `to` of the look the values of the intervals `from` .. `to` - 1 (`values`
## starts at interval `offset`): the lower of the two beside it, rising by at most `rate` per metre.
static func _eased(
	out: TownPavingLook, values: PackedFloat32Array, from: int, to: int, rate: float, offset := 0
) -> PackedFloat32Array:
	var eased := PackedFloat32Array()
	for s in range(from, to + 1):
		eased.append(minf(values[maxi(s - 1, from)], values[mini(s, to - 1)]))
	for k in range(1, eased.size()):
		var s := from + offset + k
		eased[k] = minf(eased[k], eased[k - 1] + rate * (out.along[s] - out.along[s - 1]))
	for k in range(eased.size() - 2, -1, -1):
		var s := from + offset + k
		eased[k] = minf(eased[k], eased[k + 1] + rate * (out.along[s + 1] - out.along[s]))
	return eased


## Metres along `run` where a zebra crosses it: on the minor arm of a junction (the furniture
## rule JUNCTION_MINOR, TASK-218a).
func _crossings(run: int, class_id: int, length: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var table := RoadRibbons.furniture_rules()
	if table == null:
		return out
	for row in table.rows:
		if (
			row.kind != RoadFurnitureRules.Kind.ZEBRA
			or row.mode != RoadFurnitureRule.Mode.JUNCTION_MINOR
			or row.road_class != class_id
		):
			continue
		for last in 2:
			var course := _courses[run]
			var node := RoadCurves.key(course[course.size() - 1] if last == 1 else course[0])
			if int(_street_arms.get(node, 0)) >= 3:
				out.append(length - row.distance_m if last == 1 else row.distance_m)
	return out


# --- street bays ---


## Per side 1 on the intervals with street bays: `bay_share` of the stretches between two street
## junctions, on the side with more room for them, away from the junctions of every road.
func _bays(
	run: int,
	class_id: int,
	out: TownPavingLook,
	zones: PackedInt32Array,
	room: Array[PackedFloat32Array]
) -> Array[PackedByteArray]:
	var count := zones.size()
	var none := PackedByteArray()
	none.resize(count)
	var result: Array[PackedByteArray] = [none, none.duplicate()]
	var wanted := false
	for zone in zones:
		wanted = wanted or rules.bays_by_zone[zone] != 0
	if class_id != rules.bay_class or not wanted:
		return result
	# The nodes on the run: where the stretches end and what the bays keep away from.
	var near := PackedFloat32Array()
	var stops := PackedFloat32Array([0.0])
	var keys: Array[Vector2i] = [RoadCurves.key(_courses[run][0])]
	var total := 0.0
	var course := _courses[run]
	for k in course.size():
		if k > 0:
			total += course[k - 1].distance_to(course[k])
		var node := RoadCurves.key(course[k])
		if int(_road_arms.get(node, 0)) >= 3:
			near.append(total)
		if k > 0 and int(_street_arms.get(node, 0)) >= 3:
			stops.append(total)
			keys.append(node)
	stops.append(total + 1.0)
	var chosen := PackedByteArray()
	for n in keys.size():
		var mixed := (keys[n].x * HASH_X) ^ (keys[n].y * HASH_Y)
		chosen.append(1 if RoadStyles.grassy_hash(mixed, n) < rules.bay_share else 0)
	if chosen.count(1) == 0:
		return result
	var need := rules.bay_depth_m + rules.walk_min_m
	var roads := _room(out, need, _carriageways.bind(run, false))
	var stretch := 0
	var fits: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]
	for i in count + 1:
		if i == count or out.along[i] >= stops[stretch + 1] - 0.01:
			var side := 1 if fits[1].size() >= fits[0].size() else 0
			_mark_bays(out, fits[side], result[side])
			fits = [PackedInt32Array(), PackedInt32Array()]
			stretch = mini(stretch + 1, keys.size() - 1)
		if i == count or chosen[stretch] == 0 or rules.bays_by_zone[zones[i]] == 0:
			continue
		var clear := true
		for at in near:
			if (
				out.along[i + 1] > at - rules.bay_junction_m
				and out.along[i] < at + rules.bay_junction_m
			):
				clear = false
		for side in 2:
			if clear and room[side][i] >= need and roads[side][i] >= need:
				fits[side].append(i)
	return result


## Marks the runs of `intervals` that are long enough for two bays between their slanted ends.
func _mark_bays(out: TownPavingLook, intervals: PackedInt32Array, marks: PackedByteArray) -> void:
	var from := 0
	for k in intervals.size():
		if k + 1 < intervals.size() and intervals[k + 1] == intervals[k] + 1:
			continue
		var length := out.along[intervals[k] + 1] - out.along[intervals[from]]
		if length >= 2.0 * rules.bay_length_m + 2.0 * rules.change_m:
			for i in range(intervals[from], intervals[k] + 1):
				marks[i] = 1
		from = k + 1


# --- the one-sided sidewalk of a large village ---


## The side with the sidewalk at interval `i`: that of its stretch between two street junctions,
## followed over run ends that are no junction.
func _village_side(run: int, out: TownPavingLook, i: int, known: Dictionary) -> int:
	# The interval before it lies in the same stretch unless a junction is between them.
	if known.has(i - 1) and int(_street_arms.get(RoadCurves.key(out.points[i]), 0)) < 3:
		return known[i - 1]
	var stretch := _stretch(run, (out.along[i] + out.along[i + 1]) * 0.5)
	var first: Array = stretch[0]
	var own := 1
	for part: Array in stretch:
		if part[0] == run and part[1] <= out.along[i + 1] and part[2] >= out.along[i]:
			own = part[3]
		if part[0] < first[0] or (part[0] == first[0] and part[1] < first[1]):
			first = part
	var name := Vector3i(first[0], roundi(float(first[1]) * 10.0), 0)
	_mutex.lock()
	var side: int = _village_sides.get(name, -1)
	_mutex.unlock()
	if side < 0:
		side = _built_side(stretch, first[3])
		_mutex.lock()
		_village_sides[name] = side
		_mutex.unlock()
	# `side` counts in the direction of the stretch's first part.
	return side if own == first[3] else 1 - side


## The parts of the stretch around `at` metres along `run`: [[run, from, to, direction (1 when the
## stretch runs with the run)]].
func _stretch(run: int, at: float) -> Array:
	var parts: Array = []
	var seen := {run: true}
	for way: int in [1, -1]:
		var here := run
		var with := way
		var from := at
		for _joint in MAX_JOINTS:
			var walked := _to_junction(here, from, with)
			var direction := with * way
			if here == run and not parts.is_empty():
				# The first part again, now to the other side.
				parts[0][1] = minf(parts[0][1], walked[0])
				parts[0][2] = maxf(parts[0][2], walked[0])
			else:
				parts.append([here, minf(from, walked[0]), maxf(from, walked[0]), direction])
			if walked[1]:
				break
			var course := _courses[here]
			var last := course.size() - 1
			var next := Vector2i(-1, 0)
			for end: Vector2i in _street_ends.get(
				RoadCurves.key(course[last] if with > 0 else course[0]), []
			):
				if not seen.has(end.x):
					next = end
			if next.x < 0:
				break
			seen[next.x] = true
			here = next.x
			with = 1 if next.y == 0 else -1
			from = 0.0 if with > 0 else _length(here)
	return parts


## [metres along `run` of the next street junction from `from` in direction `way`, or of the run's
## end; whether it is a junction].
func _to_junction(run: int, from: float, way: int) -> Array:
	var course := _courses[run]
	var total := 0.0
	var best := 0.0
	for k in course.size():
		if k > 0:
			total += course[k - 1].distance_to(course[k])
		if int(_street_arms.get(RoadCurves.key(course[k]), 0)) < 3:
			continue
		if way > 0 and total > from:
			return [total, true]
		if way < 0 and total < from:
			best = total
	if way > 0:
		return [total, false]
	return [best, best > 0.0 or int(_street_arms.get(RoadCurves.key(course[0]), 0)) >= 3]


func _length(run: int) -> float:
	var total := 0.0
	var course := _courses[run]
	for k in range(1, course.size()):
		total += course[k - 1].distance_to(course[k])
	return total


## The side (in the direction of the parts with `direction`) with more buildings within side_look_m
## of the road, ties to the right.
func _built_side(stretch: Array, direction: int) -> int:
	if footprints == null:
		return 1
	# Building -> [distance, side] at its nearest point of the stretch.
	var nearest := {}
	for part: Array in stretch:
		var course := _courses[part[0]]
		var half := _widths.half(part[0])
		var total := 0.0
		for k in range(1, course.size()):
			var a := course[k - 1]
			var b := course[k]
			var length := a.distance_to(b)
			total += length
			if total <= part[1] or total - length >= part[2] or length <= 0.0:
				continue
			var box := Rect2(a.min(b), (b - a).abs()).grow(half + rules.side_look_m)
			for building in footprints.candidates(box):
				var bounds := footprints.bounds(building)
				var centre := bounds.get_center()
				var at := Geometry2D.get_closest_point_to_segment(centre, a, b)
				var d := at.distance_to(at.clamp(bounds.position, bounds.end))
				if d > half + rules.side_look_m:
					continue
				if nearest.has(building) and nearest[building][0] <= d:
					continue
				var right := (b - a).cross(centre - a) >= 0.0
				nearest[building] = [d, 1 if right == (part[3] == direction) else 0]
	var counts := [0, 0]
	for found: Array in nearest.values():
		counts[found[1]] += 1
	return 1 if counts[1] >= counts[0] else 0


# --- sections and obstacles ---


## [the look of `run` as it is drawn before: its sections and those where `state` (Callable(point)
## -> int) changes; per interval the state].
func _sectioned(run: int, state: Callable) -> Array:
	var out := TownPavingLook.new()
	var dense := _widths.sections(run)
	var points: PackedVector2Array = dense[0]
	var along: PackedFloat32Array = dense[1]
	var states := PackedInt32Array()
	var here: int = state.call(points[0])
	out.points.append(points[0])
	out.along.append(along[0])
	for k in range(1, points.size()):
		var next: int = state.call(points[k])
		if next != here:
			var lo := 0.0
			var hi := 1.0
			for _step in CUT_STEPS:
				var middle := (lo + hi) * 0.5
				if state.call(points[k - 1].lerp(points[k], middle)) == here:
					lo = middle
				else:
					hi = middle
			if lo > 0.0 and hi < 1.0:
				out.points.append(points[k - 1].lerp(points[k], hi))
				out.along.append(lerpf(along[k - 1], along[k], hi))
				states.append(here)
			if hi < 1.0:
				here = next
		out.points.append(points[k])
		out.along.append(along[k])
		states.append(here)
		here = next
	var count := states.size()
	out.drawn.resize(count)
	out.drawn.fill(1)
	out.ext.resize(count)
	if _widths.is_tapered(run):
		out.tapered = true
		for i in count:
			out.half.append(_widths.half_at(run, out.along[i]))
			out.half_to.append(_widths.half_at(run, out.along[i + 1]))
	else:
		out.half.resize(count)
		out.half.fill(_widths.level(run))
		out.half_to = out.half.duplicate()
	out.lanes.resize(count * 4 * LANE.COUNT)
	return [out, states]


## Footprints and railway beds near `box`.
func _obstacles(box: Rect2) -> TownPavingRoom.Edges:
	var edges := TownPavingRoom.Edges.new()
	if footprints != null:
		for i in footprints.candidates(box):
			if footprints.is_point(i):
				var at := footprints.anchor(i)
				edges.points.append(at)
				edges.points.append(at)
				edges.pads.append(footprints.point_radius_m(i))
			else:
				edges.add_ring(footprints.rings(i)[0])
	for rail: Array in rails:
		if (rail[2] as Rect2).intersects(box, true):
			edges.add_line(rail[0], rail[1], box)
	return edges


## The carriageways near `box` but `own`'s: of every road (classes 1-5), or only of the one-way
## streets.
func _carriageways(box: Rect2, own: int, one_way: bool) -> TownPavingRoom.Edges:
	var edges := TownPavingRoom.Edges.new()
	for run: int in _runs_in.call(box):
		var class_id := _roads.run_classes[run]
		if run == own or class_id < 1 or class_id > SERVICE_CLASS:
			continue
		if one_way and (class_id > 4 or not _roads.run_has_flag(run, RoadGeometry.FLAG_ONEWAY)):
			continue
		if not _widths.is_tapered(run):
			edges.add_line(_courses[run], _widths.half(run), box)
			continue
		var outline := _widths.outline(run)
		edges.add_outline(outline[0], outline[1], _widths.half(run), box)
	return edges


## The legs of the roads and railways near `box`: [ends, half width with the sidewalk it may have].
func road_legs(box: Rect2) -> Array:
	var out: Array = []
	for run: int in _runs_in.call(box):
		var class_id := _roads.run_classes[run]
		if class_id < 1 or class_id > SERVICE_CLASS:
			continue
		var outline := _widths.outline(run)
		var course: PackedVector2Array = outline[0]
		for k in range(1, course.size()):
			var a := course[k - 1]
			var b := course[k]
			var zone := ground.zone_at((a + b) * 0.5)
			var half := maxf(outline[1][k - 1], outline[1][k]) + rules.reach_m(zone, class_id)
			if Rect2(a.min(b), (b - a).abs()).grow(half).intersects(box, true):
				out.append([PackedVector2Array([a, b]), half])
	for rail: Array in rails:
		var line: PackedVector2Array = rail[0]
		if not (rail[2] as Rect2).intersects(box, true):
			continue
		for k in range(1, line.size()):
			var a := line[k - 1]
			var b := line[k]
			if Rect2(a.min(b), (b - a).abs()).grow(rail[1]).intersects(box, true):
				out.append([PackedVector2Array([a, b]), rail[1]])
	return out


## How many arms of roads of class 1-5 meet at `p` (a vertex of a course).
func arms_at(p: Vector2) -> int:
	return _road_arms.get(RoadCurves.key(p), 0)


## The runs near `box` (metres), ascending.
func runs_near(box: Rect2) -> PackedInt32Array:
	return _runs_in.call(box)


func roads() -> RoadGeometry:
	return _roads


func course(run: int) -> PackedVector2Array:
	return _courses[run]


func half_width(run: int) -> float:
	return _widths.half(run)


## The legs of the ways a plant beside `run` keeps clear of near `box`: [a, b, half width with its
## sidewalk] of every other road, cycle and park path; not the road that only carries `run` on.
func legs_beside(run: int, box: Rect2) -> Array:
	var out: Array = []
	var own := _courses[run]
	var ends: Array[Vector2i] = []
	for tip in [own[0], own[own.size() - 1]]:
		if int(_road_arms.get(RoadCurves.key(tip), 0)) == 2:
			ends.append(RoadCurves.key(tip))
	for other: int in _runs_in.call(box):
		var outline := _widths.outline(other)
		var line: PackedVector2Array = outline[0]
		if other == run or line.size() < 2 or _roads.run_has_flag(other, RoadGeometry.FLAG_TUNNEL):
			continue
		if skips(other):
			continue
		if RoadCurves.key(line[0]) in ends or RoadCurves.key(line[line.size() - 1]) in ends:
			continue
		for k in range(1, line.size()):
			var a := line[k - 1]
			var b := line[k]
			var half := maxf(outline[1][k - 1], outline[1][k])
			if not Rect2(a.min(b), (b - a).abs()).grow(half + 8.0).intersects(box, true):
				continue
			var zone := ground.zone_at((a + b) * 0.5)
			out.append([a, b, half + rules.reach_m(zone, _roads.run_classes[other])])
	return out


## The room for a corner between two sidewalks: metres from `p` to the nearest footprint, at most
## `reach`.
func corner_room(p: Vector2, reach: float) -> float:
	return footprints.signed_distance(p, reach) if footprints != null else reach
