class_name TownFurnitureSpace
extends RefCounted
## What is where around one plan of the town furniture (TownFurniturePlanner): the drawn roads, bays
## and painted paths as an index of segments, the junctions, the parking rows, the signs and the
## items placed so far; `clear` answers whether an item may stand. One plan's own, not shared.

const LANE := TownPavingLook.Lane
## Cell of the index of the road segments and of the placed items, metres.
const CELL_M := 16.0

## Runs with a look that were indexed: run -> TownPavingLook.
var looks := {}
## Node key -> {p, arms: Array of [run, s]} of the junctions.
var nodes := {}
## Cell -> Array of placed items (also those outside the rectangle).
var placed := {}

var _town: TownFurniture
var _rules: TownFurnitureRules
var _paving: TownPaving
## Cell -> Array of segments (TownFurniture.segments) whose reach touches it.
var _segments := {}
## Parking rows: [start, along, heads, length, box].
var _rows: Array = []
## Cell -> PackedVector2Array of the signs of the planner that stand near.
var _signs := {}


func _init(town: TownFurniture) -> void:
	_town = town
	_rules = town.rules
	_paving = town.paving


func index_area(box: Rect2) -> void:
	for run in _town.index.runs_in(box):
		_index_run(run, box)


func _index_run(run: int, box: Rect2) -> void:
	var roads := _paving.roads()
	if roads.run_has_flag(run, RoadGeometry.FLAG_TUNNEL) or _paving.skips(run):
		return
	var look := _paving.look(run)
	if look != null:
		looks[run] = look
	for segment: Array in _town.segments(run, look):
		var bounds: Rect2 = segment[6]
		if not bounds.intersects(box, true):
			continue
		# Only the cells of the area: a long leg's bounds reach far past it.
		var within := bounds.intersection(box.grow(CELL_M))
		var lo := Vector2i((within.position / CELL_M).floor())
		var hi := Vector2i((within.end / CELL_M).floor())
		for x in range(lo.x, hi.x + 1):
			for y in range(lo.y, hi.y + 1):
				var key := Vector2i(x, y)
				if not _segments.has(key):
					_segments[key] = []
				(_segments[key] as Array).append(segment)
	for junction: Array in _town.junctions(run):
		var key: Vector2i = junction[0]
		var p: Vector2 = junction[1]
		if not box.has_point(p):
			continue
		if not nodes.has(key):
			nodes[key] = {"p": p, "arms": []}
		(nodes[key]["arms"] as Array).append([run, junction[2]])


## The signs at `points` keep items off.
func note_signs(points: PackedVector2Array) -> void:
	_signs = TownFurniture._cells_of(points)


## Takes `item` as standing: later ones keep off it.
func add(item: Dictionary) -> void:
	var key := Vector2i(((item["position"] as Vector2) / CELL_M).floor())
	if not placed.has(key):
		placed[key] = []
	(placed[key] as Array).append(item)


## Points along the box, no further apart than it is deep.
static func _samples(item: Dictionary) -> PackedVector2Array:
	var half: Vector2 = item["half"]
	var p: Vector2 = item["position"]
	var along: Vector2 = item["dir"] * maxf(half.x - half.y, 0.0)
	var steps := maxi(ceili((half.x - half.y) / maxf(half.y, 0.05)), 1) if half.x > half.y else 0
	var out := PackedVector2Array()
	for n in steps + 1:
		out.append(p if steps == 0 else p + along * (2.0 * n / steps - 1.0))
	return out


## Whether two items' boxes come closer than `gap` metres.
static func crowded(a: Dictionary, b: Dictionary, gap: float) -> bool:
	var reach: float = (a["half"] as Vector2).x + (b["half"] as Vector2).x + gap + 0.5
	if (a["position"] as Vector2).distance_squared_to(b["position"]) > reach * reach:
		return false
	for q in _samples(a):
		if TownFurniture.distance_to(b, q) - (a["half"] as Vector2).y < gap:
			return true
	for q in _samples(b):
		if TownFurniture.distance_to(a, q) - (b["half"] as Vector2).y < gap:
			return true
	return false


