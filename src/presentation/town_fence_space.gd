class_name TownFenceSpace
extends RefCounted
## Where a fence, pipe or pole of the towns (TASK-274f) may stand: how far a point is from what is
## drawn of the roads (carriageway, bays, sidewalk, painted path), and from buildings, railway beds,
## water, parking rows and the earth of raised roads. Distances let `cut` walk along a line in
## steps that miss nothing: between two samples no point is nearer to an obstacle than half a step
## less than they are. One plan's own; the tiles it reads are shared (TownFences.once).

## Side of a tile of the shared index, and how far beyond it an obstacle is listed: rooms are only
## told up to that (the widest one asked for, a pipe's, and a step are less).
const TILE_M := 32.0
const REACH_M := 3.0
## No item of the street furniture asks for its room further than this from its middle.
const ITEM_REACH_M := 6.0
## The widest half of a street with its bays and sidewalk: runs are looked up by their middle.
const ROAD_M := 20.0
## The longest and the least step along a line.
const STEP_M := 1.5
const FINE_M := 0.5
const ENDS_M := 0.1
## Earth of a raised road this deep over the ground buries what stands there.
const BURIED_M := 0.3


## What lies in a tile.
class Tile:
	extends RefCounted
	## TownFurniture.segments that reach into it.
	var segments: Array = []
	## [a, b, half width] of railway beds.
	var rails: Array = []
	## Parking rows: [start, along, heads, length].
	var rows: Array = []
	## Car parks: [rings, the edges that come near (pairs of points)].
	var parks: Array = []
	var houses := false


## What stands in a tile: [item, room], [point, room].
class Things:
	extends RefCounted
	var items: Array[Dictionary] = []
	## x, y and the room of a tree or a town place.
	var points := PackedVector3Array()
	var graves := false


var _fences: TownFences
var _town: TownFurniture
var _paving: TownPaving
var _rules: TownFenceRules
var _tiles := {}
var _things := {}
var _furniture := {}


func _init(fences: TownFences) -> void:
	_fences = fences
	_rules = fences.rules
	_town = fences.town
	_paving = fences.town.paving


func _tile(p: Vector2) -> Tile:
	var key := Vector2i((p / TILE_M).floor())
	var found: Tile = _tiles.get(key)
	if found == null:
		found = _fences.once(["tile", key], _make_tile.bind(key))
		_tiles[key] = found
	return found


func _make_tile(key: Vector2i) -> Tile:
	var out := Tile.new()
	var box := Rect2(Vector2(key) * TILE_M, Vector2.ONE * TILE_M).grow(REACH_M)
	var roads := _paving.roads()
	for run in _town.index.runs_in(box.grow(ROAD_M)):
		if roads.run_has_flag(run, RoadGeometry.FLAG_TUNNEL) or _paving.skips(run):
			continue
		for segment: Array in _town.segments(run, _paving.look(run)):
			# (the segment's own box reaches ITEM_REACH_M past the paving)
			if (segment[6] as Rect2).intersects(box, true):
				out.segments.append(segment)
	for rail: Array in _paving.rails:
		if not (rail[2] as Rect2).grow(float(rail[1])).intersects(box, true):
			continue
		var line: PackedVector2Array = rail[0]
		for k in line.size() - 1:
			var leg := Rect2(line[k], Vector2.ZERO).expand(line[k + 1]).grow(float(rail[1]))
			if leg.intersects(box, true):
				out.rails.append([line[k], line[k + 1], rail[1]])
	var bay := _paving.rules.parking_bay_m
	for n in _paving.parking.areas_in(box):
		for row in _paving.parking.rows(n):
			var length := row.bays * bay.x
			var bounds := Rect2(row.start, Vector2.ZERO).expand(row.start + row.along * length)
			if bounds.grow(bay.y).intersects(box, true):
				out.rows.append([row.start, row.along, row.heads, length])
		_add_park(out, _paving.parking.bay_rings(n), box)
	out.houses = _town.footprints != null and _town.footprints.overlaps_rect(box, 0.0)
	return out


static func _add_park(out: Tile, rings: Array[PackedVector2Array], box: Rect2) -> void:
	if rings.is_empty():
		return
	var edges := PackedVector2Array()
	for ring in rings:
		for k in ring.size():
			var a := ring[k]
			var b := ring[(k + 1) % ring.size()]
			if Rect2(a, Vector2.ZERO).expand(b).grow(0.01).intersects(box, true):
				edges.append(a)
				edges.append(b)
	if not edges.is_empty() or _in_rings(rings, box.get_center()):
		out.parks.append([rings, edges])


