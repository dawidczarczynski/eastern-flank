class_name TownStreetGreen
extends RefCounted
## What grows along the streets of the towns (TASK-274c): the lines of street trees in the middle of
## the green strips TownPaving left between kerb and sidewalk, and the clipped hedges behind the
## sidewalks. Lines only, in metres, once per map on worker threads: TreeLines plants the trees
## (Kind.STREET) and TownPlaces the hedges on the GPU. Pure, no randomness but a hash of the street
## and the stretch.

const LANE := TownPavingLook.Lane
const STEP_M := 2.0
## The course is asked for its neighbours in parts of this length.
const PART_M := 48.0
const HEDGE_SALT := 0x7D01
## Two lines whose ends are nearer than this are one row of trees (a street that goes on in another
## run); the row on the other side of a street is further away.
const JOINT_M := 2.5

var trees: Array[PackedVector2Array] = []
var hedges: Array[PackedVector2Array] = []
## The sidewalks of the villages, where the plants of the open country grow on: [from, to, half].
var walks: Array = []

var _paving: TownPaving
var _map: TownGreenMap
var _rules: TownGreenRules
var _seed := 0
var _runs := PackedInt32Array()
var _parts: Array = []


## The green along the streets of `paving` (prepare_base).
static func plan(paving: TownPaving, map: TownGreenMap, seed_value: int) -> TownStreetGreen:
	var out := of(paving, map, seed_value)
	for n in out.count():
		out.work(n)
	out.collect()
	return out


## The streets to plan: `work(n)` for every n below `count()` on any threads, then `collect`.
static func of(paving: TownPaving, map: TownGreenMap, seed_value: int) -> TownStreetGreen:
	var out := TownStreetGreen.new()
	out._paving = paving
	out._map = map
	out._rules = map.rules
	out._seed = seed_value & 0xFFFFFFFF
	for run in paving.roads().run_count():
		if out._wanted(run):
			out._runs.append(run)
	out._parts.resize(out._runs.size())
	return out


func count() -> int:
	return _runs.size()


func work(n: int) -> void:
	_parts[n] = _plan_run(_runs[n])


func collect() -> void:
	for part: Array in _parts:
		trees.append_array(part[0])
		hedges.append_array(part[1])
		walks.append_array(part[2])
	trees = joined(trees)
	_parts.clear()
	_paving = null