## The corners of the box and the middles of its long sides.
static func _corners(item: Dictionary) -> PackedVector2Array:
	var half: Vector2 = item["half"]
	var p: Vector2 = item["position"]
	var along: Vector2 = item["dir"]
	var across := along.orthogonal() * half.y
	var out := PackedVector2Array()
	for u: float in [-1.0, -0.5, 0.0, 0.5, 1.0]:
		var at := p + along * (half.x * u)
		out.append(at + across)
		out.append(at - across)
	return out


## Whether the ground takes `item`: off buildings, water, railway beds, carriageways, bays, painted
## paths, parking rows and town places, and clear of the street trees, signs and placed items.
func clear(item: Dictionary) -> bool:
	# The cheap tests first: most refusals are the items' own.
	if not apart(item):
		return false
	# The GPU drops an item whose origin the building mask covers (road_furniture.gdshader).
	var at: Vector2 = (item["position"] as Vector2) / MapScale.metres_per_unit
	if BuildingMask.blocks(at.x, at.y):
		return false
	return not _near_a_thing(item) and _walk_free(item) and _takes_ground(item)


## A street tree, a town place or a sign too near.
func _near_a_thing(item: Dictionary) -> bool:
	var radius: float = (item["half"] as Vector2).y
	var room := radius + _rules.gap_m
	for q in _samples(item):
		if (
			_near_point(_town.trees, q, room)
			or _near_point(_town.places, q, radius + TownFurniture.PLACE_RADIUS_M)
			or _near_point(_signs, q, room)
		):
			return true
	return false


## Off buildings, water, railway beds, carriageways, bays, painted paths and parking rows.
func _takes_ground(item: Dictionary) -> bool:
	var half: Vector2 = item["half"]
	var p: Vector2 = item["position"]
	var radius := half.y
	# What lies within the box's circle, so that each point is tested against that only.
	var bound := half.length()
	var roads := _roads_near(p, bound)
	var rails := _rails_near(p, bound)
	var built := (
		_town.footprints != null
		and _town.footprints.signed_distance(p, bound + 1.0) < bound + radius
	)
	for q in _samples(item):
		if built and _town.footprints.signed_distance(q, radius + 1.0) < radius:
			return false
		if _wet_or_built_on(q, radius, roads, rails):
			return false
	# The box's corners reach past the samples' circles.
	for q in _corners(item):
		if _wet_or_built_on(q, 0.0, roads, rails):
			return false
		if built and _town.footprints.signed_distance(q, 1.0) < 0.0:
			return false
	return true


## The road segments that reach within `bound` of `p`, bays and the item's radius included.
func _roads_near(p: Vector2, bound: float) -> Array:
	var out: Array = []
	var lo := Vector2i(((p - Vector2(bound, bound)) / CELL_M).floor())
	var hi := Vector2i(((p + Vector2(bound, bound)) / CELL_M).floor())
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for segment: Array in _segments.get(Vector2i(x, y), []):
				var near := Geometry2D.get_closest_point_to_segment(p, segment[0], segment[1])
				var reach := (
					bound * 2.0 + maxf(segment[2], segment[3]) + maxf(segment[4], segment[5])
				)
				if near.distance_squared_to(p) < reach * reach and segment not in out:
					out.append(segment)
	return out


func _rails_near(p: Vector2, bound: float) -> Array:
	var out: Array = []
	for rail: Array in _paving.rails:
		if (rail[2] as Rect2).grow(bound * 2.0).has_point(p):
			out.append(rail)
	return out


