class_name TownFurniture
extends RefCounted
## The town street furniture (TASK-274d) as the road furniture layer asks it: what the planner of a
## chunk (TownFurniturePlanner) reads - the paving, the road index, the buildings, the street trees
## and the town places - and the answers for other layers (`items_in`, `stands_at`, TASK-274f).
## Everything is planned per rectangle on the chunk's worker; an item belongs to the rectangle its
## position is in (a lamp: the position it stood at before it moved onto the sidewalk), so chunks
## plan alone. Metres, the frame of RoadGeometry. Made on the main thread and complete before the
## first plan (`make`, `avoid`), read-only after it but for the caches (mutex): what is made once
## per map is made on the first worker that asks, outside the lock (every maker is pure, so two
## workers may make the same and the first one's stands).

## What stands where; the order of the drawn kinds and variants is DRAWN.
enum Item { LAMP, LANTERN, SHELTER, BIN_SHELTER, FRAME, COLUMN, RACK, BENCH, BIN, RAILING, BOLLARD }

const KIND := RoadFurnitureRules.Kind
## Per Item: [drawn kind, variant inside the kind's mesh].
const DRAWN: Array = [
	[KIND.LIGHT, 0],
	[KIND.LANTERN, 0],
	[KIND.SHELTER, 0],
	[KIND.BIN_SHELTER, 0],
	[KIND.YARD, 0],
	[KIND.YARD, 1],
	[KIND.STREET_SET, 0],
	[KIND.STREET_SET, 1],
	[KIND.STREET_SET, 2],
	[KIND.STREET_SET, 3],
	[KIND.STREET_SET, 4],
]
## The drawn kinds LOW leaves out.
const SMALL_KINDS: Array[int] = [KIND.STREET_SET, KIND.YARD]
## The widest half depth of an item, metres: how far past a road's edge a segment reaches.
const ITEM_REACH_M := 1.5
## Cell of the indices of trees and places, metres.
const POINT_CELL_M := 16.0
## Room a shed, a play thing or a flower bed of TownPlaces keeps, metres.
const PLACE_RADIUS_M := 1.5
## The street classes (a way with a name and a kerb; service roads count as streets too).
const STREET_CLASSES := Vector2i(2, 5)

var rules: TownFurnitureRules
var paving: TownPaving
var index: RoadRibbonChunks
var footprints: BuildingFootprints
var geometry: BuildingGeometry
## Outer ring of the squares of the towns.
var squares: Array[PackedVector2Array] = []
## Building type ids that make a block (TownGroundRules.block_types).
var block_types := PackedByteArray()
var block_levels := 0
var block_height_dm := 0
## Cell -> PackedVector2Array of the street trees / of the sheds, props and beds of TownPlaces.
var trees := {}
var places := {}
## Cell -> PackedInt32Array of the rows of graves (pieces of `grave_places`) that come near.
var grave_rows := {}
var grave_places: TownPlaces
## Whether `apply` keeps what stands in its rectangle for `standing` (the town fences ask for it).
var keeps_standing := false
## Key -> what was made once: a run's road segments and junctions, village shelters, yard cells.
var _cache := {}
var _mutex := Mutex.new()
## The street trees and town places still to be indexed (`avoid_sources`); null when done.
var _lines: TreeLines
var _town_places: TownPlaces
var _points_wanted := false
var _squares_wanted := false
var _points_mutex := Mutex.new()


## The furniture of the towns of `paving_in` over the roads of `index_in`; `buildings` the geometry
## of paving.footprints (null: none). Main thread.
static func make(
	paving_in: TownPaving,
	index_in: RoadRibbonChunks,
	buildings: BuildingGeometry,
	table: TownFurnitureRules = null
) -> TownFurniture:
	if paving_in == null or index_in == null:
		return null
	var out := TownFurniture.new()
	out.rules = table if table != null else TownFurnitureRules.shipped()
	out.paving = paving_in
	out.index = index_in
	out.footprints = paving_in.footprints
	out.geometry = buildings
	var ground_rules := TownGroundRules.shipped()
	var tags := BuildingTags.shipped()
	for type_name in ground_rules.block_types:
		var id := tags.type_id(type_name)
		if id > 0:
			out.block_types.append(id)
	out.block_levels = ground_rules.block_min_levels
	out.block_height_dm = roundi(ground_rules.block_min_height_m * 10.0)
	out._squares_wanted = true
	return out


## Keeps the items off the street trees `tree_points` and the places `place_points` (metres).
## Before the first plan.
func avoid(tree_points: PackedVector2Array, place_points: PackedVector2Array) -> void:
	trees = _cells_of(tree_points)
	places = _cells_of(place_points)


