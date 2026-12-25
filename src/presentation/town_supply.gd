class_name TownSupply
extends RefCounted
## What supplies the towns and villages (TASK-274f): one transformer station per cell, the power
## line along a street with its sagging wires, and the heating pipes on supports along some streets
## at the edge of the town, on a portal over side roads. One cell or street at a time and whole
## (TownFences keeps them).

const SUPPLY := TownFences.Supply
## Between the samples that ask for the zone along a street, for the paving beside a pipe and along
## a span of wire.
const ZONE_STEP_M := 10.0
const PIPE_SAMPLE_M := 4.0
const SPAN_SAMPLE_M := 2.0


## One stretch of a street with a power line: its slots `from` .. `to` - 1, one every pole_every_m,
## with the points of the street there; the side and the pole's kind are the same all along.
class PowerLine:
	extends RefCounted
	var from := 0
	var to := 0
	var side := 0
	var item := SUPPLY.POLE_CONCRETE
	var slots := PackedVector2Array()


## Wires between two poles: their places, the directions of the line there, the sag in the middle.
class Span:
	extends RefCounted
	var a := Vector2.ZERO
	var b := Vector2.ZERO
	var dir_a := Vector2.RIGHT
	var dir_b := Vector2.RIGHT
	var sag := 0.0


## A pair of pipes along `points`: the stretches on supports and the portals between them, metres
## along.
class Pipe:
	extends RefCounted
	var points := PackedVector2Array()
	var parts: Array[Vector2] = []
	var portals: Array[Vector2] = []


var _fences: TownFences
var _rules: TownFenceRules
var _space: TownFenceSpace


func _init(fences: TownFences) -> void:
	_fences = fences
	_rules = fences.rules
	_space = TownFenceSpace.new(fences)


# --- transformers ---


## The station of `cell`: beside the street point nearest to the cell's middle that has room and is
## transformer_between_m from the stations of the cells around that come before it. The cells come
## in four turns (even or odd column and row): no two neighbours have the same, so which goes first
## does not depend on what is asked for, and a cell never asks further than three cells away.
func transformer(cell: Vector2i) -> Dictionary:
	var side := _rules.transformer_cell_m
	var own := Rect2(Vector2(cell) * side, Vector2.ONE * side)
	for tower in _fences.index.transformers:
		if own.has_point(tower):
			return {}
	var others := _stations_before(cell)
	var spots: Array = []
	for n in _fences.index.streets_in(own):
		var street := _fences.index.streets[n]
		if not TownFenceIndex._has_class(street, _rules.transformer_classes):
			continue
		var count := floori(street.length() / _rules.transformer_every_m)
		for k in count:
			var s := (k + 0.5) * _rules.transformer_every_m
			var p: Vector2 = _fences.on_street(n, s)[0]
			if own.has_point(p):
				spots.append([p.distance_to(own.get_center()), n, k, s])
	spots.sort()
	var ground := _fences.town.paving.ground
	var tried := 0
	for spot: Array in spots:
		var at := _fences.on_street(spot[1], spot[3])
		if ground.zone_at(at[0]) not in _rules.transformer_zones:
			continue
		# (a spot between two stations costs nothing: it is no try)
		if _any_within(others, at[0]):
			continue
		tried += 1
		if tried > _rules.transformer_tries:
			break
		for hand in 2:
			var item := _station(spot[1], spot[3], hand, at)
			if not own.has_point(item["position"]):
				continue
			if _any_within(others, item["position"]) or not _station_stands(item):
				continue
			return item
	return {}


static func _turn(cell: Vector2i) -> int:
	return posmod(cell.x, 2) + 2 * posmod(cell.y, 2)


func _stations_before(cell: Vector2i) -> PackedVector2Array:
	var out := PackedVector2Array()
	for x in range(-1, 2):
		for y in range(-1, 2):
			var other := cell + Vector2i(x, y)
			if _turn(other) >= _turn(cell):
				continue
			var station := _fences.transformer(other)
			if not station.is_empty():
				out.append(station["position"])
	return out


func _any_within(points: PackedVector2Array, p: Vector2) -> bool:
	for other in points:
		if other.distance_to(p) < _rules.transformer_between_m:
			return true
	return false


func _station(n: int, s: float, hand: int, at: Array) -> Dictionary:
	var ahead: Vector2 = at[1]
	var out := TownFences.out_of(ahead, hand)
	var village: bool = (
		_fences.town.paving.ground.zone_at(at[0])
		in PackedByteArray([TownGroundRules.Zone.VILLAGE, TownGroundRules.Zone.LARGE_VILLAGE])
	)
	var size := _rules.tower_size_m if village else _rules.kiosk_size_m
	var off := _fences.edge(n, s, hand).x + _rules.transformer_off_m + size.y * 0.5
	return {
		"item": SUPPLY.TOWER if village else SUPPLY.KIOSK,
		"position": at[0] + out * off,
		"dir": Vector2(out.y, -out.x),
		"half": Vector2(size.x, size.y) * 0.5,
	}