## Whether every sidewalk the item stands on keeps walk_free_m beside it: its own street's and,
## at a corner, the other's.
func _walk_free(item: Dictionary) -> bool:
	var p: Vector2 = item["position"]
	var dir: Vector2 = item["dir"]
	var half: Vector2 = item["half"]
	for segment: Array in _segments.get(Vector2i((p / CELL_M).floor()), []):
		var walk: PackedFloat32Array = segment[7]
		if walk.is_empty() or not (segment[6] as Rect2).has_point(p):
			continue
		var a: Vector2 = segment[0]
		var b: Vector2 = segment[1]
		var near := Geometry2D.get_closest_point_to_segment(p, a, b)
		if near == a or near == b:
			continue
		var t := a.distance_to(near) / a.distance_to(b)
		var side := 1 if (b - a).cross(p - a) >= 0.0 else 0
		var inner := lerpf(walk[side * 2], walk[4 + side * 2], t)
		var outer := lerpf(walk[side * 2 + 1], walk[4 + side * 2 + 1], t)
		if outer <= inner:
			continue
		var out := (p - near).normalized()
		var depth := absf(dir.dot(out)) * half.x + absf(dir.orthogonal().dot(out)) * half.y
		var across := near.distance_to(p) - lerpf(segment[2], segment[3], t)
		if across + depth <= inner or across - depth >= outer:
			continue
		if maxf(across - depth - inner, outer - across - depth) < _rules.walk_free_m - 0.01:
			return false
	return true


## Water, a carriageway, bay, painted path, parking row or railway bed.
func _wet_or_built_on(q: Vector2, radius: float, roads: Array, rails: Array) -> bool:
	if not _off_roads(q, radius, roads) or _on_rails(q, radius, rails) or _on_parking(q, radius):
		return true
	return _paving.water.is_valid() and _paving.water.call(q)


## Whether `item` keeps gap_m from every item standing.
func apart(item: Dictionary) -> bool:
	var key := Vector2i(((item["position"] as Vector2) / CELL_M).floor())
	for x in range(-1, 2):
		for y in range(-1, 2):
			for other: Dictionary in placed.get(key + Vector2i(x, y), []):
				if crowded(item, other, _rules.gap_m):
					return false
	return true


func _off_roads(q: Vector2, radius: float, segments: Array) -> bool:
	for segment: Array in segments:
		if not (segment[6] as Rect2).has_point(q):
			continue
		var a: Vector2 = segment[0]
		var b: Vector2 = segment[1]
		var near := Geometry2D.get_closest_point_to_segment(q, a, b)
		var length := a.distance_to(b)
		var t := 0.0 if length <= 0.0 else a.distance_to(near) / length
		var beside := near.distance_to(q) - lerpf(segment[2], segment[3], t)
		if beside < radius:
			return false
		var bay: float = segment[5 if (b - a).cross(q - a) >= 0.0 else 4]
		if bay > 0.0 and beside < bay + radius:
			return false
	return true


func _on_rails(q: Vector2, radius: float, rails: Array) -> bool:
	for rail: Array in rails:
		var line: PackedVector2Array = rail[0]
		for k in line.size() - 1:
			var near := Geometry2D.get_closest_point_to_segment(q, line[k], line[k + 1])
			if near.distance_to(q) < float(rail[1]) + radius:
				return true
	return false


func _on_parking(q: Vector2, radius: float) -> bool:
	var deep := _paving.rules.parking_bay_m.y * 0.5 + radius
	for row: Array in _rows:
		if not (row[4] as Rect2).has_point(q):
			continue
		var from: Vector2 = q - row[0]
		var at := from.dot(row[1])
		if at >= -radius and at <= float(row[3]) + radius and absf(from.dot(row[2])) <= deep:
			return true
	return false


func note_rows(box: Rect2) -> void:
	var bay := _paving.rules.parking_bay_m
	for n in _paving.parking.areas_in(box):
		for row in _paving.parking.rows(n):
			var length := row.bays * bay.x
			var bounds := Rect2(row.start, Vector2.ZERO).expand(row.start + row.along * length)
			_rows.append([row.start, row.along, row.heads, length, bounds.grow(bay.y)])


static func _near_point(cells: Dictionary, q: Vector2, reach: float) -> bool:
	if cells.is_empty():
		return false
	var cell := TownFurniture.POINT_CELL_M
	var lo := Vector2i(((q - Vector2(reach, reach)) / cell).floor())
	var hi := Vector2i(((q + Vector2(reach, reach)) / cell).floor())
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for p: Vector2 in cells.get(Vector2i(x, y), PackedVector2Array()):
				if p.distance_squared_to(q) < reach * reach:
					return true
	return false