## `avoid` for the street trees of `lines` and the places of `made` (null: none), indexed on the
## first worker that plans (`ready_points`). Before the first plan; both are read only.
func avoid_sources(lines: TreeLines, made: TownPlaces) -> void:
	_lines = lines
	_town_places = made
	_points_wanted = true


## Indexes what `avoid_sources` was given and finds the squares, once. Any thread; a plan asks
## before it reads them.
func ready_points() -> void:
	_points_mutex.lock()
	if _points_wanted:
		avoid(street_trees(_lines), place_points(_town_places))
		_note_graves(_town_places)
		_points_wanted = false
	if _squares_wanted:
		var kinds := TownPavingRules.kinds_of(rules.square_tags)
		# Walks every area of the map: tens of milliseconds, so not on the main thread.
		for area in paving.ground.areas():
			if area.kind in kinds and not area.rings.is_empty():
				squares.append(area.rings[0])
		_squares_wanted = false
	_points_mutex.unlock()


func _note_graves(made: TownPlaces) -> void:
	grave_places = made
	if made == null:
		return
	var mpu := MapScale.metres_per_unit
	for piece in made.piece_count():
		if int(made.pieces[piece].z) != TownPlaces.Kind.STONE:
			continue
		var ends := _row_ends(made, piece, mpu)
		var box := Rect2(ends[0], Vector2.ZERO).expand(ends[1]).grow(2.0)
		for key in TownFenceIndex._cells(box, POINT_CELL_M):
			var list: PackedInt32Array = grave_rows.get(key, PackedInt32Array())
			list.append(piece)
			grave_rows[key] = list


static func _row_ends(made: TownPlaces, piece: int, mpu: float) -> PackedVector2Array:
	var first := int(made.pieces[piece].x)
	var a := made.vertices[first]
	var b := made.vertices[first + int(made.pieces[piece].y) - 1]
	return PackedVector2Array([Vector2(a.x, a.y) * mpu, Vector2(b.x, b.y) * mpu])


## Metres from `p` to the nearest grave, at most `most` (up to 2 m). After `ready_points`.
func grave_distance(p: Vector2, most: float) -> float:
	var out := most
	for piece: int in grave_rows.get(Vector2i((p / POINT_CELL_M).floor()), PackedInt32Array()):
		var ends := _row_ends(grave_places, piece, MapScale.metres_per_unit)
		var near := Geometry2D.get_closest_point_to_segment(p, ends[0], ends[1])
		if near.distance_to(p) >= out:
			continue
		var slots := int(grave_places.pieces[piece].w)
		var share := ends[0].distance_to(near) / maxf(ends[0].distance_to(ends[1]), 0.001)
		var slot := floori(share * slots)
		for k in range(maxi(slot - 1, 0), mini(slot + 1, slots - 1) + 1):
			var grave := grave_places.item(piece, k)
			if not grave.is_empty():
				out = minf(out, (grave["position"] as Vector2).distance_to(p))
	return out


## The positions (metres) of the street trees among `lines` (null: none).
static func street_trees(lines: TreeLines) -> PackedVector2Array:
	var out := PackedVector2Array()
	if lines == null:
		return out
	var mpu := MapScale.metres_per_unit
	for piece in lines.piece_count():
		if int(lines.pieces[piece].z) != TreeLines.Kind.STREET:
			continue
		for slot in int(lines.pieces[piece].w):
			var at := lines.slot_point(piece, slot)
			if at.z >= 0.0:
				out.append(Vector2(at.x, at.y) * mpu)
	return out


## The sheds, props and beds of `made` (null: none), metres.
static func place_points(made: TownPlaces) -> PackedVector2Array:
	var out := PackedVector2Array()
	if made == null:
		return out
	for list: Array in [made.sheds, made.props, made.beds]:
		for point: Array in list:
			out.append(point[0])
	return out


## Every town item of `rect` (metres), the moved lamps among them: {item (Item), position, dir
## (unit, along the item), half (Vector2 half sizes along and across)}. Lamps that did not move stay
## the planner's. Any thread.
func items_in(planner: RoadFurniturePlanner, rect: Rect2) -> Array[Dictionary]:
	var work := TownFurniturePlanner.new(self, planner, rect)
	var kinds := [KIND.SIGN, KIND.LIGHT, KIND.ZEBRA]
	return work.plan(planner.plan_rect(work.area(), kinds))["items"]


## Everything of the street furniture that stands in `rect` (metres), the lamps the planner left
## where they were among it (as LAMP items). Kept per rectangle, also by `apply`: a layer that asks
## for the chunks of the furniture layer gets what that layer has planned already (TASK-274f). The
## list is shared, not to be changed. Any thread.
func standing(planner: RoadFurniturePlanner, rect: Rect2) -> Array[Dictionary]:
	return _once(["standing", rect], _standing.bind(planner, rect))


