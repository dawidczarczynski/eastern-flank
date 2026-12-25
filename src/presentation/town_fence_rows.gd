class_name TownFenceRows
extends RefCounted
## The fences along a street (TASK-274f), one street at a time (TownFences keeps them): in front of
## the houses, one line per row of neighbours with one style and a gate per house, and the walls
## that close the narrow gaps between the street-front buildings of the inner city.

## The line in front of a row is laid every so many metres; it looks this many points around for the
## widest paving and turns towards it by this much a metre at most.
const STEP_M := 2.0
const AROUND := 3
const SLANT := 0.35


## Neighbours along a street that share one fence.
class Row:
	extends RefCounted
	## `home` results of its houses (rows_of).
	var houses: Array = []
	var style := 0
	## Metres along the street, and what the fence lies in.
	var from := 0.0
	var to := 0.0
	var box := Rect2()


var _fences: TownFences
var _rules: TownFenceRules
var _space: TownFenceSpace


func _init(fences: TownFences) -> void:
	_fences = fences
	_rules = fences.rules
	_space = TownFenceSpace.new(fences)


## [street, side, metres along, first, last metre along, distance to the road's middle] of house
## `i`; [] when no road of row_classes is near.
func home(i: int) -> Array:
	var footprints := _fences.town.footprints
	var box := footprints.bounds(i)
	var reach := _rules.house_reach_m + box.size.length() * 0.5
	var road := _fences.index.nearest(box.get_center(), reach, _rules.row_classes)
	if road.is_empty():
		return []
	var street := _fences.index.streets[road[0]]
	var a := street.line[road[1]]
	var b := street.line[int(road[1]) + 1]
	var ahead := (b - a).normalized()
	var foot := a + ahead * (float(road[2]) - street.along[road[1]])
	var near := INF
	var lo := INF
	var hi := -INF
	for p in footprints.rings(i)[0]:
		near = minf(near, Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p))
		lo = minf(lo, (p - foot).dot(ahead))
		hi = maxf(hi, (p - foot).dot(ahead))
	if near > _rules.house_reach_m:
		return []
	return [road[0], road[4], road[2], float(road[2]) + lo, float(road[2]) + hi, near]


# --- house fences ---


## The rows along street `n` that have a fence; their lines are made row by row (`fence`).
func rows(n: int) -> Array:
	var out: Array = []
	var street := _fences.index.streets[n]
	if _fences.town.footprints == null:
		return out
	if not TownFenceIndex._has_class(street, _rules.row_classes):
		return out
	for village: bool in [false, true]:
		if village and not _rules.village_fences_enabled:
			continue
		for houses: Array in rows_of(n, _rules.village_zones if village else _rules.town_zones):
			var made := _row(n, houses, village)
			if made != null:
				out.append(made)
	return out


## The rows of neighbours along street `n` in `zones`: Arrays of `home` results with the house
## number at the end, one side each, in order along the street.
func rows_of(n: int, zones: PackedByteArray) -> Array:
	var found: Array = []
	for i in _buildings_beside(n, _rules.house_reach_m, zones):
		if _fences.town.geometry.footprint_area(i) < _rules.house_min_m2:
			continue
		var home_of := _fences.home(i)
		if not home_of.is_empty() and home_of[0] == n:
			var place := home_of.slice(1)
			place.append(i)
			found.append(place)
	# [side, along, first, last, distance, house]
	found.sort_custom(
		func(a: Array, b: Array) -> bool: return [a[0], a[2], a[5]] < [b[0], b[2], b[5]]
	)
	var out: Array = []
	var last := -INF
	for k in found.size():
		var house: Array = found[k]
		if k == 0 or house[0] != found[k - 1][0] or float(house[2]) - last > _rules.row_gap_m:
			out.append([])
			last = -INF
		(out[out.size() - 1] as Array).append(house)
		last = maxf(last, house[3])
	return out


## The buildings with an outline whose middle is in `zones`, within `reach` of the street.
func _buildings_beside(n: int, reach: float, zones: PackedByteArray) -> PackedInt32Array:
	var street := _fences.index.streets[n]
	var town := _fences.town
	var seen := {}
	for k in street.line.size() - 1:
		var leg := Rect2(street.line[k], Vector2.ZERO).expand(street.line[k + 1])
		for i in town.footprints.candidates(leg.grow(reach)):
			if seen.has(i):
				continue
			var middle := town.footprints.bounds(i).get_center()
			seen[i] = (
				not town.footprints.is_point(i) and town.paving.ground.zone_at(middle) in zones
			)
	var out := PackedInt32Array()
	for i: int in seen:
		if seen[i]:
			out.append(i)
	out.sort()
	return out


