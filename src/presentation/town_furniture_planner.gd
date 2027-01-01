class_name TownFurniturePlanner
extends RefCounted
## One plan of the town furniture (TASK-274d) for a rectangle, on a worker thread: the lamps of
## RoadFurniturePlanner moved onto the sidewalks, then shelters, the block estates' things, columns,
## racks, benches, bins, railings and bollards from the paving and the buildings, by the rules of
## data/visuals/town_furniture.tres. The kinds are placed in that order over the rectangle grown by
## `margin_m`, each keeping off what stands already, so the chunks agree at their borders. An item
## is a box: {item (TownFurniture.Item), position, dir (unit, along it; the side away from the
## street or road is to its right), half (half sizes along, across), lift}. Pure: all state is this
## object's.

const ITEM := TownFurniture.Item
const LANE := TownPavingLook.Lane
const PAINT := TownPavingLook.Paint
const ZONE := TownGroundRules.Zone
const KIND := RoadFurnitureRules.Kind
## Salts of the hashes.
const PHASE_SALT := 0x4D01
const SHARE_SALT := 0x4D02
const SIDE_SALT := 0x4D03

var _town: TownFurniture
var _rules: TownFurnitureRules
var _paving: TownPaving
var _planner: RoadFurniturePlanner
var _rect: Rect2
var _area: Rect2
var _seed := 0
## Roads, junctions and what stands already.
var _space: TownFurnitureSpace
## The items of the rectangle.
var _items: Array[Dictionary] = []


func _init(town: TownFurniture, planner: RoadFurniturePlanner, rect: Rect2) -> void:
	_town = town
	_rules = town.rules
	_paving = town.paving
	_planner = planner
	_rect = rect
	_area = rect.grow(_rules.margin_m)
	_seed = planner.seed_value()
	_space = TownFurnitureSpace.new(town)


## The rectangle grown by the margin: what a plan of the planner's stretches must cover.
func area() -> Rect2:
	return _area


## {"items": Array of the items in the rectangle, "lamps": the slices of the lamps that stay}.
## `found` are the planner's stretches of `area()` (the signs, lamps and zebras among them).
func plan(found: Array[Dictionary]) -> Dictionary:
	var lamps: Array[Dictionary] = []
	if not touches_town():
		for slice in found:
			if slice["kind"] == KIND.LIGHT:
				keep(lamps, slice)
		return {"items": _items, "lamps": lamps}
	_paving.prepare_base(_town.index)
	_town.ready_points()
	_space.index_area(_area.grow(_rules.road_reach_m))
	_note_signs(found)
	_space.note_rows(_area)
	_village_shelters()
	_yard_items()
	_move_lamps(lamps, found)
	_shelters()
	_columns()
	_racks_and_benches()
	_bins()
	_railings(found)
	_bollards()
	return {"items": _items, "lamps": lamps}