## `standing` where it is known already, else null. Any thread.
func known_standing(rect: Rect2) -> Variant:
	_mutex.lock()
	var found: Variant = _cache.get(["standing", rect])
	_mutex.unlock()
	return found


func _standing(planner: RoadFurniturePlanner, rect: Rect2) -> Array[Dictionary]:
	var work := TownFurniturePlanner.new(self, planner, rect)
	var kinds := [KIND.SIGN, KIND.LIGHT, KIND.ZEBRA]
	return work.standing(work.plan(planner.plan_rect(work.area(), kinds)))


## Whether an item of this layer stands within `radius` metres of `p`. Any thread; a whole area is
## cheaper asked with one items_in.
func stands_at(planner: RoadFurniturePlanner, p: Vector2, radius: float) -> bool:
	for item in items_in(planner, Rect2(p, Vector2.ZERO).grow(radius + 8.0)):
		if distance_to(item, p) <= radius:
			return true
	return false


## Metres from `p` to the box of `item`.
static func distance_to(item: Dictionary, p: Vector2) -> float:
	var dir: Vector2 = item["dir"]
	var half: Vector2 = item["half"]
	var from := p - (item["position"] as Vector2)
	var local := Vector2(from.dot(dir), from.dot(dir.orthogonal())).abs() - half
	return local.max(Vector2.ZERO).length()


## The stretches of `rect`: RoadFurniturePlanner's, with the town's furniture added and its lamps
## moved onto the sidewalks. Away from towns exactly `planner.plan_rect(rect)`. Worker thread.
func apply(planner: RoadFurniturePlanner, rect: Rect2) -> Array[Dictionary]:
	var work := TownFurniturePlanner.new(self, planner, rect)
	if not work.touches_town():
		return planner.plan_rect(rect)
	var found := planner.plan_rect(work.area())
	var made := work.plan(found)
	if keeps_standing:
		_once(["standing", rect], func() -> Array[Dictionary]: return work.standing(made))
	var out: Array[Dictionary] = []
	for slice in found:
		if slice["kind"] != KIND.LIGHT:
			work.keep(out, slice)
	out.append_array(made["lamps"])
	for item: Dictionary in made["items"]:
		out.append(slice_of(item))
	return out


## A stretch of one item for RoadFurnitureTexture: a short line through it, the item in the middle,
## the mesh's +Z to the right of `dir`.
static func slice_of(item: Dictionary) -> Dictionary:
	var drawn: Array = DRAWN[item["item"]]
	var p: Vector2 = item["position"]
	var dir: Vector2 = item["dir"]
	var a := p - dir
	var b := p + dir
	return {
		"kind": drawn[0],
		"run": 0,
		"cell0": roundi(p.x * 4.0) * 7919 + roundi(p.y * 4.0),
		"s_first": 1.0,
		"step": 1.0,
		"count": 1,
		"jitter_m": 0.0,
		"side": -1,
		"offset_m": 0.0,
		"param": drawn[1],
		"lift_m": item["lift"],
		"verts": PackedVector4Array([Vector4(a.x, a.y, 0.0, 0.0), Vector4(b.x, b.y, 2.0, 0.0)]),
		"class": 0,
		"free": true,
	}


## The value of `key`, made by `maker` the first time (outside the lock). Any thread.
func _once(key: Variant, maker: Callable) -> Variant:
	_mutex.lock()
	var known := _cache.has(key)
	var found: Variant = _cache.get(key)
	_mutex.unlock()
	if known:
		return found
	found = maker.call()
	_mutex.lock()
	if not _cache.has(key):
		_cache[key] = found
	found = _cache[key]
	_mutex.unlock()
	return found


## The shelter of the village of settlement `number` ({}: none): where its own neighbourhood puts
## it, unless that overlaps the shelter of a village of a lower number. Any thread.
func village(planner: RoadFurniturePlanner, number: int) -> Dictionary:
	return _once(["village", number], _village.bind(planner, number))


func _village(planner: RoadFurniturePlanner, number: int) -> Dictionary:
	var settlements := paving.ground.settlements()
	var mine := _village_site(planner, number)
	if mine.is_empty():
		return mine
	var centre: Vector2 = settlements[number]["centre"]
	for other in number:
		var apart: Vector2 = settlements[other]["centre"] - centre
		if apart.length() > 2.0 * rules.village_reach_m + rules.shelter_size_m.x * 2.0:
			continue
		if not TownFurniturePlanner._is_village(settlements[other]):
			continue
		var theirs := _village_site(planner, other)
		if not theirs.is_empty() and TownFurnitureSpace.crowded(mine, theirs, rules.gap_m):
			return {}
	return mine