func _station_stands(item: Dictionary) -> bool:
	var p: Vector2 = item["position"]
	var half: Vector2 = item["half"]
	if _fences.town.paving.ground.zone_at(p) not in _rules.transformer_zones:
		return false
	for tower in _fences.index.transformers:
		if tower.distance_to(p) < _rules.transformer_apart_m:
			return false
	var u: Vector2 = item["dir"] * (half.x + _rules.station_room_m)
	var v := (item["dir"] as Vector2).orthogonal() * (half.y + _rules.station_room_m)
	if _fences.index.is_quiet(PackedVector2Array([p, p + u + v, p + u - v, p - u + v, p - u - v])):
		return false
	if not _space.box_clear(p, item["dir"], half, _rules.station_room_m, _rules.station_room_m):
		return false
	return _apart(
		item,
		half.length() + _rules.station_room_m,
		_rules.station_room_m,
		_rules.supply_line_m + half.length()
	)


## Whether `item` keeps `gap` from the trees, town places and street furniture and its middle
## `line_m` from every fence and wall that comes before it.
func _apart(item: Dictionary, reach: float, gap: float, line_m: float) -> bool:
	var p: Vector2 = item["position"]
	var town := _fences.town
	town.ready_points()
	if (
		TownFurnitureSpace._near_point(town.trees, p, reach)
		or TownFurnitureSpace._near_point(town.places, p, reach + TownFurniture.PLACE_RADIUS_M)
	):
		return false
	var box := Rect2(p, Vector2.ZERO).grow(line_m)
	for line in _fences.lines_in(box, TownFences.Kind.YARD):
		if line.distance(p, line_m) < line_m:
			return false
	for other in _fences.furniture_near(p, reach + 2.0):
		if TownFurnitureSpace.crowded(item, other, gap):
			return false
	return true


# --- power lines ---


## The stretches of street `n` with a power line (Array of PowerLine); its poles and wires are made
## one by one (`pole`, `span`), so that a chunk does not plan a whole street.
func power_lines(n: int) -> Array:
	var out: Array = []
	var street := _fences.index.streets[n]
	if not TownFenceIndex._has_class(street, _rules.pole_classes):
		return out
	var line: PowerLine = null
	for k in floori(street.length() / _rules.pole_every_m):
		var p: Vector2 = _fences.on_street(n, (k + 0.5) * _rules.pole_every_m)[0]
		if _fences.town.paving.ground.zone_at(p) not in _rules.pole_zones:
			line = null
			continue
		if line == null:
			line = PowerLine.new()
			line.from = k
			out.append(line)
		line.to = k + 1
		line.slots.append(p)
	out = out.filter(func(found: PowerLine) -> bool: return found.slots.size() > 1)
	for found: PowerLine in out:
		found.side = _pole_side(n, found.from, found.to)
		if _fences.unit(found.slots[0], TownFences.WOOD_SALT) < _rules.wood_share:
			found.item = SUPPLY.POLE_WOOD
	return out


## The pole of slot `k` of `line` of street `n` (an item like TownFurniture's), {} without room.
func pole(n: int, line: PowerLine, k: int) -> Dictionary:
	var out := _pole(n, (k + 0.5) * _rules.pole_every_m, line.side)
	if not out.is_empty():
		out["item"] = line.item
	return out


## The side with less sidewalk; by the hash of its beginning where both have as much.
func _pole_side(n: int, from: int, to: int) -> int:
	var walks := [0, 0]
	for k in range(from, to):
		for side in 2:
			walks[side] += int(_fences.edge(n, (k + 0.5) * _rules.pole_every_m, side).z)
	if walks[0] != walks[1]:
		return 0 if walks[0] < walks[1] else 1
	var start: Vector2 = _fences.on_street(n, (from + 0.5) * _rules.pole_every_m)[0]
	return 0 if _fences.unit(start, TownFences.SIDE_SALT) < 0.5 else 1


## The pole of the slot at `s`: there, a little along the road or further from it; {} without room.
func _pole(n: int, s: float, side: int) -> Dictionary:
	var radius := _rules.pole_radius_m
	var total := _fences.index.streets[n].length()
	for further in _rules.pole_out_m:
		for shift in _rules.pole_shifts_m:
			var here := clampf(s + shift, 0.0, total)
			var at := _fences.on_street(n, here)
			var edge := _fences.edge(n, here, side)
			var off := (
				maxf(edge.y + _rules.pole_off_m, edge.x + _rules.supply_road_m + radius) + further
			)
			var p: Vector2 = at[0] + TownFences.out_of(at[1], side) * off
			if _space.slack(p, _rules.supply_road_m + radius, _rules.pole_solid_m) < 0.0:
				continue
			var item := {
				"item": SUPPLY.POLE_CONCRETE,
				"position": p,
				"dir": at[1],
				"half": Vector2(radius, radius),
			}
			if _pole_stands(n, item):
				return item
	return {}