## The items of a `plan` and, as items, the lamps that stay.
func standing(made: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.append_array(made["items"])
	for slice: Dictionary in made["lamps"]:
		for pair: Array in _all_of(slice):
			var lamp: Dictionary = pair[1]
			var away: Vector2 = lamp["position"] - lamp["road"]
			out.append(
				_item(ITEM.LAMP, lamp["position"], away.normalized(), _rules.lamp_size_m, 0.0)
			)
	return out


## Whether anything of a town is near the rectangle.
func touches_town() -> bool:
	var ground := _paving.ground
	var origin := ground.block_rect(Vector2i.ZERO).position
	var lo := Vector2i(((_area.position - origin) / TownData.BLOCK_M).floor())
	var hi := Vector2i(((_area.end - origin) / TownData.BLOCK_M).floor())
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			if not ground.block_zones(Vector2i(x, y)).is_empty():
				return true
	for settlement in ground.settlements():
		if _village_area(settlement).intersects(_area):
			return true
	return false


## What stands whatever the chunk: the roads, bays and parking rows of the area, the signs and the
## lamps as the planner stands them. The base of a site that is chosen once for the whole map.
func _context() -> void:
	_paving.prepare_base(_town.index)
	_town.ready_points()
	_space.index_area(_area.grow(_rules.road_reach_m))
	_space.note_rows(_area)
	var found := _planner.plan_rect(_area, [KIND.SIGN, KIND.LIGHT])
	_note_signs(found)
	for slice in found:
		if slice["kind"] != KIND.LIGHT:
			continue
		for pair: Array in _all_of(slice):
			var lamp: Dictionary = pair[1]
			var away: Vector2 = lamp["position"] - lamp["road"]
			_space.add(
				_item(ITEM.LAMP, lamp["position"], away.normalized(), _rules.lamp_size_m, 0.0)
			)


## Appends the stretches of the items of `slice` that are in the rectangle.
func keep(out: Array[Dictionary], slice: Dictionary) -> void:
	_keep_lamps(out, slice, _all_of(slice))


## The estates' yard items around the rectangle, chosen once per cell (TownFurniture.yard).
func _yard_items() -> void:
	var cell := _rules.bin_shelter_cell_m
	var box := _area.grow(_rules.yard_reach_m)
	var lo := Vector2i((box.position / cell).floor())
	var hi := Vector2i((box.end / cell).floor())
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for item: Dictionary in _town.yard(_planner, Vector2i(x, y)):
				if _area.has_point(item["position"]) and _space.apart(item):
					_stand(item.duplicate())


func _note_signs(found: Array[Dictionary]) -> void:
	var points := PackedVector2Array()
	for slice in found:
		if slice["kind"] != KIND.SIGN:
			continue
		for k in int(slice["count"]):
			points.append(_slice_item(slice, k)["position"])
	_space.note_signs(points)


func _slice_item(slice: Dictionary, k: int) -> Dictionary:
	var salt := RoadFurnitureItems.salt_of(_planner.rules(), slice["kind"])
	return RoadFurnitureItems.item(slice, slice["verts"], k, _seed, salt)


# --- what stands where ---


static func _item(
	kind: int, position: Vector2, away: Vector2, size: Vector2, lift: float
) -> Dictionary:
	return {
		"item": kind,
		"position": position,
		"dir": Vector2(away.y, -away.x),
		"half": size * 0.5,
		"lift": lift,
	}


## Stands `item`: it keeps later items off; listed when it is in the rectangle (`owner` decides
## where it is given).
func _stand(item: Dictionary, owner := Vector2.INF, listed := true) -> void:
	var p: Vector2 = item["position"]
	_space.add(item)
	if listed and _rect.has_point(p if owner == Vector2.INF else owner):
		_items.append(item)


func _try(item: Dictionary) -> bool:
	if not _space.clear(item):
		return false
	_stand(item)
	return true


func _zone(p: Vector2) -> int:
	return _paving.ground.zone_at(p)


func _unit(a: int, b: int, salt: int) -> float:
	return VegetationHash.unit(VegetationHash.cell_hash(_seed, Vector2i(a, b), salt), 0)


# --- places on a street ---


## The point `s` metres along a look and its sidewalk on `side` (0 left, 1 right): {p, out (unit,
## away from the road), half (carriageway), inner, outer, bay, low, lift}; {} where nothing is
## drawn.
func _beside(run: int, look: TownPavingLook, s: float, side: int) -> Dictionary:
	if s < 0.0 or s > look.along[look.along.size() - 1]:
		return {}
	var i := look.interval_at(s)
	if look.drawn[i] == 0:
		return {}
	var a := look.points[i]
	var b := look.points[i + 1]
	var span := look.along[i + 1] - look.along[i]
	var p := a.lerp(b, clampf((s - look.along[i]) / maxf(span, 0.001), 0.0, 1.0))
	var ahead := (b - a).normalized()
	var out := Vector2(-ahead.y, ahead.x) * (1.0 if side == 1 else -1.0)
	var lanes := look.side_at(i, s, side)
	var class_id := _paving.roads().run_classes[run]
	return {
		"p": p,
		"out": out,
		"half": look.half_at(i, s),
		"inner": lanes[LANE.INNER],
		"outer": lanes[LANE.OUTER],
		"bay": lanes[LANE.BAY],
		"low": lanes[LANE.LOW],
		"lift": RoadRibbons.lift_m(RoadRibbons.rank(class_id)),
	}


## The item `across` metres off the carriageway's edge at `at` (_beside).
static func _at(at: Dictionary, kind: int, across: float, size: Vector2) -> Dictionary:
	var out: Vector2 = at["out"]
	var p: Vector2 = at["p"] + out * (float(at["half"]) + across)
	return _item(kind, p, out, size, at["lift"])


## Whether an item of `depth` whose middle is `across` metres off the edge leaves the sidewalk
## walkable: it stands off it, or walk_free_m stay free on one side.
func _leaves_room(at: Dictionary, across: float, depth: float) -> bool:
	var near := across - depth * 0.5
	var far := across + depth * 0.5
	var inner: float = at["inner"]
	var outer: float = at["outer"]
	if near >= outer or far <= inner:
		return true
	return maxf(near - inner, outer - far) >= _rules.walk_free_m - 0.001


## The distances along a look, from `spacing`'s slots at phase `phase` (0..1), near the rectangle.
func _slots(
	look: TownPavingLook, spacing: float, phase: float, box := Rect2()
) -> PackedFloat32Array:
	if not box.has_area():
		box = _area
	var out := PackedFloat32Array()
	for i in look.intervals():
		var a := look.points[i]
		var b := look.points[i + 1]
		if not Rect2(a.min(b), (b - a).abs()).grow(0.01).intersects(box, true):
			continue
		var k := ceili(look.along[i] / spacing - phase)
		var s := (k + phase) * spacing
		while s < look.along[i + 1]:
			out.append(s)
			s += spacing
	return out


func _runs_of_classes(lowest: int, highest: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for run: int in _space.looks:
		var class_id := _paving.roads().run_classes[run]
		if class_id >= lowest and class_id <= highest:
			out.append(run)
	out.sort()
	return out


func _near_junction(p: Vector2, metres: float) -> bool:
	for key: Vector2i in _space.nodes:
		if p.distance_squared_to(_space.nodes[key]["p"]) < metres * metres:
			return true
	return false


# --- lamps ---


func _all_of(slice: Dictionary) -> Array:
	var out: Array = []
	for k in int(slice["count"]):
		out.append([k, _slice_item(slice, k)])
	return out


## Appends the stretches of the lamps `kept` ([k, item] of `slice`) that are in the rectangle.
func _keep_lamps(out: Array[Dictionary], slice: Dictionary, kept: Array) -> void:
	var first := -1
	var count := 0
	var at := PackedInt32Array()
	for pair: Array in kept:
		if _rect.has_point(pair[1]["position"]):
			at.append(pair[0])
	for n in at.size() + 1:
		if n < at.size() and count > 0 and at[n] == first + count:
			count += 1
			continue
		if count > 0:
			var piece := slice.duplicate()
			piece["cell0"] = int(slice["cell0"]) + first
			piece["s_first"] = float(slice["s_first"]) + first * float(slice["step"])
			piece["count"] = count
			out.append(piece)
		if n < at.size():
			first = at[n]
			count = 1


## Every lamp of the planner: moved behind the kerb where its side of the road has a sidewalk.
func _move_lamps(out: Array[Dictionary], found: Array[Dictionary]) -> void:
	for slice in found:
		if slice["kind"] != KIND.LIGHT:
			continue
		var run: int = slice["run"]
		var look: TownPavingLook = _space.looks.get(run)
		var side := 1 if int(slice["side"]) < 0 else 0
		var stay: Array = []
		for pair: Array in _all_of(slice):
			var lamp: Dictionary = pair[1]
			var moved := {} if look == null else _moved_lamp(run, look, lamp["s"], side)
			if moved.is_empty():
				stay.append(pair)
				var away: Vector2 = lamp["position"] - lamp["road"]
				var still := _item(
					ITEM.LAMP, lamp["position"], away.normalized(), _rules.lamp_size_m, 0.0
				)
				_stand(still, Vector2.INF, false)
			else:
				_stand(moved, lamp["position"])
		_keep_lamps(out, slice, stay)


func _moved_lamp(run: int, look: TownPavingLook, s: float, side: int) -> Dictionary:
	var size := _rules.lamp_size_m
	for shift in _rules.lamp_shifts_m:
		var at := _beside(run, look, s + shift, side)
		if at.is_empty() or float(at["outer"]) <= 0.0:
			if shift == 0.0:
				return {}
			continue
		var kerb: float = at["bay"]
		for across: float in [
			kerb + _rules.lamp_behind_kerb_m,
			float(at["outer"]) + size.y * 0.5 + 0.1,
			kerb + size.y * 0.5 + 0.15,
		]:
			if not _leaves_room(at, across, size.y):
				continue
			var item := _at(at, ITEM.LAMP, across, size)
			if _zone(item["position"]) in _rules.lantern_zones:
				item["item"] = ITEM.LANTERN
			if _space.clear(item):
				return item
	return {}


# --- bus shelters ---


func _village_area(settlement: Dictionary) -> Rect2:
	return Rect2(settlement["centre"], Vector2.ZERO).grow(_rules.village_reach_m + _rules.margin_m)


## One shelter per village at the class 2-4 road point nearest its centre, the same for every chunk.
func _village_shelters() -> void:
	var settlements := _paving.ground.settlements()
	for number in settlements.size():
		if not _is_village(settlements[number]):
			continue
		if not _village_area(settlements[number]).intersects(_area):
			continue
		var shelter := _town.village(_planner, number)
		if not shelter.is_empty() and _area.has_point(shelter["position"]):
			_stand(shelter.duplicate())


static func _is_village(settlement: Dictionary) -> bool:
	var kind: int = settlement["kind"]
	return kind == TownData.Settlement.VILLAGE or kind == TownData.Settlement.LARGE_VILLAGE


## The shelter of the village at `centre`, from its own neighbourhood.
static func village_site(
	town: TownFurniture, planner: RoadFurniturePlanner, centre: Vector2
) -> Dictionary:
	var own := TownFurniturePlanner.new(
		town, planner, Rect2(centre, Vector2.ZERO).grow(town.rules.village_reach_m)
	)
	return own._find_village_shelter(centre)


func _find_village_shelter(centre: Vector2) -> Dictionary:
	_paving.prepare_base(_town.index)
	var roads := _paving.roads()
	# [distance, run, s] of the nearest point of every road of the classes.
	var found: Array = []
	for run in _town.index.runs_in(_rect):
		if (
			roads.run_classes[run] not in _rules.village_classes
			or roads.run_has_flag(run, RoadGeometry.FLAG_TUNNEL)
			or roads.run_has_flag(run, RoadGeometry.FLAG_BRIDGE)
		):
			continue
		var course := _paving.course(run)
		var s := 0.0
		var best := [INF, run, 0.0]
		for k in course.size() - 1:
			var near := Geometry2D.get_closest_point_to_segment(centre, course[k], course[k + 1])
			var d := near.distance_to(centre)
			if d < best[0]:
				best = [d, run, s + course[k].distance_to(near)]
			s += course[k].distance_to(course[k + 1])
		if best[0] <= _rules.village_reach_m:
			found.append(best)
	found.sort()
	for road: Array in found.slice(0, _rules.village_roads_tried):
		_look_around(road[1], road[2])
		for shift in _rules.village_shifts_m:
			for side: int in [1, 0]:
				var item := _shelter_at(road[1], road[2] + shift, side)
				if not item.is_empty() and _space.clear(item):
					return item
	return {}


## Takes in what stands around the places tried on `run` about `s` and nothing else: the whole
## village (600 m across) took ~130 ms on a chunk's worker (TASK-315).
func _look_around(run: int, s: float) -> void:
	var box := Rect2()
	for shift in _rules.village_shifts_m:
		var at := _on_course(run, s + shift, 0)
		if at.is_empty():
			continue
		box = box.expand(at["p"]) if box.has_area() else Rect2(at["p"], Vector2.ONE * 0.1)
	# The junctions that keep a shelter off, and the cells of the index around an item.
	var reach := maxf(_rules.shelter_junction_m, 2.0 * TownFurnitureSpace.CELL_M)
	_area = box.grow(reach + _rules.road_reach_m + _rules.shelter_size_m.x)
	_space = TownFurnitureSpace.new(_town)
	_context()


## A shelter beside `run` at `s` (not yet tested against the ground); {}: not there.
func _shelter_at(run: int, s: float, side: int) -> Dictionary:
	var size := _rules.shelter_size_m
	var at := {}
	var look: TownPavingLook = _space.looks.get(run)
	if look == null:
		look = _paving.look(run)
	if look != null:
		at = _beside(run, look, s, side)
	else:
		at = _on_course(run, s, side)
	if at.is_empty() or _near_junction(at["p"], _rules.shelter_junction_m):
		return {}
	var outer: float = at["outer"]
	var across: float
	if outer <= 0.0:
		var verge := RoadRibbons.styles().verge_m(_paving.roads().run_style(run))
		across = float(at["bay"]) + maxf(verge, _rules.shelter_off_m) + size.y * 0.5
	elif _leaves_room(at, outer - size.y * 0.5, size.y):
		across = outer - size.y * 0.5
	else:
		across = outer + size.y * 0.5 + 0.1
	return _at(at, ITEM.SHELTER, across, size)


## `_beside` on a run without a look (open country: no sidewalk).
func _on_course(run: int, s: float, side: int) -> Dictionary:
	var course := _paving.course(run)
	var along := ScatterPolyline.cumulative(course)
	if s < 0.0 or s > along[along.size() - 1]:
		return {}
	var k := 0
	while k < course.size() - 2 and along[k + 1] < s:
		k += 1
	var ahead := (course[k + 1] - course[k]).normalized()
	var p := course[k] + ahead * (s - along[k])
	return {
		"p": p,
		"out": Vector2(-ahead.y, ahead.x) * (1.0 if side == 1 else -1.0),
		"half": _town.index.widths().half_beside(run, p),
		"inner": 0.0,
		"outer": 0.0,
		"bay": 0.0,
		"low": 0.0,
		"lift": 0.0,
	}


func _shelters() -> void:
	for run in _runs_of_classes(2, 3):
		if _paving.roads().run_classes[run] not in _rules.shelter_classes:
			continue
		var look: TownPavingLook = _space.looks[run]
		var phase := _unit(run, 0, PHASE_SALT)
		for s in _slots(look, _rules.shelter_every_m, phase):
			for side in 2:
				for shift in _rules.shelter_shifts_m:
					var item := _shelter_at(run, s + shift, side)
					if (
						not item.is_empty()
						and _zone(item["position"]) in _rules.shelter_zones
						and _try(item)
					):
						break


# --- the rest of the street ---


## Advertising columns at a share of the junctions.
func _columns() -> void:
	var size := _rules.column_size_m
	var keys := _space.nodes.keys()
	keys.sort()
	for key: Vector2i in keys:
		var node: Dictionary = _space.nodes[key]
		var p: Vector2 = node["p"]
		if _unit(key.x, key.y, SHARE_SALT) >= _rules.column_share:
			continue
		if _zone(p) not in _rules.column_zones:
			continue
		var arms: Array = node["arms"]
		arms.sort()
		_column(arms, size, _unit(key.x, key.y, SIDE_SALT) < 0.5)


func _column(arms: Array, size: Vector2, right: bool) -> void:
	for arm: Array in arms:
		var look: TownPavingLook = _space.looks.get(arm[0])
		if look == null:
			continue
		var from := _rules.column_from_junction_m
		var far := from * _rules.column_far_factor
		for ds: float in [from, -from, far, -far]:
			for side: int in [1, 0] if right else [0, 1]:
				var at := _beside(arm[0], look, arm[1] + ds, side)
				if at.is_empty() or float(at["outer"]) <= 0.0:
					continue
				var across := float(at["outer"]) - size.y * 0.5 - 0.05
				if not _leaves_room(at, across, size.y):
					across = float(at["outer"]) + size.y * 0.5 + 0.1
				if _try(_at(at, ITEM.COLUMN, across, size)):
					return


## Bike racks beside a share of the shelters, then the benches: on the wider sidewalks, the park
## paths and round the squares.
func _racks_and_benches() -> void:
	var streets := _runs_of_classes(2, 5)
	_racks()
	var size := _rules.bench_size_m
	for run in streets:
		var look: TownPavingLook = _space.looks[run]
		for side in 2:
			for s in _slots(look, _rules.bench_every_m, _unit(run, side, PHASE_SALT + 1)):
				var at := _beside(run, look, s, side)
				if at.is_empty() or float(at["low"]) > 0.0:
					continue
				if float(at["outer"]) - float(at["inner"]) < _rules.bench_walk_m - 0.001:
					continue
				var item := _at(at, ITEM.BENCH, float(at["outer"]) - size.y * 0.5 - 0.05, size)
				if _zone(item["position"]) in _rules.bench_zones:
					_try(item)
	_path_benches()
	_square_benches()


func _racks() -> void:
	var size := _rules.rack_size_m
	var shelters: Array[Dictionary] = []
	for key: Vector2i in _space.placed:
		for item: Dictionary in _space.placed[key]:
			if item["item"] == ITEM.SHELTER:
				shelters.append(item)
	shelters.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool: return a["position"] < b["position"]
	)
	for shelter in shelters:
		var p: Vector2 = shelter["position"]
		if _zone(p) not in _rules.rack_zones:
			continue
		if _unit(roundi(p.x), roundi(p.y), SHARE_SALT + 1) >= _rules.rack_share:
			continue
		var dir: Vector2 = shelter["dir"]
		var away := dir.orthogonal()
		var from := _rules.rack_from_shelter_m
		for ds: float in [from, -from]:
			var item := _item(ITEM.RACK, p + dir * ds, away, size, shelter["lift"])
			if _try(item):
				break


func _path_benches() -> void:
	var size := _rules.bench_size_m
	for run in _runs_of_classes(TownPaving.FOOT_CLASS, TownPaving.FOOT_CLASS):
		var look: TownPavingLook = _space.looks[run]
		for s in _slots(look, _rules.bench_every_m, _unit(run, 0, PHASE_SALT + 1)):
			var i := look.interval_at(s)
			var paint := (look.ext[i] >> TownPavingLook.PAINT_SHIFT) & 7
			if paint != PAINT.PARK_PAVERS and paint != PAINT.ASPHALT:
				continue
			var side := 1 if _unit(run, floori(s), SIDE_SALT + 1) < 0.5 else 0
			var at := _beside(run, look, s, side)
			if not at.is_empty():
				_try(_at(at, ITEM.BENCH, _rules.path_bench_off_m + size.y * 0.5, size))


func _square_benches() -> void:
	var size := _rules.bench_size_m
	for n in _town.squares.size():
		var ring := _town.squares[n]
		var box := Rect2(ring[0], Vector2.ZERO)
		for p in ring:
			box = box.expand(p)
		if not box.intersects(_area):
			continue
		var closed := ring.duplicate()
		closed.append(ring[0])
		var along := ScatterPolyline.cumulative(closed)
		var s := _rules.bench_every_m * 0.5
		var k := 0
		while s < along[along.size() - 1]:
			while along[k + 1] < s:
				k += 1
			var ahead := (closed[k + 1] - closed[k]).normalized()
			var inward := Vector2(-ahead.y, ahead.x)
			var p := closed[k] + ahead * (s - along[k])
			if not Geometry2D.is_point_in_polygon(p + inward * 0.2, ring):
				inward = -inward
			# The bench's back to the edge, its seat to the square.
			var item := _item(ITEM.BENCH, p + inward * _rules.square_inset_m, -inward, size, 0.0)
			if _area.has_point(item["position"]):
				_try(item)
			s += _rules.bench_every_m


func _bins() -> void:
	var size := _rules.bin_size_m
	var benches := PackedVector2Array()
	for key: Vector2i in _space.placed:
		for item: Dictionary in _space.placed[key]:
			if item["item"] == ITEM.BENCH:
				benches.append(item["position"])
	for run in _runs_of_classes(2, 5):
		var look: TownPavingLook = _space.looks[run]
		for side in 2:
			for s in _slots(look, _rules.bin_every_m, _unit(run, side, PHASE_SALT + 2)):
				var at := _beside(run, look, s, side)
				if at.is_empty() or float(at["outer"]) <= 0.0 or float(at["low"]) > 0.0:
					continue
				var across := float(at["outer"]) - size.y * 0.5 - 0.05
				var item := _at(at, ITEM.BIN, across, size)
				var p: Vector2 = item["position"]
				if (
					_leaves_room(at, across, size.y)
					and _zone(p) in _rules.bin_zones
					and not _any_within(benches, p, _rules.bin_from_bench_m)
				):
					_try(item)


static func _any_within(points: PackedVector2Array, p: Vector2, metres: float) -> bool:
	for q in points:
		if q.distance_squared_to(p) < metres * metres:
			return true
	return false


## Railings along the kerb before and after every zebra crossing of a class 2 road with a sidewalk.
func _railings(found: Array[Dictionary]) -> void:
	var size := _rules.railing_size_m
	var clear := _planner.rules().zebra_width_m * 0.5 + 0.5
	for slice in found:
		if slice["kind"] != KIND.ZEBRA or int(slice.get("class", 0)) != _rules.railing_class:
			continue
		var run: int = slice["run"]
		var look: TownPavingLook = _space.looks.get(run)
		if look == null:
			continue
		for side in 2:
			for toward: float in [-1.0, 1.0]:
				var s: float = slice["s_first"] + toward * (clear + size.x * 0.5)
				var at := _beside(run, look, s, side)
				if at.is_empty() or float(at["outer"]) <= 0.0:
					continue
				var across := float(at["bay"]) + _rules.railing_off_kerb_m
				if _leaves_room(at, across, size.y):
					_try(_at(at, ITEM.RAILING, across, size))


## Bollards every 2 m along a share of the sidewalk stretches of the old town.
func _bollards() -> void:
	var size := _rules.bollard_size_m
	var stretch := _rules.bollard_stretch_m
	for run in _runs_of_classes(2, 5):
		var look: TownPavingLook = _space.looks[run]
		for side in 2:
			var current := -1
			var wanted := false
			for s in _slots(look, _rules.bollard_every_m, 0.5):
				var n := floori(s / stretch)
				if n != current:
					current = n
					wanted = (
						_unit(run * 2 + side, n, SHARE_SALT + 2) < _rules.bollard_share
						and _stretch_in(look, n * stretch, stretch, _rules.bollard_zones)
					)
				if not wanted:
					continue
				var at := _beside(run, look, s, side)
				if at.is_empty() or float(at["outer"]) <= 0.0 or float(at["low"]) > 0.0:
					continue
				var across := float(at["bay"]) + _rules.bollard_off_kerb_m
				var item := _at(at, ITEM.BOLLARD, across, size)
				if (
					_zone(item["position"]) in _rules.bollard_zones
					and _leaves_room(at, across, size.y)
					and not _near_junction(at["p"], _rules.bollard_junction_m)
				):
					_try(item)


## Whether an end or the middle of the stretch of a look from `from` is in one of `zones`.
func _stretch_in(look: TownPavingLook, from: float, length: float, zones: PackedByteArray) -> bool:
	var end := look.along[look.along.size() - 1]
	for share: float in [0.0, 0.5, 1.0]:
		var s := minf(from + share * length, end)
		var i := look.interval_at(s)
		if _zone(look.points[i]) in zones:
			return true
	return false
