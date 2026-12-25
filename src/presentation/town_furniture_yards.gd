class_name TownFurnitureYards
extends TownFurniturePlanner
## The yards of the block estates (TASK-274d): carpet-beating frames and bin shelters. They are
## chosen once per cell of `bin_shelter_cell_m` from the cell's own neighbourhood, never from a
## chunk, so that no chunking doubles or loses one; a plan takes the items in its area
## (TownFurniture.yard keeps them). An item of a yard also says its `block` (footprint number).


## The yard items of the blocks whose centre lies in `cell`. Pure, any thread.
static func sites(
	town: TownFurniture, planner: RoadFurniturePlanner, cell: Vector2i
) -> Array[Dictionary]:
	var side := town.rules.bin_shelter_cell_m
	var own := Rect2(Vector2(cell) * side, Vector2(side, side))
	var finder := TownFurnitureYards.new(town, planner, own)
	return finder._find(own)


func _find(own: Rect2) -> Array[Dictionary]:
	if _town.geometry == null or _town.footprints == null:
		return _items
	var blocks: Array = []
	var box := Rect2()
	for i in _blocks_in(own):
		var c := _centre_of(i)
		blocks.append([c.x, c.y, i])
		var bounds := _town.footprints.bounds(i)
		box = bounds if blocks.size() == 1 else box.merge(bounds)
	if blocks.is_empty():
		return _items
	blocks.sort()
	_area = box.grow(_rules.yard_context_m)
	# Every item found is kept: the chunks filter by position.
	_rect = _area.grow(_rules.yard_reach_m)
	_context()
	var per := maxi(_rules.blocks_per_bin_shelter, 1)
	for n in range(0, blocks.size(), per):
		var group := blocks.slice(n, n + per)
		@warning_ignore("integer_division")
		_bin_shelter(group[group.size() / 2][2])
	for entry: Array in blocks:
		_frame(entry[2])
	return _items


func _is_block(i: int) -> bool:
	var g := _town.geometry
	if _town.footprints.is_point(i):
		return false
	var block := (
		(i < g.types.size() and g.types[i] in _town.block_types)
		or (i < g.levels.size() and g.levels[i] >= _town.block_levels)
		or (i < g.heights_dm.size() and g.heights_dm[i] >= _town.block_height_dm)
	)
	# A building without any tag counts by its size alone, as in the zone bake.
	if not block:
		block = (
			(i >= g.types.size() or g.types[i] == 0)
			and (i >= g.levels.size() or g.levels[i] == 0)
			and (i >= g.heights_dm.size() or g.heights_dm[i] == 0)
		)
	return block and g.footprint_area(i) >= _rules.block_area_m2


func _centre_of(i: int) -> Vector2:
	return _town.footprints.bounds(i).get_center()


## The block buildings of the estates whose centre is in `box`.
func _blocks_in(box: Rect2) -> PackedInt32Array:
	var out := PackedInt32Array()
	if _town.geometry == null or _town.footprints == null:
		return out
	for i in _town.footprints.in_rect(box, 0.0):
		var centre := _centre_of(i)
		if box.has_point(centre) and _zone(centre) == _rules.yard_zone and _is_block(i):
			out.append(i)
	return out


## The nearest street point to `p` within `reach` metres; Vector2.INF without.
func _street_near(p: Vector2, reach: float) -> Vector2:
	for radius: float in [reach * 0.35, reach]:
		var best := Vector2.INF
		var least := radius * radius
		for run in _town.index.runs_in(Rect2(p, Vector2.ZERO).grow(radius)):
			var class_id := _paving.roads().run_classes[run]
			if (
				class_id < TownFurniture.STREET_CLASSES.x
				or class_id > TownFurniture.STREET_CLASSES.y
			):
				continue
			var course := _paving.course(run)
			for k in course.size() - 1:
				var near := Geometry2D.get_closest_point_to_segment(p, course[k], course[k + 1])
				var d := near.distance_squared_to(p)
				if d < least:
					least = d
					best = near
		if best != Vector2.INF:
			return best
	return Vector2.INF