static func _in_rings(rings: Array[PackedVector2Array], p: Vector2) -> bool:
	var inside := false
	for ring in rings:
		if Geometry2D.is_point_in_polygon(p, ring):
			inside = not inside
	return inside


## Metres from `p` to the nearest edge of what is paved, at most REACH_M; negative on it.
func road_room(p: Vector2) -> float:
	var out := REACH_M
	for segment: Array in _tile(p).segments:
		if not (segment[6] as Rect2).grow(maxf(out, 0.0)).has_point(p):
			continue
		var a: Vector2 = segment[0]
		var b: Vector2 = segment[1]
		var near := Geometry2D.get_closest_point_to_segment(p, a, b)
		var length := a.distance_to(b)
		var t := 0.0 if length <= 0.0 else a.distance_to(near) / length
		var side := 1 if (b - a).cross(p - a) >= 0.0 else 0
		var beside: float = segment[4 + side]
		var walk: PackedFloat32Array = segment[7]
		if not walk.is_empty():
			beside = maxf(beside, lerpf(walk[side * 2 + 1], walk[5 + side * 2], t))
		out = minf(out, near.distance_to(p) - lerpf(segment[2], segment[3], t) - beside)
	return out


## Metres from `p` to the nearest building, railway bed, car park or parking row, at most REACH_M;
## -1 in water or under the earth of a raised road.
func solid_room(p: Vector2) -> float:
	var tile := _tile(p)
	var out := REACH_M
	if tile.houses:
		out = _town.footprints.signed_distance(p, REACH_M)
	for rail: Array in tile.rails:
		var near := Geometry2D.get_closest_point_to_segment(p, rail[0], rail[1])
		out = minf(out, near.distance_to(p) - float(rail[2]))
	var deep := _paving.rules.parking_bay_m.y * 0.5
	for row: Array in tile.rows:
		var from: Vector2 = p - row[0]
		var at := from.dot(row[1])
		var off := Vector2(
			maxf(maxf(-at, at - float(row[3])), 0.0), maxf(absf(from.dot(row[2])) - deep, 0.0)
		)
		out = minf(out, off.length() if off != Vector2.ZERO else -0.5)
	for park: Array in tile.parks:
		var edges: PackedVector2Array = park[1]
		for k in range(0, edges.size(), 2):
			var near := Geometry2D.get_closest_point_to_segment(p, edges[k], edges[k + 1])
			out = minf(out, near.distance_to(p))
		if _in_rings(park[0], p):
			return -0.5
	if out > 0.0 and _paving.water.is_valid() and _paving.water.call(p):
		return -1.0
	var earth := _fences.planner.earthworks
	if out > 0.0 and earth != null and earth.cover(p).y > BURIED_M:
		return -1.0
	return out


## How much more room `p` has than the things that stand there ask of a line (street furniture,
## trees, sheds, play things, beds), at most STEP_M; `road` is its road_room.
func thing_room(p: Vector2, road: float) -> float:
	var key := Vector2i((p / TILE_M).floor())
	var near: Things = _things.get(key)
	if near == null:
		near = _fences.once(["things", key], _make_things.bind(key))
		_things[key] = near
	var out := STEP_M
	for point in near.points:
		out = minf(out, Vector2(point.x, point.y).distance_to(p) - point.z)
	if near.graves:
		out = minf(out, _town.grave_distance(p, STEP_M + _rules.grave_room_m) - _rules.grave_room_m)
	# Street furniture stands beside the paving and in the yards of an estate. (Asked last: planning
	# it is dear.)
	if out < 0.0 or (road >= REACH_M and _paving.ground.zone_at(p) != _town.rules.yard_zone):
		return out
	var standing: Things = _furniture.get(key)
	if standing == null:
		standing = _fences.once(["furniture", key], _make_furniture.bind(key))
		_furniture[key] = standing
	for item in standing.items:
		out = minf(out, TownFurniture.distance_to(item, p) - _rules.item_room_m)
	return out


func _make_things(key: Vector2i) -> Things:
	var out := Things.new()
	var box := Rect2(Vector2(key) * TILE_M, Vector2.ONE * TILE_M)
	_town.ready_points()
	for list: Array in [[_town.trees, _rules.tree_room_m], [_town.places, _rules.place_room_m]]:
		var around := box.grow(float(list[1]) + STEP_M)
		for cell in TownFenceIndex._cells(around, TownFurniture.POINT_CELL_M):
			for p: Vector2 in (list[0] as Dictionary).get(cell, PackedVector2Array()):
				if around.has_point(p):
					out.points.append(Vector3(p.x, p.y, list[1]))
	for cell in TownFenceIndex._cells(box, TownFurniture.POINT_CELL_M):
		out.graves = out.graves or _town.grave_rows.has(cell)
	return out