## `lines` with every two that meet end to end made one, so that the trees keep their distance over
## the joint (TreeLines spaces them from the start of a line). A pure function of the lines.
static func joined(lines: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var tips := {}
	for n in lines.size():
		for end in 2:
			var cell := Vector2i((_tip(lines[n], end) / JOINT_M).floor())
			(tips.get_or_add(cell, []) as Array).append(n * 2 + end)
	var used := PackedByteArray()
	used.resize(lines.size())
	var out: Array[PackedVector2Array] = []
	for n in lines.size():
		if used[n] != 0:
			continue
		used[n] = 1
		var line := lines[n]
		for end in [1, 0]:
			var next := _next(lines, tips, used, _tip(line, end))
			while next >= 0:
				@warning_ignore("integer_division")
				var other := next / 2
				used[other] = 1
				var more := lines[other].duplicate()
				# The end that touches comes first behind the line, last before it.
				if (next % 2 == 1) == (end == 1):
					more.reverse()
				line = _linked(line, more) if end == 1 else _linked(more, line)
				next = _next(lines, tips, used, _tip(line, end))
		out.append(line)
	return out


static func _tip(line: PackedVector2Array, end: int) -> Vector2:
	return line[line.size() - 1] if end == 1 else line[0]


static func _linked(a: PackedVector2Array, b: PackedVector2Array) -> PackedVector2Array:
	var out := a.duplicate()
	out.append_array(b.slice(1) if a[a.size() - 1].distance_to(b[0]) < 0.01 else b)
	return out


## The nearest free line end at `p` (line * 2 + end), -1 without.
static func _next(
	lines: Array[PackedVector2Array], tips: Dictionary, used: PackedByteArray, p: Vector2
) -> int:
	var best := -1
	var nearest := JOINT_M
	var cell := Vector2i((p / JOINT_M).floor())
	for x in range(-1, 2):
		for y in range(-1, 2):
			for tip: int in tips.get(cell + Vector2i(x, y), []):
				@warning_ignore("integer_division")
				var line := tip / 2
				var off := _tip(lines[line], tip % 2).distance_to(p)
				if used[line] == 0 and off < nearest:
					nearest = off
					best = tip
	return best


## Lines that hold at least as many trees as the streets will (their courses, once per side), known
## before the streets are planned: a bound for the list capacities.
func most_trees() -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for run in _runs:
		if _paving.roads().run_classes[run] > _paving.rules.strip_last_class:
			continue
		var course := _paving.course(run)
		for p in course:
			if _rules.street_tree_by_zone[_paving.ground.zone_at(p)] != 0:
				out.append(course)
				out.append(course)
				break
	return out


func _wanted(run: int) -> bool:
	var roads := _paving.roads()
	var class_id := roads.run_classes[run]
	var course := _paving.course(run)
	if class_id < TownPavingRules.FIRST_CLASS or class_id > TownPavingRules.LAST_CLASS:
		return false
	if course.size() < 2 or roads.run_has_flag(run, RoadGeometry.FLAG_BRIDGE):
		return false
	var table := _paving.rules
	for k in course.size():
		var zone := _paving.ground.zone_at(course[k])
		if table.walk_width_m(zone, class_id) <= 0.0:
			continue
		if _rules.hedge_by_zone[zone] != 0 or _rules.open_by_zone[zone] != 0:
			return true
		if _rules.street_tree_by_zone[zone] != 0 and class_id <= table.strip_last_class:
			return true
		var ahead := course[mini(k + 1, course.size() - 1)] - course[maxi(k - 1, 0)]
		var beside := ahead.normalized().orthogonal() * (_paving.half_width(run) + 8.0)
		if _in_park(course[k] + beside) or _in_park(course[k] - beside):
			return true
	return false


func _in_park(p: Vector2) -> bool:
	var at := _map.cell_of(p / _map.ground.metres_per_unit)
	return at >= 0 and _map.place(at) == TownGreenRules.Place.PARK


## [tree lines, hedges, sidewalks of the villages] of one street.
func _plan_run(run: int) -> Array:
	var tree_lines: Array[PackedVector2Array] = []
	var hedge_lines: Array[PackedVector2Array] = []
	var look := _paving.look(run)
	if look == null:
		return [tree_lines, hedge_lines, []]
	var length := look.along[look.along.size() - 1]
	var count := maxi(ceili(length / STEP_M), 1)
	var legs: Array = []
	var part := -1
	var open: Array[PackedVector2Array] = [
		PackedVector2Array(), PackedVector2Array(), PackedVector2Array(), PackedVector2Array()
	]
	for n in count + 1:
		var at := length * n / count
		var i := look.interval_at(at)
		var a := look.points[i]
		var b := look.points[i + 1]
		var span := look.along[i + 1] - look.along[i]
		var p := a.lerp(b, clampf((at - look.along[i]) / maxf(span, 0.001), 0.0, 1.0))
		if floori(at / PART_M) != part:
			part = floori(at / PART_M)
			var first := _point_at(look, part * PART_M)
			var box := Rect2(first, Vector2.ZERO)
			for step in range(1, 5):
				box = box.expand(_point_at(look, (part + step * 0.25) * PART_M))
			legs = _paving.legs_beside(run, box.grow(24.0))
		var out := (b - a).normalized()
		out = Vector2(-out.y, out.x)
		var zone := _paving.ground.zone_at(p)
		for side in 2:
			var lanes := look.side_at(i, at, side)
			var beside := out * (1.0 if side == 1 else -1.0)
			var walk: bool = look.drawn[i] != 0 and lanes[LANE.OUTER] > 0.0
			var tree := Vector2.INF
			var hedge := Vector2.INF
			if walk and _strip_holds(zone, run, lanes):
				var middle := (_paving.rules.kerb_m + lanes[LANE.INNER]) * 0.5
				tree = p + beside * (look.half_at(i, at) + middle)
				if not _clear(tree, legs, _rules.street_junction_m):
					tree = Vector2.INF
			if walk and _hedge_here(run, side, at):
				var off := _rules.hedge_off_m + _rules.hedge_size_m.x * 0.5
				hedge = p + beside * (look.half_at(i, at) + lanes[LANE.OUTER] + off)
				if not _hedge_holds(hedge, zone, legs):
					hedge = Vector2.INF
			_step(open, side, tree, tree_lines, TreeLines.MIN_RUN_M)
			_step(open, side + 2, hedge, hedge_lines, STEP_M * 1.5)
	for k in 4:
		_step(
			open,
			k,
			Vector2.INF,
			tree_lines if k < 2 else hedge_lines,
			TreeLines.MIN_RUN_M if k < 2 else STEP_M * 1.5
		)
	return [tree_lines, hedge_lines, _open_walks(look)]


func _open_walks(look: TownPavingLook) -> Array:
	var out: Array = []
	for i in look.intervals():
		var a := look.points[i]
		var b := look.points[i + 1]
		if _rules.open_by_zone[_paving.ground.zone_at((a + b) * 0.5)] == 0:
			continue
		for side in 2:
			if not look.has_walk(i, side) or look.drawn[i] == 0:
				continue
			var lanes := look.side_at(i, look.along[i], side)
			var out_of := (b - a).normalized().orthogonal() * (-1.0 if side == 1 else 1.0)
			var middle := look.half_most(i) + (lanes[LANE.INNER] + lanes[LANE.OUTER]) * 0.5
			var half := (lanes[LANE.OUTER] - lanes[LANE.INNER]) * 0.5
			out.append([a + out_of * middle, b + out_of * middle, half])
	return out


static func _point_at(look: TownPavingLook, at: float) -> Vector2:
	var i := look.interval_at(at)
	var span := maxf(look.along[i + 1] - look.along[i], 0.001)
	return look.points[i].lerp(look.points[i + 1], clampf((at - look.along[i]) / span, 0.0, 1.0))


## Adds `p` to the open line `k`, or closes it (INF).
static func _step(
	open: Array[PackedVector2Array],
	k: int,
	p: Vector2,
	lines: Array[PackedVector2Array],
	shortest: float
) -> void:
	if p != Vector2.INF:
		open[k].append(p)
		return
	if open[k].size() > 1:
		var along := ScatterPolyline.cumulative(open[k])
		if along[along.size() - 1] >= shortest:
			lines.append(open[k])
	open[k] = PackedVector2Array()


## Whether the lanes hold a green strip with trees: wide enough, no bays, no lowered kerb.
func _strip_holds(zone: int, run: int, lanes: PackedFloat32Array) -> bool:
	return (
		_rules.street_tree_by_zone[zone] != 0
		and _paving.roads().run_classes[run] <= _paving.rules.strip_last_class
		and lanes[LANE.INNER] - _paving.rules.kerb_m >= _rules.street_strip_m
		and lanes[LANE.BAY] <= 0.0
		and lanes[LANE.LOW] <= 0.0
	)


func _hedge_here(run: int, side: int, at: float) -> bool:
	var stretch := floori(at / _rules.hedge_stretch_m)
	var within := at - stretch * _rules.hedge_stretch_m
	if within < _rules.hedge_gap_m or within > _rules.hedge_stretch_m - _rules.hedge_gap_m:
		return false
	var way := _paving.roads().run_way_ids[run] & 0x3FFFFFFF
	var h := VegetationHash.cell_hash(_seed ^ way, Vector2i(run * 2 + side, stretch), HEDGE_SALT)
	return VegetationHash.unit(h, 0) < _rules.hedge_share


func _hedge_holds(p: Vector2, zone: int, legs: Array) -> bool:
	var at := _map.cell_of(p / _map.ground.metres_per_unit)
	if at < 0 or (_rules.hedge_by_zone[zone] == 0 and not _in_park(p)):
		return false
	var ground := _map.ground_class(at)
	if ground != TownGroundRules.Ground.LAWN and ground != TownGroundRules.Ground.ROUGH_GRASS:
		return false
	if not _clear(p, legs, _rules.hedge_off_m + _rules.hedge_size_m.x):
		return false
	var houses := _paving.footprints
	var free := _rules.hedge_house_m
	return houses == null or houses.signed_distance(p, free) >= free


static func _clear(p: Vector2, legs: Array, distance: float) -> bool:
	for leg: Array in legs:
		var near := Geometry2D.get_closest_point_to_segment(p, leg[0], leg[1])
		if near.distance_to(p) < float(leg[2]) + distance:
			return false
	return true