## A carpet-beating frame behind the block, on grass, seen from the nearest street.
func _frame(i: int) -> void:
	var centre := _centre_of(i)
	var street := _street_near(centre, _rules.yard_street_m)
	if street == Vector2.INF:
		return
	var away := (centre - street).normalized()
	var across := Vector2(-away.y, away.x)
	var support := 0.0
	for v in _town.footprints.rings(i)[0]:
		support = maxf(support, (v - centre).dot(away))
	var behind := _rules.frame_behind_m
	for lateral in _rules.frame_lateral_m:
		for share in _rules.frame_depth_shares:
			var out := support + lerpf(behind.x, behind.y, share)
			var p := centre + away * out + across * lateral
			if not _frame_ground(p, i):
				continue
			var item := _item(ITEM.FRAME, p, away, _rules.frame_size_m, 0.0)
			if _space.clear(item) and not _paving.paved_at(p):
				item["block"] = i
				_stand(item)
				return


func _frame_ground(p: Vector2, block: int) -> bool:
	var behind := _rules.frame_behind_m
	var off := _town.footprints.signed_distance_to(block, p)
	if off < behind.x or off > behind.y:
		return false
	var half := _rules.frame_size_m.x * 0.5
	for q: Vector2 in [p, p + Vector2(half, 0), p - Vector2(half, 0), p + Vector2(0, half)]:
		if _paving.ground.ground_at(q) not in _rules.frame_ground:
			return false
	return true


func _bin_shelter(block: int) -> void:
	var size := _rules.bin_shelter_size_m
	var box := _town.footprints.bounds(block).grow(_rules.bin_shelter_reach_m + size.x)
	# [distance to the block, position, away from the street or the row]
	var spots: Array = []
	for run in _town.index.runs_in(box):
		var class_id := _paving.roads().run_classes[run]
		if class_id < TownFurniture.STREET_CLASSES.x or class_id > TownFurniture.STREET_CLASSES.y:
			continue
		var look: TownPavingLook = _space.looks.get(run)
		if look == null:
			look = _paving.look(run)
		var along: PackedFloat32Array
		if look != null:
			along = _slots(look, _rules.spot_every_m, 0.5, box)
		else:
			var total := ScatterPolyline.cumulative(_paving.course(run))[-1]
			for k in floori(total / _rules.spot_every_m):
				along.append((k + 0.5) * _rules.spot_every_m)
		for s in along:
			for side in 2:
				var at := _beside(run, look, s, side) if look != null else _on_course(run, s, side)
				if at.is_empty() or not box.has_point(at["p"]):
					continue
				var off := maxf(float(at["outer"]), float(at["bay"]) + 1.0)
				var item := _at(at, ITEM.BIN_SHELTER, off + size.y * 0.5 + 0.3, size)
				_spot(spots, block, item["position"], at["out"])
	for n in _paving.parking.areas_in(box):
		for row in _paving.parking.rows(n):
			var length := row.bays * _paving.rules.parking_bay_m.x
			for end: float in [-size.y * 0.5 - 0.5, length + size.y * 0.5 + 0.5]:
				var p := row.start + row.along * end
				_spot(spots, block, p, row.along * signf(end))
	spots.sort()
	for spot: Array in spots.slice(0, _rules.bin_spots_tried):
		var item := _item(ITEM.BIN_SHELTER, spot[1], spot[2], size, 0.0)
		if _space.clear(item):
			item["block"] = block
			_stand(item)
			return


func _spot(spots: Array, block: int, p: Vector2, away: Vector2) -> void:
	var off := _town.footprints.signed_distance_to(block, p)
	if off >= 2.0 and off <= _rules.bin_shelter_reach_m:
		spots.append([off, p, away])
