class_name TownFenceIndex
extends RefCounted
## What the fences, pipes and power lines of the towns (TASK-274f, TownFences) are planned from,
## gathered once per map on a worker: the streets (runs of one kind joined where they carry on, so
## that a row of houses or a power line does not end where OSM splits a way), the areas with a
## fenced border, the groups of school buildings, the transformer towers of the data and where an
## estate is near enough for heating pipes. Metres, the frame of RoadGeometry; read-only when made.

## Road classes that make one kind of street: a row or a line goes on from one to the other.
const GROUPS: Array = [[2], [3, 4], [5]]
## Runs carry on into each other when they turn by less than this (cosine).
const STRAIGHT_DOT := 0.7
## Side of the cells everything is looked up by.
const CELL_M := 128.0
## Side of the cells of the legs (`nearest`).
const LEG_CELL_M := 32.0


## Runs joined end to end.
class Street:
	extends RefCounted
	var line := PackedVector2Array()
	## Metres along at every vertex.
	var along := PackedFloat32Array()
	## Per run: [run, metres along at its first drawn end, its length, whether it is reversed].
	var parts: Array = []
	var box := Rect2()
	var classes := PackedInt32Array()

	func length() -> float:
		return along[along.size() - 1]


## An area whose border is fenced.
class Border:
	extends RefCounted
	var area: TownArea
	var box := Rect2()
	var m2 := 0.0
	var style := 0


var streets: Array[Street] = []
var borders: Array[Border] = []
## Building numbers of each group of schools that stand together, and the box of its fence.
var schools: Array[PackedInt32Array] = []
var school_boxes: Array[Rect2] = []
var transformers := PackedVector2Array()
## The areas without stations (TownFenceRules.transformer_off_tags).
var _quiet: Array[TownArea] = []
var _quiet_boxes: Array[Rect2] = []
var _quiet_cells := {}
## Cells of TownData.ZONE_M in a pipe zone within pipe_estate_m of an estate.
var _near_estate := {}
var _zone_origin := Vector2.ZERO
var _street_cells := {}
## Cell -> PackedInt32Array of (street, leg) pairs.
var _legs := {}
var _border_cells := {}
var _school_cells := {}
var _rules: TownFenceRules


## The index of the map of `paving` (its base prepared) over `roads` and `geometry` (may be null).
static func make(
	paving: TownPaving,
	roads: RoadRibbonChunks,
	geometry: BuildingGeometry,
	rules: TownFenceRules,
	seed_value: int
) -> TownFenceIndex:
	var out := TownFenceIndex.new()
	out._rules = rules
	for group: Array in GROUPS:
		out._join_streets(roads, group)
	out._find_borders(paving.ground, seed_value)
	if geometry != null and paving.footprints != null:
		out._find_buildings(geometry, paving.footprints)
	out._find_estates(paving.ground)
	return out


func streets_in(rect: Rect2) -> PackedInt32Array:
	return _in(_street_cells, rect, func(n: int) -> Rect2: return streets[n].box)


func borders_in(rect: Rect2) -> PackedInt32Array:
	return _in(_border_cells, rect, func(n: int) -> Rect2: return borders[n].box)


func schools_in(rect: Rect2) -> PackedInt32Array:
	return _in(_school_cells, rect, func(n: int) -> Rect2: return school_boxes[n])


## Whether one of `points` lies in an area without stations.
func is_quiet(points: PackedVector2Array) -> bool:
	var box := Rect2(points[0], Vector2.ZERO)
	for p in points:
		box = box.expand(p)
	for n in _in(_quiet_cells, box, func(k: int) -> Rect2: return _quiet_boxes[k]):
		for p in points:
			if Geometry2D.is_point_in_polygon(p, _quiet[n].rings[0]):
				return true
	return false


## The street of `classes` nearest to `p` within `reach` metres: [street, leg, metres along,
## distance, side (0 left, 1 right)], [] without one.
func nearest(p: Vector2, reach: float, classes: PackedInt32Array) -> Array:
	var lo := Vector2i(((p - Vector2(reach, reach)) / LEG_CELL_M).floor())
	var hi := Vector2i(((p + Vector2(reach, reach)) / LEG_CELL_M).floor())
	var best := reach * reach
	var found := Vector2i(-1, -1)
	var at := Vector2.ZERO
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			var list: PackedInt32Array = _legs.get(Vector2i(x, y), PackedInt32Array())
			for n in range(0, list.size(), 2):
				var line := streets[list[n]].line
				var k := list[n + 1]
				var near := Geometry2D.get_closest_point_to_segment(p, line[k], line[k + 1])
				var d := near.distance_squared_to(p)
				var pair := Vector2i(list[n], k)
				if d > best or (d == best and found.x >= 0 and pair >= found):
					continue
				if not _has_class(streets[list[n]], classes):
					continue
				best = d
				found = pair
				at = near
	if found.x < 0:
		return []
	var street := streets[found.x]
	var a := street.line[found.y]
	var side := 1 if (street.line[found.y + 1] - a).cross(p - a) >= 0.0 else 0
	return [found.x, found.y, street.along[found.y] + a.distance_to(at), sqrt(best), side]