## Style of a row ([] houses): -1 = this row has no fence.
func style_of(row: Array, village: bool) -> int:
	var first := _fences.town.footprints.bounds(row[0][5]).get_center()
	var share := _rules.village_share if village else _rules.town_share
	if _fences.unit(first, TownFences.SHARE_SALT) >= share:
		return -1
	return _fences.pick(first, _rules.village_styles if village else _rules.town_styles)


## The row of `houses`, null where the hash or its length leaves the fence out.
func _row(n: int, houses: Array, village: bool) -> Row:
	var out := Row.new()
	out.houses = houses
	out.style = style_of(houses, village)
	if out.style < 0:
		return null
	var last := -INF
	for house: Array in houses:
		last = maxf(last, float(house[3]))
	var total := _fences.index.streets[n].length()
	out.from = clampf(float(houses[0][2]) - _rules.row_end_m, 0.0, total)
	out.to = clampf(last + _rules.row_end_m, 0.0, total)
	if out.to - out.from < _rules.min_piece_m:
		return null
	var street := _fences.index.streets[n]
	out.box = Rect2(_fences.on_street(n, out.from)[0], Vector2.ZERO)
	out.box = out.box.expand(_fences.on_street(n, out.to)[0])
	for k in street.line.size():
		if street.along[k] > out.from and street.along[k] < out.to:
			out.box = out.box.expand(street.line[k])
	out.box = out.box.grow(TownFenceSpace.ROAD_M)
	return out


## The fence of `row` of street `n`.
func fence(n: int, row: Row) -> Array[TownFences.Line]:
	var out: Array[TownFences.Line] = []
	var side: int = row.houses[0][0]
	var from := row.from
	var to := row.to
	var made := _front_line(n, side, from, to)
	var line: PackedVector2Array = made[0]
	var stations: PackedFloat32Array = made[1]
	if line.size() < 2:
		return out
	var along := ScatterPolyline.cumulative(line)
	var gates: Array[Vector2] = []
	for house: Array in row.houses:
		var at := _at_station(stations, along, clampf(house[1], from, to))
		var half := _rules.house_gate_m * 0.5
		gates.append(Vector2(at - half, at + half))
	var pieces := _space.cut(
		line, _rules.row_road_m, _rules.clear_m, gates, _rules.min_piece_m, _beside_others(line)
	)
	for piece in pieces:
		var part := TownFences.part_of(line, piece.x, piece.y)
		out.append(TownFences.Line.new(part, row.style, TownFences.Kind.HOUSE))
	return out


## Metres along the line at the station `s` of the street.
static func _at_station(stations: PackedFloat32Array, along: PackedFloat32Array, s: float) -> float:
	var k := clampi(stations.bsearch(s) - 1, 0, stations.size() - 2)
	var span := maxf(stations[k + 1] - stations[k], 0.001)
	return lerpf(along[k], along[k + 1], clampf((s - stations[k]) / span, 0.0, 1.0))


## [points, metre of the street at each] of the line row_off_m behind the verge or sidewalk.
func _front_line(n: int, side: int, from: float, to: float) -> Array:
	var count := maxi(ceili((to - from) / STEP_M), 1) + 1
	var step := (to - from) / (count - 1)
	var off := PackedFloat32Array()
	for k in count:
		var at := _fences.edge(n, from + step * k, side)
		off.append(at.x + (0.0 if at.z > 0.0 else _fences.verge(n, from + step * k)))
	var wide := off.duplicate()
	for k in count:
		for other in range(maxi(k - AROUND, 0), mini(k + AROUND, count - 1) + 1):
			wide[k] = maxf(wide[k], off[other])
	for k in range(1, count):
		wide[k] = maxf(wide[k], wide[k - 1] - SLANT * step)
	for k in range(count - 2, -1, -1):
		wide[k] = maxf(wide[k], wide[k + 1] - SLANT * step)
	var line := PackedVector2Array()
	var stations := PackedFloat32Array()
	for k in count:
		var at := _fences.on_street(n, from + step * k)
		var ahead: Vector2 = at[1]
		var p: Vector2 = at[0] + TownFences.out_of(ahead, side) * (wide[k] + _rules.row_off_m)
		# On the inside of a bend the line would run back.
		if not line.is_empty() and (p - line[line.size() - 1]).dot(ahead) < step * 0.2:
			continue
		line.append(p)
		stations.append(from + step * k)
	return [line, stations]