func _pole_stands(n: int, item: Dictionary) -> bool:
	var p: Vector2 = item["position"]
	var radius := _rules.pole_radius_m
	# Where two lines meet, the street of the higher number keeps off the other one's poles.
	var reach := _rules.pole_street_m + _rules.pole_apart_m
	for other in _fences.index.streets_in(Rect2(p, Vector2.ZERO)):
		if other >= n:
			break
		var street := _fences.index.streets[other]
		if not TownFenceIndex._has_class(street, _rules.pole_classes):
			continue
		if _off_line(p, street.line) < reach:
			return false
	for station in _fences.transformers_in(Rect2(p, Vector2.ZERO).grow(8.0)):
		if TownFurniture.distance_to(station, p) < radius + _rules.station_room_m:
			return false
	var apart := _rules.pole_apart_m
	return _apart(item, apart, apart, _rules.supply_line_m + radius)


static func _off_line(p: Vector2, line: PackedVector2Array) -> float:
	var out := INF
	for k in line.size() - 1:
		out = minf(
			out, Geometry2D.get_closest_point_to_segment(p, line[k], line[k + 1]).distance_to(p)
		)
	return out


## The wires between two neighbouring poles; null without one of them, where they are too far apart,
## a house is in the way or the wires would hang too low over the ground.
func span(from: Dictionary, to: Dictionary) -> Span:
	if from.is_empty() or to.is_empty():
		return null
	var out := Span.new()
	out.a = from["position"]
	out.b = to["position"]
	out.dir_a = from["dir"]
	out.dir_b = to["dir"]
	var length := out.a.distance_to(out.b)
	if length > _rules.span_longest_m or length < _rules.span_shortest_m:
		return null
	var steps := ceili(length / SPAN_SAMPLE_M)
	var footprints := _fences.town.footprints
	var wide := _rules.wire_house_m
	for across in _rules.wire_across_m:
		wide = maxf(wide, absf(across) + _rules.wire_house_m)
	if footprints != null:
		for k in steps + 1:
			if footprints.signed_distance(out.a.lerp(out.b, float(k) / steps), wide) < wide:
				return null
	var range_m := _rules.sag_range_m
	var wished := _rules.sag_m * pow(length / _rules.pole_every_m, 2.0)
	out.sag = minf(clampf(wished, range_m.x, range_m.y), _free_sag(out, steps))
	return out if out.sag >= range_m.x else null


## The most sag that keeps wire_over_road_m to the ground and the roads everywhere.
func _free_sag(span: Span, steps: int) -> float:
	var out := _rules.sag_range_m.y
	if not _fences.ground.is_valid():
		return out
	var a := _ground_at(span.a) + _rules.wire_height_m
	var b := _ground_at(span.b) + _rules.wire_height_m
	for k in range(1, steps):
		var t := float(k) / steps
		var room := lerpf(a, b, t) - _ground_at(span.a.lerp(span.b, t)) - _rules.wire_over_road_m
		out = minf(out, room / (4.0 * t * (1.0 - t)))
	return out


## The ground at `p` or the road raised over it, metres.
func _ground_at(p: Vector2) -> float:
	var out: float = _fences.ground.call(p)
	var earth := _fences.planner.earthworks
	return out if earth == null else maxf(out, earth.height_over(p))


# --- heating pipes ---


func pipes(n: int) -> Array:
	var out: Array = []
	var street := _fences.index.streets[n]
	if not TownFenceIndex._has_class(street, _rules.pipe_classes):
		return out
	for m in ceili(street.length() / _rules.pipe_stretch_m):
		var from := m * _rules.pipe_stretch_m
		var start: Vector2 = _fences.on_street(n, from)[0]
		if _fences.unit(start, TownFences.PIPE_SALT) >= _rules.pipe_share:
			continue
		var reach := _eligible(n, from, minf(from + _rules.pipe_stretch_m, street.length()))
		if reach.y - reach.x < _rules.pipe_min_m:
			continue
		var first := 0 if _fences.unit(start, TownFences.SIDE_SALT) < 0.5 else 1
		var best: Pipe = null
		var longest := 0.0
		for side: int in [first, 1 - first]:
			var pipe := _pipe(n, reach, side)
			if pipe != null and _length_of(pipe) > longest:
				longest = _length_of(pipe)
				best = pipe
		if best != null:
			out.append(best)
	return out