static func _has_class(street: Street, classes: PackedInt32Array) -> bool:
	for class_id in street.classes:
		if class_id in classes:
			return true
	return false


func near_estate(p: Vector2) -> bool:
	return _near_estate.has(Vector2i(((p - _zone_origin) / TownData.ZONE_M).floor()))


## The numbers in `cells` whose box touches `rect`, ascending.
static func _in(cells: Dictionary, rect: Rect2, box_of: Callable) -> PackedInt32Array:
	var seen := {}
	var lo := Vector2i((rect.position / CELL_M).floor())
	var hi := Vector2i((rect.end / CELL_M).floor())
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for n: int in cells.get(Vector2i(x, y), PackedInt32Array()):
				if not seen.has(n) and (box_of.call(n) as Rect2).intersects(rect, true):
					seen[n] = true
	var out := PackedInt32Array(seen.keys())
	out.sort()
	return out


static func _note(cells: Dictionary, box: Rect2, n: int) -> void:
	for key in _cells(box, CELL_M):
		var list: PackedInt32Array = cells.get(key, PackedInt32Array())
		list.append(n)
		cells[key] = list


# --- streets ---


## Joins the runs of the classes `group` where two ends of them meet and carry on.
func _join_streets(roads: RoadRibbonChunks, group: Array) -> void:
	var geometry := roads.roads()
	var courses := roads.courses()
	# Node -> the ends there: 2 x run (its start) or 2 x run + 1.
	var ends := {}
	var runs := PackedInt32Array()
	for run in geometry.run_count():
		if (
			geometry.run_classes[run] not in group
			or courses[run].size() < 2
			or geometry.run_has_flag(run, RoadGeometry.FLAG_TUNNEL)
			or geometry.run_has_flag(run, RoadGeometry.FLAG_BRIDGE)
		):
			continue
		runs.append(run)
		var course := courses[run]
		for tip in 2:
			var key := RoadCurves.key(course[0] if tip == 0 else course[course.size() - 1])
			var list: PackedInt32Array = ends.get(key, PackedInt32Array())
			list.append(2 * run + tip)
			ends[key] = list
	var link := {}
	for key: Vector2i in ends:
		_pair(ends[key], courses, link)
	var done := {}
	for run in runs:
		if done.has(run):
			continue
		# Back to the first run of the street (a ring: any).
		var tip := 2 * run
		var steps := 0
		while link.has(tip) and steps < runs.size():
			tip = int(link[tip]) ^ 1
			steps += 1
			if tip >> 1 == run:
				break
		_add_street(tip, link, courses, geometry, done)


## Links the ends of `tips` that meet straightest.
static func _pair(
	tips: PackedInt32Array, courses: Array[PackedVector2Array], link: Dictionary
) -> void:
	var found: Array = []
	for i in tips.size():
		for j in range(i + 1, tips.size()):
			if tips[i] >> 1 == tips[j] >> 1:
				continue
			var dot := -_leaving(courses, tips[i]).dot(_leaving(courses, tips[j]))
			if dot >= STRAIGHT_DOT:
				found.append([-dot, tips[i], tips[j]])
	found.sort()
	for pair: Array in found:
		if not link.has(pair[1]) and not link.has(pair[2]):
			link[pair[1]] = pair[2]
			link[pair[2]] = pair[1]


## The direction in which a run leaves its end `tip`.
static func _leaving(courses: Array[PackedVector2Array], tip: int) -> Vector2:
	var course := courses[tip >> 1]
	if tip & 1 == 0:
		return (course[1] - course[0]).normalized()
	return (course[course.size() - 2] - course[course.size() - 1]).normalized()


## The street that begins at the end `tip`.
func _add_street(
	tip: int,
	link: Dictionary,
	courses: Array[PackedVector2Array],
	geometry: RoadGeometry,
	done: Dictionary
) -> void:
	var street := Street.new()
	var at := 0.0
	while not done.has(tip >> 1):
		var run := tip >> 1
		done[run] = true
		var course := courses[run].duplicate()
		var turned := tip & 1 == 1
		if turned:
			course.reverse()
		var from := at
		for k in course.size():
			if k == 0 and not street.line.is_empty():
				continue
			if k > 0:
				at += course[k - 1].distance_to(course[k])
			street.line.append(course[k])
			street.along.append(at)
		street.parts.append([run, from, at - from, turned])
		if geometry.run_classes[run] not in street.classes:
			street.classes.append(geometry.run_classes[run])
		if not link.has(tip ^ 1):
			break
		tip = link[tip ^ 1]
	if at < 1.0:
		return
	var box := Rect2(street.line[0], Vector2.ZERO)
	for p in street.line:
		box = box.expand(p)
	street.box = box.grow(_rules.house_reach_m)
	# By legs, not by the box: a long street crosses few of the cells of its box.
	var cells := {}
	for k in street.line.size() - 1:
		var leg := Rect2(street.line[k], Vector2.ZERO).expand(street.line[k + 1])
		for key in _cells(leg.grow(_rules.house_reach_m), CELL_M):
			cells[key] = true
		for key in _cells(leg, LEG_CELL_M):
			var legs: PackedInt32Array = _legs.get(key, PackedInt32Array())
			legs.append(streets.size())
			legs.append(k)
			_legs[key] = legs
	for key: Vector2i in cells:
		var list: PackedInt32Array = _street_cells.get(key, PackedInt32Array())
		list.append(streets.size())
		_street_cells[key] = list
	streets.append(street)