func _make_furniture(key: Vector2i) -> Things:
	var out := Things.new()
	var box := Rect2(Vector2(key) * TILE_M, Vector2.ONE * TILE_M)
	for item in _fences.furniture_in(box.grow(ITEM_REACH_M)):
		var reach := (item["half"] as Vector2).length() + _rules.item_room_m + STEP_M
		if box.grow(reach).has_point(item["position"]):
			out.items.append(item)
	return out


## How much more room `p` has than `road_m` to paving and `solid_m` to the rest.
func slack(p: Vector2, road_m: float, solid_m: float) -> float:
	var road := road_room(p) - road_m
	return road if road < 0.0 else minf(road, solid_room(p) - solid_m)


## The stretches [from, to] (metres along `line`) that have the room everywhere and lie outside
## `gaps`, clear of what stands there (by `wide` metres more) and of `crowd` (null: nothing).
## Shorter ones than `least` are left out.
func cut(
	line: PackedVector2Array,
	road_m: float,
	solid_m: float,
	gaps: Array[Vector2],
	least: float,
	crowd: TownFenceCrowd = null,
	wide := 0.0
) -> Array[Vector2]:
	var packed := ScatterPolyline.packed(line)
	var total := packed[packed.size() - 1].z
	var room := func(s: float) -> float:
		var at := ScatterPolyline.point_at(packed, s)
		var p := Vector2(at.x, at.y)
		var road := road_room(p)
		var out := road - road_m
		if out >= 0.0:
			out = minf(out, solid_room(p) - solid_m)
		if out >= 0.0 and crowd != null:
			out = minf(out, crowd.room(p))
		if out >= 0.0:
			out = minf(out, thing_room(p, road) - wide)
		return out
	# Rooms change by no more than the way walked: with this added to the step a point between two
	# free samples still keeps half the room asked for.
	var fine := minf(FINE_M, maxf(minf(road_m, solid_m), 0.1))
	var found: Array[Vector2] = []
	var from := -1.0
	var s := 0.0
	var last := 0.0
	while true:
		var here: float = room.call(s)
		if here >= 0.0 and from < 0.0:
			from = s if s == 0.0 else _edge(room, last, s)
		elif here < 0.0 and from >= 0.0:
			found.append(Vector2(from, _edge(room, s, last)))
			from = -1.0
		if s >= total:
			break
		last = s
		s = minf(s + minf(absf(here) + fine, STEP_M), total)
	if from >= 0.0:
		found.append(Vector2(from, total))
	return without(found, gaps, least)


## The place between `blocked` and `free` (metres along) where the room begins, on the free side.
static func _edge(room: Callable, blocked: float, free: float) -> float:
	while absf(free - blocked) > ENDS_M:
		var middle := (free + blocked) * 0.5
		if float(room.call(middle)) >= 0.0:
			free = middle
		else:
			blocked = middle
	return free


## `pieces` with `gaps` taken out, those of `least` metres and more.
static func without(pieces: Array[Vector2], gaps: Array[Vector2], least: float) -> Array[Vector2]:
	var rest := pieces
	for gap in gaps:
		var next: Array[Vector2] = []
		for piece in rest:
			if gap.y <= piece.x or gap.x >= piece.y:
				next.append(piece)
				continue
			if gap.x > piece.x:
				next.append(Vector2(piece.x, gap.x))
			if gap.y < piece.y:
				next.append(Vector2(gap.y, piece.y))
		rest = next
	return rest.filter(func(piece: Vector2) -> bool: return piece.y - piece.x >= least)


## Whether a box (middle, unit direction, half sizes) has the room: its outline is walked.
func box_clear(p: Vector2, dir: Vector2, half: Vector2, road_m: float, solid_m: float) -> bool:
	if slack(p, road_m, solid_m) < 0.0:
		return false
	var u := dir * half.x
	var v := dir.orthogonal() * half.y
	var corners: Array[Vector2] = [p + u + v, p - u + v, p - u - v, p + u - v]
	for k in 4:
		var a := corners[k]
		var b := corners[(k + 1) % 4]
		var steps := maxi(ceili(a.distance_to(b) / FINE_M), 1)
		for n in steps:
			if slack(a.lerp(b, float(n) / steps), road_m, solid_m) < 0.0:
				return false
	return true