func _village_site(planner: RoadFurniturePlanner, number: int) -> Dictionary:
	var centre: Vector2 = paving.ground.settlements()[number]["centre"]
	return _once(
		["village_site", number], TownFurniturePlanner.village_site.bind(self, planner, centre)
	)


## The yard items of the estate cell `cell`: those of its own sites that no site of a
## neighbouring cell before it (row by row) crowds. Any thread.
func yard(planner: RoadFurniturePlanner, cell: Vector2i) -> Array[Dictionary]:
	return _once(["yard", cell], _yard.bind(planner, cell))


func _yard(planner: RoadFurniturePlanner, cell: Vector2i) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var mine := _yard_sites(planner, cell)
	if mine.is_empty():
		return out
	var before: Array[Dictionary] = []
	for step: Vector2i in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0)]:
		before.append_array(_yard_sites(planner, cell + step))
	for item in mine:
		var free := true
		for other in before:
			if TownFurnitureSpace.crowded(item, other, rules.gap_m):
				free = false
				break
		if free:
			out.append(item)
	return out


func _yard_sites(planner: RoadFurniturePlanner, cell: Vector2i) -> Array[Dictionary]:
	return _once(["yard_sites", cell], TownFurnitureYards.sites.bind(self, planner, cell))


## The junctions on `run`: [node key, point, metres along] each, made once. Any thread.
func junctions(run: int) -> Array:
	return _once(["junctions", run], _junctions.bind(run))


func _junctions(run: int) -> Array:
	var out: Array = []
	var course := paving.course(run)
	var s := 0.0
	for k in course.size():
		if k > 0:
			s += course[k - 1].distance_to(course[k])
		if paving.arms_at(course[k]) >= 3:
			out.append([RoadCurves.key(course[k]), course[k], s])
	return out


## The drawn legs of `run` with its look (null: none), made once: [a, b, half at a, half at b,
## bay left, bay right, the box an item on them lies in, the sidewalk: inner and outer left and
## right at a, then at b (empty without a look)]. A painted path's half is its own. Any thread.
func segments(run: int, look: TownPavingLook) -> Array:
	return _once(["segments", run], _segments_of.bind(run, look))


func _segments_of(run: int, look: TownPavingLook) -> Array:
	var found: Array = []
	if look != null:
		for i in look.intervals():
			if look.drawn[i] == 0:
				continue
			var bay := [0.0, 0.0]
			var walk := PackedFloat32Array()
			var widest := 0.0
			for end in 2:
				for side in 2:
					var at := look.side_at(i, look.along[i + end], side)
					walk.append(at[TownPavingLook.Lane.INNER])
					walk.append(at[TownPavingLook.Lane.OUTER])
					widest = maxf(widest, at[TownPavingLook.Lane.OUTER])
			for side in 2:
				bay[side] = maxf(
					look.lanes[TownPavingLook.lane(i, side, 0) + TownPavingLook.Lane.BAY],
					look.lanes[TownPavingLook.lane(i, side, 1) + TownPavingLook.Lane.BAY]
				)
			found.append(
				_segment(
					[look.points[i], look.points[i + 1]],
					[look.half[i], look.half_to[i]],
					bay,
					walk,
					widest
				)
			)
		return found
	var course := paving.course(run)
	var widths := index.widths()
	var half := widths.half_beside(run, course[0])
	for k in course.size() - 1:
		var next := widths.half_beside(run, course[k + 1])
		found.append(
			_segment(
				[course[k], course[k + 1]], [half, next], [0.0, 0.0], PackedFloat32Array(), 0.0
			)
		)
		half = next
	return found


static func _segment(
	ends: Array, half: Array, bay: Array, walk: PackedFloat32Array, widest: float
) -> Array:
	var a: Vector2 = ends[0]
	var b: Vector2 = ends[1]
	var beside := maxf(maxf(bay[0], bay[1]), widest)
	var reach := maxf(half[0], half[1]) + beside + ITEM_REACH_M
	var bounds := Rect2(a.min(b), (b - a).abs()).grow(reach)
	return [a, b, half[0], half[1], bay[0], bay[1], bounds, walk]


static func _cells_of(points: PackedVector2Array) -> Dictionary:
	var out := {}
	for p in points:
		var key := Vector2i((p / POINT_CELL_M).floor())
		var list: PackedVector2Array = out.get(key, PackedVector2Array())
		list.append(p)
		out[key] = list
	return out