static func _cells(box: Rect2, side: float) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var lo := Vector2i((box.position / side).floor())
	var hi := Vector2i((box.end / side).floor())
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			out.append(Vector2i(x, y))
	return out


# --- areas and buildings ---


func _find_borders(ground: TownGround, seed_value: int) -> void:
	var rows := {}
	for n in _rules.border_tags.size():
		for kind in TownPavingRules.kinds_of(PackedStringArray([_rules.border_tags[n]])):
			rows[kind] = n
	var quiet := TownPavingRules.kinds_of(_rules.transformer_off_tags)
	for area in ground.areas():
		if area.rings.is_empty() or area.rings[0].size() < 3:
			continue
		if area.kind in quiet:
			_note(_quiet_cells, area.bounds(), _quiet.size())
			_quiet_boxes.append(area.bounds())
			_quiet.append(area)
		if not rows.has(area.kind):
			continue
		var row: int = rows[area.kind]
		var m2 := TownParking.area_m2(area)
		if m2 < _rules.border_min_m2[row] or m2 <= 0.0:
			continue
		var border := Border.new()
		border.area = area
		border.m2 = m2
		border.box = area.bounds()
		var pick := VegetationHash.unit(
			VegetationHash.cell_hash(
				seed_value, Vector2i(border.box.position.round()), TownFences.STYLE_SALT
			),
			0
		)
		border.style = _rules.border_styles[row] if pick < 0.5 else _rules.border_other_styles[row]
		_note(_border_cells, border.box, borders.size())
		borders.append(border)


func _find_buildings(geometry: BuildingGeometry, footprints: BuildingFootprints) -> void:
	var tags := BuildingTags.shipped()
	var school := PackedByteArray()
	for type_name in _rules.school_types:
		school.append(tags.type_id(type_name))
	var tower := PackedByteArray()
	for type_name in _rules.transformer_types:
		tower.append(tags.type_id(type_name))
	var found := PackedInt32Array()
	for i in mini(geometry.types.size(), footprints.count()):
		var type := geometry.types[i]
		if type == 0:
			continue
		if type in tower:
			transformers.append(footprints.bounds(i).get_center())
		elif type in school and not footprints.is_point(i):
			found.append(i)
	_group_schools(found, footprints)


## Buildings whose grounds would overlap are one school.
func _group_schools(found: PackedInt32Array, footprints: BuildingFootprints) -> void:
	var near := _rules.school_off_m * 2.0
	var root := {}
	for i in found:
		root[i] = i
	for a in found.size():
		for b in range(a + 1, found.size()):
			if not footprints.bounds(found[a]).grow(near).intersects(footprints.bounds(found[b])):
				continue
			var keep: int = root[found[a]]
			var from: int = root[found[b]]
			for i in found:
				if root[i] == from:
					root[i] = keep
	var members := {}
	for i in found:
		var list: PackedInt32Array = members.get(root[i], PackedInt32Array())
		list.append(i)
		members[root[i]] = list
	for key: int in members:
		var list: PackedInt32Array = members[key]
		var box := footprints.bounds(list[0])
		for i in list:
			box = box.merge(footprints.bounds(i))
		var reach := box.size.length() * 0.5 + _rules.school_off_m * 1.5
		var around := Rect2(box.get_center(), Vector2.ZERO).grow(reach)
		_note(_school_cells, around, schools.size())
		schools.append(list)
		school_boxes.append(around)


## Marks the cells of the pipe zones that have a cell of an estate within reach.
func _find_estates(ground: TownGround) -> void:
	_zone_origin = ground.block_rect(Vector2i.ZERO).position
	var estate := {}
	var wanted := {}
	for block in ground.blocks():
		var zones := ground.block_zones(block)
		if zones.is_empty():
			continue
		var corner := block * TownData.BLOCK_ZONES
		for n in zones.size():
			@warning_ignore("integer_division")
			var cell := corner + Vector2i(n % TownData.BLOCK_ZONES, n / TownData.BLOCK_ZONES)
			if zones[n] == _rules.pipe_estate_zone:
				estate[cell] = true
			elif zones[n] in _rules.pipe_zones:
				wanted[cell] = true
	if estate.is_empty() or wanted.is_empty():
		return
	var reach := floori(_rules.pipe_estate_m / TownData.ZONE_M)
	for cell: Vector2i in estate:
		var inside := true
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			inside = inside and estate.has(cell + step)
		if inside:
			continue
		for x in range(-reach, reach + 1):
			for y in range(-reach, reach + 1):
				if x * x + y * y <= reach * reach and wanted.has(cell + Vector2i(x, y)):
					_near_estate[cell + Vector2i(x, y)] = true