static func _length_of(pipe: Pipe) -> float:
	return pipe.parts[pipe.parts.size() - 1].y - pipe.parts[0].x


## The longest part of [from, to] of the street in a pipe zone near an estate.
func _eligible(n: int, from: float, to: float) -> Vector2:
	var steps := maxi(ceili((to - from) / ZONE_STEP_M), 1)
	var best := Vector2.ZERO
	var start := -1.0
	for k in steps + 2:
		var s := minf(from + k * ZONE_STEP_M, to)
		var good := false
		if k <= steps:
			var p: Vector2 = _fences.on_street(n, s)[0]
			good = _fences.index.near_estate(p)
		if good and start < 0.0:
			start = s
		elif not good and start >= 0.0:
			var last := to if k > steps else s - ZONE_STEP_M
			if last - start > best.y - best.x:
				best = Vector2(start, last)
			start = -1.0
	return best


## The pipes on `side` of the street between the metres of `reach`: the longest chain of stretches
## and portals; null without one of pipe_min_m.
func _pipe(n: int, reach: Vector2, side: int) -> Pipe:
	var out := Pipe.new()
	var steps := maxi(ceili((reach.y - reach.x) / PIPE_SAMPLE_M), 1)
	var last := Vector2.INF
	for k in steps + 1:
		var s := lerpf(reach.x, reach.y, float(k) / steps)
		var at := _fences.on_street(n, s)
		var off := _fences.edge(n, s, side).x + _rules.pipe_off_m
		var p: Vector2 = at[0] + TownFences.out_of(at[1], side) * off
		if last == Vector2.INF or (p - last).dot(at[1]) > PIPE_SAMPLE_M * 0.2:
			out.points.append(p)
			last = p
	if out.points.size() < 2:
		return null
	out.points = _evened(out.points)
	var half := _rules.pipe_spread_m + _rules.pipe_diameter_m * 0.5
	var room := half + _rules.clear_m
	var none: Array[Vector2] = []
	var free := _space.cut(
		out.points, room, room, none, _rules.pipe_part_m, _beside_pipe(out.points, half), half
	)
	var packed := ScatterPolyline.packed(out.points)
	var chain: Array[Vector2] = []
	var best: Array[Vector2] = []
	for piece in free:
		if not chain.is_empty() and not _portal(packed, chain[chain.size() - 1].y, piece.x):
			chain = []
		chain = chain.duplicate()
		chain.append(piece)
		if best.is_empty() or piece.y - chain[0].x > best[best.size() - 1].y - best[0].x:
			best = chain
	if best.is_empty():
		return null
	# Both ends go down into a chamber, which stands in the free ground too.
	best[0].x += _rules.pipe_chamber_m.x
	best[best.size() - 1].y -= _rules.pipe_chamber_m.x
	if best[0].y - best[0].x < _rules.pipe_part_m:
		best.pop_front()
	if (
		not best.is_empty()
		and best[best.size() - 1].y - best[best.size() - 1].x < _rules.pipe_part_m
	):
		best.pop_back()
	if best.is_empty() or best[best.size() - 1].y - best[0].x < _rules.pipe_min_m:
		return null
	out.parts = best
	for k in range(1, best.size()):
		out.portals.append(Vector2(best[k - 1].y, best[k].x))
	return out


## Whether a portal may span the metres `from` .. `to` of the pipe: only paving is in the way.
func _portal(packed: PackedVector4Array, from: float, to: float) -> bool:
	if to - from > _rules.portal_longest_m:
		return false
	var steps := maxi(ceili(to - from), 1)
	var paved := false
	for k in steps + 1:
		var at := ScatterPolyline.point_at(packed, lerpf(from, to, float(k) / steps))
		var p := Vector2(at.x, at.y)
		if _space.solid_room(p) < _rules.clear_m:
			return false
		paved = paved or _space.road_room(p) < 0.0
	return paved


## The line with its jumps (where a sidewalk begins) drawn out over three points.
static func _evened(points: PackedVector2Array) -> PackedVector2Array:
	var out := points.duplicate()
	for k in range(1, points.size() - 1):
		out[k] = (points[k - 1] + points[k] + points[k + 1]) / 3.0
	return out


## What a pipe keeps off beside the ground: fences and transformers.
func _beside_pipe(line: PackedVector2Array, half: float) -> TownFenceCrowd:
	var box := Rect2(line[0], Vector2.ZERO)
	for p in line:
		box = box.expand(p)
	box = box.grow(TownFenceSpace.STEP_M * 2.0)
	var crowd := TownFenceCrowd.new()
	crowd.add_lines(_fences.lines_in(box, TownFences.Kind.YARD), half + _rules.supply_line_m, box)
	crowd.add_items(_fences.transformers_in(box.grow(3.0)), half + _rules.supply_line_m)
	return crowd