## The further room a house fence needs: beside poles, transformers, clipped hedges and the fences
## that were there before (for TownFenceSpace.cut).
func _beside_others(line: PackedVector2Array) -> TownFenceCrowd:
	var box := Rect2(line[0], Vector2.ZERO)
	for p in line:
		box = box.expand(p)
	box = box.grow(TownFenceSpace.STEP_M * 2.0)
	var crowd := TownFenceCrowd.new()
	crowd.add_items(_fences.transformers_in(box), _rules.item_room_m)
	crowd.add_items(_fences.poles_in(box), _rules.item_room_m)
	crowd.add_lines(_fences.lines_in(box, TownFences.Kind.HOUSE), _rules.line_room_m, box)
	crowd.add_lines(_fences.hedges, _rules.hedge_room_m, box)
	return crowd


# --- yard walls ---


func yards(n: int) -> Array[TownFences.Line]:
	var out: Array[TownFences.Line] = []
	var street := _fences.index.streets[n]
	if (
		_fences.town.footprints == null
		or not TownFenceIndex._has_class(street, _rules.yard_classes)
	):
		return out
	var fronts: Array = []
	for i in _buildings_beside(n, _rules.yard_front_m * 3.0, _rules.yard_zones):
		var front := _front_of(n, i)
		if not front.is_empty():
			fronts.append(front)
	fronts.sort_custom(
		func(a: Array, b: Array) -> bool: return [a[0], a[1], a[5]] < [b[0], b[1], b[5]]
	)
	for k in range(1, fronts.size()):
		var a: Array = fronts[k - 1]
		var b: Array = fronts[k]
		var gap: float = float(b[1]) - float(a[2])
		if a[0] == b[0] and gap > 0.0 and gap <= _rules.yard_gap_m:
			_wall(out, n, a[4], b[3])
	return out


## [side, first, last metre along, its corner to the street at the first and at the last, number]
## of building `i` on street `n`; [] when it does not stand on the street.
func _front_of(n: int, i: int) -> Array:
	var street := _fences.index.streets[n]
	var ring: PackedVector2Array = _fences.town.footprints.rings(i)[0]
	var middle := _fences.town.footprints.bounds(i).get_center()
	var best := INF
	var leg := 0
	for k in street.line.size() - 1:
		var near := Geometry2D.get_closest_point_to_segment(
			middle, street.line[k], street.line[k + 1]
		)
		if near.distance_squared_to(middle) < best:
			best = near.distance_squared_to(middle)
			leg = k
	var a := street.line[leg]
	var ahead := (street.line[leg + 1] - a).normalized()
	var side := 1 if ahead.cross(middle - a) >= 0.0 else 0
	var out := TownFences.out_of(ahead, side)
	var front := INF
	var lo := INF
	var hi := -INF
	for p in ring:
		front = minf(front, (p - a).dot(out))
		lo = minf(lo, (p - a).dot(ahead))
		hi = maxf(hi, (p - a).dot(ahead))
	var from := street.along[leg]
	var paved := _fences.edge(n, from + (lo + hi) * 0.5, side).x
	if front < 0.0 or front - paved > _rules.yard_front_m:
		return []
	var first := Vector2.ZERO
	var last := Vector2.ZERO
	var least := Vector2(INF, INF)
	for p in ring:
		var deep := (p - a).dot(out) - front
		var at := (p - a).dot(ahead)
		if deep + (at - lo) * 1.5 < least.x:
			least.x = deep + (at - lo) * 1.5
			first = p
		if deep + (hi - at) * 1.5 < least.y:
			least.y = deep + (hi - at) * 1.5
			last = p
	return [side, from + lo, from + hi, first, last, i]


## The wall from corner `a` to corner `b` with its passage in the middle.
func _wall(out: Array[TownFences.Line], n: int, a: Vector2, b: Vector2) -> void:
	var length := a.distance_to(b)
	if length <= _rules.yard_passage_m or length > _rules.yard_gap_m * 1.5:
		return
	var middle := (a + b) * 0.5
	# Two streets may pass the same gap: the nearer one closes it.
	var road := _fences.index.nearest(middle, _rules.yard_front_m * 4.0, _rules.yard_classes)
	if road.is_empty() or road[0] != n:
		return
	var style := _fences.pick(middle, _rules.yard_styles)
	var half := _rules.yard_passage_m * 0.5
	var gaps: Array[Vector2] = [Vector2(length * 0.5 - half, length * 0.5 + half)]
	var line := PackedVector2Array([a, b])
	var box := Rect2(a, Vector2.ZERO).expand(b).grow(TownFenceSpace.STEP_M * 2.0)
	var crowd := TownFenceCrowd.new()
	crowd.add_lines(_fences.lines_in(box, TownFences.Kind.YARD), _rules.line_room_m, box)
	for piece in _space.cut(
		line, _rules.yard_road_m, _rules.yard_touch_m, gaps, _rules.yard_piece_m, crowd
	):
		var part := TownFences.part_of(line, piece.x, piece.y)
		out.append(TownFences.Line.new(part, style, TownFences.Kind.YARD))
