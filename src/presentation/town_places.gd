class_name TownPlaces
extends RefCounted
## The places of the towns (TASK-274c): graves, clipped hedges, allotment sheds and fruit trees,
## playgrounds, goals, flower beds and planters. Per map and once, on a worker thread, `plan` turns
## the polygons into pieces: stretches of rows (ADR 0042's split: rows on the CPU, items on the GPU)
## and lists of single points. Every item of a piece is a pure function of (seed, slot, piece):
## `item`, whose GLSL twin is town_places.gdshaderinc (TownPlacesField draws it).
##
## For TASK-274d/f: `sheds`, `props` and `beds` list what stands where (metres), so that
## street furniture and fences can keep off. Cosmetic only: no GameState.rng.

enum Kind { STONE, HEDGE, SHED, PROP, FLOWER }
## The merged models of the prop list, as INSTANCE_CUSTOM.r.
enum Prop { SLIDE, SWING, SANDBOX, CLIMBER, SEESAW, GOAL, GOAL_BIG, PLANTER, BED, COUNT }

const PIECE_SLOTS := 64
const TEXTURE_WIDTH := 1024
const ITEM_SALT := 0x7E01
const PLAN_SALT := 0x7E02
## unit() parts of the item hash.
const PART_STANDS := 0
const PART_MODEL := 1
const PART_TINT := 2
const PART_COLOUR := 3
const PART_WIDE := 4
const PART_TALL := 5
const PART_ALONG := 6
const PART_ACROSS := 7
## Index in `most` of the graves within grave_lite_m.
const NEAR_GRAVES := Kind.FLOWER + 1
const MIN_GROUND := AreaTreeRules.MIN_GROUND
const PLAY_MODELS := 5
const TRIES := 24
const BED_TRIES := 6

var rules: TownGreenRules
var green: TownGreenMap
var seed_value := 0
## World units: x, z, distance along the piece's line (STONE, HEDGE) or yaw (the others), then the
## model (Prop; FLOWER: 1 = in a planter; first vertex of STONE: its spot in the lap of aisles).
var vertices := PackedVector4Array()
## Per piece: first vertex, vertices, Kind, slots.
var pieces := PackedVector4Array()
## Per piece: centre x, z, reach (world units), step along the line (world units).
var bounds := PackedVector4Array()
## Rows of fruit trees (metres), for TreeLines (Kind.ORCHARD).
var orchards: Array[PackedVector2Array] = []
## Corners of the plots, and [position, yaw] / [position, yaw, Prop] of what stands (metres).
var plots: Array[PackedVector2Array] = []
var sheds: Array = []
var props: Array = []
var beds: Array = []
## Per Kind (and NEAR_GRAVES) the most slots within its range of any point: the lists' sizes.
var most := PackedInt32Array()
## Blocks (TownData.BLOCK_M) with a piece or with ground for weeds: elsewhere the layer sleeps.
var _busy := {}
var _mpu := 1.0
var _footprints: BuildingFootprints


static func plan(map: TownGreenMap, footprints: BuildingFootprints, seed_in: int) -> TownPlaces:
	var out := TownPlaces.new()
	out.green = map
	out.rules = map.rules
	out.seed_value = seed_in & 0xFFFFFFFF
	out._mpu = map.ground.metres_per_unit
	out._footprints = footprints
	var places := map.rules.places()
	var pitches := TownPavingRules.kinds_of(map.rules.pitch_tags)
	var playgrounds := TownPavingRules.kinds_of(map.rules.playground_tags)
	for area in map.ground.ground.areas():
		if area.kind in pitches:
			out._add_goals(area)
		elif area.kind in playgrounds:
			out._add_playground(area)
		match places[area.kind]:
			TownGreenRules.Place.CEMETERY:
				out._add_graves(area)
			TownGreenRules.Place.ALLOTMENT:
				out._add_plots(area)
			TownGreenRules.Place.PARK, TownGreenRules.Place.SQUARE:
				out._add_beds(area)
	out._add_points(Kind.SHED, out.sheds)
	out._add_points(Kind.PROP, out.props + out.beds)
	if map.rules.flower_per_m2 > 0.0 and map.rules.flower_range_m > 0.0:
		for bed: Array in out.beds:
			out._add_flowers(bed)
	out._footprints = null
	out._count_most()
	out._mark_busy()
	return out


## The clipped hedges of TownStreetGreen (metres).
func add_hedges(lines: Array[PackedVector2Array]) -> void:
	for line in lines:
		_add_hedge(line)
		_mark(pieces.size() - 1)
	most[Kind.HEDGE] = slots_within(Kind.HEDGE, rules.place_range_m)


## Whether anything may be drawn round `p` (world units): a piece or rough ground in the blocks next
## to it (they reach further than place_range_m).
func near(p: Vector2) -> bool:
	var block := Vector2i((p * _mpu / TownData.BLOCK_M).floor())
	for x in range(-1, 2):
		for y in range(-1, 2):
			if _busy.has(block + Vector2i(x, y)):
				return true
	return false


func _mark_busy() -> void:
	for n in pieces.size():
		_mark(n)
	var town := green.ground.ground
	for block in town.blocks():
		var classes := town.block_classes(block)
		if (
			classes.has(TownGroundRules.Ground.ROUGH_GRASS)
			or classes.has(TownGroundRules.Ground.SCRUB)
		):
			_busy[Vector2i((town.block_rect(block).get_center() / TownData.BLOCK_M).floor())] = true


## Every block the piece touches.
func _mark(n: int) -> void:
	var at := Vector2(bounds[n].x, bounds[n].y) * _mpu
	var reach := Vector2.ONE * bounds[n].z * _mpu
	var first := Vector2i(((at - reach) / TownData.BLOCK_M).floor())
	var last := Vector2i(((at + reach) / TownData.BLOCK_M).floor())
	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			_busy[Vector2i(x, y)] = true


func _count_most() -> void:
	most.resize(Kind.size() + 1)
	for kind: Kind in [Kind.STONE, Kind.SHED, Kind.PROP]:
		most[kind] = slots_within(kind, rules.place_range_m)
	if rules.flower_range_m > 0.0:
		most[Kind.FLOWER] = slots_within(Kind.FLOWER, rules.flower_range_m)
	most[NEAR_GRAVES] = slots_within(Kind.STONE, rules.grave_lite_m)


func piece_count() -> int:
	return pieces.size()


## The most items of `kind` a map can show at once: its slots within `reach_m` of a point.
func slots_within(kind: Kind, reach_m: float) -> int:
	var side := reach_m / _mpu
	var cells := {}
	for n in pieces.size():
		if int(pieces[n].z) != kind:
			continue
		var first := int(pieces[n].x)
		var a := Vector2(vertices[first].x, vertices[first].y)
		var slots := int(pieces[n].w)
		# Rows and hedges are straight enough to count between their ends.
		var step := Vector2.ZERO
		if kind == Kind.STONE or kind == Kind.HEDGE:
			var last := vertices[first + int(pieces[n].y) - 1]
			step = (Vector2(last.x, last.y) - a) / slots
		var points := kind == Kind.SHED or kind == Kind.PROP
		for slot in slots:
			var p := a + step * (slot + 0.5)
			if points:
				p = Vector2(vertices[first + slot].x, vertices[first + slot].y)
			var key := Vector2i((p / side).floor())
			cells[key] = int(cells.get(key, 0)) + 1
	var largest := 0
	for key: Vector2i in cells:
		var total := 0
		for x in range(-1, 2):
			for y in range(-1, 2):
				total += int(cells.get(key + Vector2i(x, y), 0))
		largest = maxi(largest, total)
	return largest


# --- items (the twin of town_places.gdshaderinc) ---


## The item of a slot, {} without: {kind, position (metres, XZ), yaw, custom, size (x, y, z scale of
## the model), lift (metres)}. Buildings and water are the callers' (BuildingMask, the lattice).
func item(piece: int, slot: int) -> Dictionary:
	var head := pieces[piece]
	if slot >= int(head.w):
		return {}
	var kind := int(head.z) as Kind
	var first := int(head.x)
	var h := VegetationHash.cell_hash(seed_value, Vector2i(slot, piece), ITEM_SALT)
	var tint := lerpf(0.8, 1.15, VegetationHash.unit(h, PART_TINT))
	var custom := Color(0.0, tint, VegetationHash.unit(h, PART_COLOUR), 0.0)
	var size := Vector3.ONE
	var lift := 0.0
	var yaw := 0.0
	var p := Vector2.ZERO
	if kind == Kind.STONE or kind == Kind.HEDGE:
		var line := vertices.slice(first, first + int(head.y))
		var step := bounds[piece].w
		var at := ScatterPolyline.point_at(line, (slot + 0.5) * step)
		p = Vector2(at.x, at.y)
		yaw = atan2(-at.w, at.z)
		if kind == Kind.STONE:
			if is_aisle(piece, slot):
				return {}
			if VegetationHash.unit(h, PART_STANDS) >= rules.grave_share or not _grave_ground(p):
				return {}
			custom.r = 1.0 if VegetationHash.unit(h, PART_MODEL) < rules.grave_cross_share else 0.0
			size = Vector3(
				lerpf(0.85, 1.1, VegetationHash.unit(h, PART_WIDE)),
				lerpf(0.75, 1.2, VegetationHash.unit(h, PART_TALL)),
				1.0
			)
		else:
			size = Vector3(step * _mpu, rules.hedge_size_m.y, rules.hedge_size_m.x)
	elif kind == Kind.FLOWER:
		var bed := vertices[first]
		var planter := bed.w > 0.5
		var room := rules.bed_size_m * 0.86
		if planter:
			room = Vector2(rules.planter_size_m.x, rules.planter_size_m.y) * 0.8
			lift = rules.planter_size_m.z
		var u := (VegetationHash.unit(h, PART_ALONG) - 0.5) * room.x / _mpu
		var v := (VegetationHash.unit(h, PART_ACROSS) - 0.5) * room.y / _mpu
		p = Vector2(
			bed.x + u * cos(bed.z) + v * sin(bed.z), bed.y - u * sin(bed.z) + v * cos(bed.z)
		)
		yaw = VegetationHash.unit(h, PART_MODEL) * TAU
		var bed_hash := VegetationHash.cell_hash(seed_value, Vector2i(-1, piece), ITEM_SALT)
		var row := floori(VegetationHash.unit(h, PART_ACROSS) * 2.0)
		custom.r = 2.0 + (int(VegetationHash.unit(bed_hash, PART_MODEL) * 3.0) + row) % 3
		var tall := lerpf(
			rules.flower_height_m.x, rules.flower_height_m.y, VegetationHash.unit(h, PART_TALL)
		)
		size = Vector3(tall * 1.2, tall, tall * 1.2)
	else:
		var at := vertices[first + slot]
		p = Vector2(at.x, at.y)
		yaw = at.z
		custom.r = at.w
	return {
		"kind": kind,
		"position": p * _mpu,
		"yaw": yaw,
		"custom": custom,
		"size": size,
		"lift": lift,
	}


## Whether a spot of a row of graves is left free for the aisle.
func is_aisle(piece: int, slot: int) -> bool:
	var start := int(vertices[int(pieces[piece].x)].w)
	return (start + slot) % (rules.grave_block + rules.grave_aisle) >= rules.grave_block


## A grave keeps off paths and paving.
func _grave_ground(p: Vector2) -> bool:
	var at := green.cell_of(p)
	if at < 0:
		return true
	return _soft(at) and green.keep(at) < TownGreenRules.Keep.PLANTS


# --- the plan ---


func _add_line(kind: Kind, line: PackedVector2Array, step_m: float, slots: int) -> void:
	var units := PackedVector2Array()
	for p in line:
		units.append(p / _mpu)
	var first := vertices.size()
	vertices.append_array(ScatterPolyline.packed(units))
	pieces.append(Vector4(first, units.size(), kind, slots))
	bounds.append(_bounds_of(units, step_m / _mpu))


func _bounds_of(points: PackedVector2Array, step: float) -> Vector4:
	var box := Rect2(points[0], Vector2.ZERO)
	for p in points:
		box = box.expand(p)
	return Vector4(
		box.get_center().x, box.get_center().y, box.size.length() * 0.5 + 6.0 / _mpu, step
	)


## Points in pieces of neighbours (a lookup cell of 256 m), so far ones are skipped whole.
func _add_points(kind: Kind, points: Array) -> void:
	var cells := {}
	for point: Array in points:
		var key := Vector2i(((point[0] as Vector2) / TownParking.CELL_M).floor())
		if not cells.has(key):
			cells[key] = []
		(cells[key] as Array).append(point)
	for key: Vector2i in cells:
		var list: Array = cells[key]
		for from in range(0, list.size(), PIECE_SLOTS):
			var part := list.slice(from, from + PIECE_SLOTS)
			var units := PackedVector2Array()
			var first := vertices.size()
			for point: Array in part:
				var p: Vector2 = point[0] / _mpu
				units.append(p)
				vertices.append(Vector4(p.x, p.y, point[1], point[2] if point.size() > 2 else 0))
			pieces.append(Vector4(first, part.size(), kind, part.size()))
			bounds.append(_bounds_of(units, 0.0))


func _add_hedge(line: PackedVector2Array) -> void:
	var along := ScatterPolyline.cumulative(line)
	var length := along[along.size() - 1]
	var slots := clampi(roundi(length / TownStreetGreen.STEP_M), 1, PIECE_SLOTS)
	_add_line(Kind.HEDGE, line, length / slots, slots)


func _add_flowers(bed: Array) -> void:
	var planter: bool = bed[2] == Prop.PLANTER
	var size := rules.planter_size_m
	var room := size.x * size.y if planter else rules.bed_size_m.x * rules.bed_size_m.y
	var left := roundi(room * rules.flower_per_m2)
	while left > 0:
		var p: Vector2 = bed[0] / _mpu
		pieces.append(Vector4(vertices.size(), 1, Kind.FLOWER, mini(left, PIECE_SLOTS)))
		vertices.append(Vector4(p.x, p.y, bed[1], 1.0 if planter else 0.0))
		bounds.append(_bounds_of(PackedVector2Array([p]), 0.0))
		left -= PIECE_SLOTS


## The rings of `area` in the frame of its long axis: [axis u, rings].
static func _framed(area: TownArea) -> Array:
	var u := TownParking.long_axis(area.rings[0])
	var turned: Array[PackedVector2Array] = []
	for ring in area.rings:
		var out := PackedVector2Array()
		for p in ring:
			out.append(Vector2(p.dot(u), u.cross(p)))
		turned.append(out)
	return [u, turned]


static func _back(u: Vector2, p: Vector2) -> Vector2:
	return u * p.x + Vector2(-u.y, u.x) * p.y


static func _box(ring: PackedVector2Array) -> Rect2:
	var box := Rect2(ring[0], Vector2.ZERO)
	for p in ring:
		box = box.expand(p)
	return box


## Rows along the long axis. The spots of all rows lie on one lattice, so rows and aisles line up.
func _add_graves(area: TownArea) -> void:
	var frame := _framed(area)
	var u: Vector2 = frame[0]
	var rings: Array[PackedVector2Array] = frame[1]
	var box := _box(rings[0])
	var step := rules.grave_step_m
	var edge := rules.grave_edge_m
	var lap := rules.grave_block + rules.grave_aisle
	var y := box.position.y + edge
	while y <= box.end.y - edge:
		# Inside at the row and an edge width to both sides of it.
		var free := _spans(rings, y - edge)
		free = _overlap(free, _spans(rings, y))
		free = _overlap(free, _spans(rings, y + edge))
		for span in free:
			var from := ceili((span.x + edge - box.position.x) / step)
			var to := floori((span.y - edge - box.position.x) / step)
			while from < to:
				var end := mini(to, from + PIECE_SLOTS)
				var a := Vector2(box.position.x + from * step, y)
				var b := Vector2(box.position.x + end * step, y)
				var first := vertices.size()
				var line := PackedVector2Array([_back(u, a), _back(u, b)])
				_add_line(Kind.STONE, line, step, end - from)
				# Where the piece starts in the lap of graves and aisle.
				vertices[first].w = from % lap
				from = end
		y += rules.grave_row_m


## The stretches of the horizontal at `y` inside `rings`.
static func _spans(rings: Array[PackedVector2Array], y: float) -> Array[Vector2]:
	var cuts := TownGreenMap.crossings(rings, y)
	var out: Array[Vector2] = []
	for k in range(0, cuts.size() - 1, 2):
		out.append(Vector2(cuts[k], cuts[k + 1]))
	return out


static func _overlap(a: Array[Vector2], b: Array[Vector2]) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for s in a:
		for t in b:
			var both := Vector2(maxf(s.x, t.x), minf(s.y, t.y))
			if both.y > both.x:
				out.append(both)
	return out


## Whether the rectangle `rect` lies in the rings (their frame): inside at its corners, no edge of a
## ring across it.
static func _holds(rings: Array[PackedVector2Array], rect: Rect2) -> bool:
	if not TownParking._inside(rings, rect.get_center()):
		return false
	var corners := PackedVector2Array(
		[
			rect.position,
			Vector2(rect.end.x, rect.position.y),
			rect.end,
			Vector2(rect.position.x, rect.end.y)
		]
	)
	for ring in rings:
		for k in ring.size():
			var a := ring[k]
			var b := ring[(k + 1) % ring.size()]
			if rect.has_point(a):
				return false
			for c in 4:
				if (
					Geometry2D.segment_intersects_segment(a, b, corners[c], corners[(c + 1) % 4])
					!= null
				):
					return false
	return true


## Plots in pairs of rows, back to back, a lane between the pairs; the shed at the back, two fruit
## trees across the middle.
func _add_plots(area: TownArea) -> void:
	var frame := _framed(area)
	var u: Vector2 = frame[0]
	var rings: Array[PackedVector2Array] = frame[1]
	var box := _box(rings[0])
	var size := rules.plot_m
	var row := 0
	var y := box.position.y + 1.0
	while y + size.y <= box.end.y:
		# The first row of a pair has its back (the shed) at the far side, the second at the near.
		var back := 1.0 if row % 2 == 0 else -1.0
		var trees := PackedVector2Array()
		for n in floori(box.size.x / size.x):
			var plot := Rect2(Vector2(box.position.x + n * size.x, y), size)
			var mid := plot.get_center()
			var holds := _holds(rings, plot.grow(-0.1)) and _open(_back(u, mid))
			if holds:
				var ring := PackedVector2Array()
				for c: Vector2 in [Vector2.ZERO, Vector2(1, 0), Vector2.ONE, Vector2(0, 1)]:
					ring.append(_back(u, plot.position + size * c))
				plots.append(ring)
				_add_shed(u, plot, back, plots.size())
				if trees.is_empty():
					trees.append(_back(u, Vector2(plot.position.x, mid.y - back * 2.0)))
				trees.append(_back(u, Vector2(plot.end.x, mid.y - back * 2.0)))
			if not holds or n == floori(box.size.x / size.x) - 1:
				if trees.size() > 1:
					_add_orchard(trees)
				trees = PackedVector2Array()
		row += 1
		y += size.y + (rules.plot_lane_m if row % 2 == 0 else 0.0)


## The stretches of the row `line` where trees may stand.
func _add_orchard(line: PackedVector2Array) -> void:
	var length := line[0].distance_to(line[line.size() - 1])
	var count := ceili(length)
	var from := -1
	for n in count + 2:
		var free := (
			n <= count and _tree_ground(line[0].lerp(line[line.size() - 1], n / float(count)))
		)
		if free and from < 0:
			from = n
		elif not free and from >= 0:
			if n - 1 - from >= TreeLines.MIN_RUN_M:
				var run := PackedVector2Array()
				for k: int in [from, n - 1]:
					run.append(line[0].lerp(line[line.size() - 1], k / float(count)))
				orchards.append(run)
			from = -1


func _tree_ground(p: Vector2) -> bool:
	var at := green.cell_of(p / _mpu)
	return at < 0 or (green.keep(at) < TownGreenRules.Keep.TREES and _soft(at))


func _soft(at: int) -> bool:
	var ground := green.ground_class(at)
	return ground == 0 or (ground >= TownGreenRules.SOFT_FIRST and ground < 8)


func _add_shed(u: Vector2, plot: Rect2, back: float, n: int) -> void:
	var h := VegetationHash.cell_hash(seed_value, Vector2i(n, sheds.size()), PLAN_SALT)
	var x := plot.position.x + lerpf(3.0, plot.size.x - 3.0, VegetationHash.unit(h, 0))
	var y := plot.get_center().y + back * (plot.size.y * 0.5 - 2.6)
	var p := _back(u, Vector2(x, y))
	if not _open(p):
		return
	# The door looks to the lane.
	var yaw := atan2(-u.y, u.x) + (PI if back < 0.0 else 0.0)
	sheds.append([p, yaw + (VegetationHash.unit(h, 1) - 0.5) * 0.12])


## No building within 3 m and no paving on the cell.
func _open(p: Vector2, houses_m := 3.0) -> bool:
	var at := green.cell_of(p / _mpu)
	if at >= 0 and green.keep(at) >= TownGreenRules.Keep.PLANTS:
		return false
	return _footprints == null or _footprints.signed_distance(p, houses_m) >= houses_m


## One group of pieces round a point well inside the polygon.
func _add_playground(area: TownArea) -> void:
	if TownParking.area_m2(area) < rules.playground_min_m2:
		return
	var found: Array[Vector2] = []
	var gap := rules.playground_gap_m
	var wanted := (
		rules.playground_pieces.x
		+ area.id % (rules.playground_pieces.y - rules.playground_pieces.x + 1)
	)
	var box := area.bounds()
	for round_of in 3:
		found.clear()
		for n in TRIES * 2:
			var h := VegetationHash.cell_hash(
				seed_value ^ (area.id & 0xFFFF), Vector2i(n, round_of), PLAN_SALT
			)
			var p := (
				box.position
				+ box.size * Vector2(VegetationHash.unit(h, 0), VegetationHash.unit(h, 1))
			)
			var clear := _inset(area, p) >= rules.playground_edge_m and _open(p)
			for other in found:
				var d := other.distance_to(p)
				clear = clear and d >= gap and d <= gap * 4.0
			if clear:
				found.append(p)
				if found.size() == wanted:
					break
		if found.size() >= rules.playground_pieces.x:
			break
		gap *= 0.8
	if found.size() < rules.playground_pieces.x:
		return
	var frame := TownParking.long_axis(area.rings[0])
	for n in found.size():
		var yaw := atan2(-frame.y, frame.x) + (n % 2) * PI * 0.5
		props.append([found[n], yaw, (area.id + n) % PLAY_MODELS])


## Distance of `p` from the outline of `area`, negative outside.
static func _inset(area: TownArea, p: Vector2) -> float:
	var nearest := INF
	for ring in area.rings:
		for k in ring.size():
			var at := Geometry2D.get_closest_point_to_segment(
				p, ring[k], ring[(k + 1) % ring.size()]
			)
			nearest = minf(nearest, at.distance_to(p))
	return nearest if TownParking._inside(area.rings, p) else -nearest


func _add_goals(area: TownArea) -> void:
	var corners := TownPitches.field_of(area, rules)
	if corners.is_empty():
		return
	var along := corners[1] - corners[0]
	var big := along.length() >= rules.pitch_big_m
	var model := Prop.GOAL_BIG if big else Prop.GOAL
	var middle := (corners[3] - corners[0]) * 0.5
	var yaw := atan2(-along.y, along.x)
	# The model's net lies on its -X side: behind the goal line at the near end.
	props.append([corners[0] + middle, yaw, model])
	props.append([corners[1] + middle, yaw + PI, model])


## A bed per cell of the fixed 40 m grid and polygon: on soft ground a bed, on paving a planter.
func _add_beds(area: TownArea) -> void:
	var side := rules.bed_cell_m
	var box := area.bounds()
	var first := Vector2i((box.position / side).floor())
	var last := Vector2i((box.end / side).floor())
	var square := rules.places()[area.kind] == TownGreenRules.Place.SQUARE
	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			var cell := Vector2i(x, y)
			var h := VegetationHash.cell_hash(seed_value, cell, PLAN_SALT)
			if VegetationHash.unit(h, 0) >= rules.bed_share:
				continue
			for n in BED_TRIES:
				var p := (
					(
						Vector2(cell)
						+ Vector2(
							lerpf(0.1, 0.9, VegetationHash.unit(h, 1 + 2 * n)),
							lerpf(0.1, 0.9, VegetationHash.unit(h, 2 + 2 * n))
						)
					)
					* side
				)
				var model := _bed_at(area, p, square)
				if model >= 0:
					var frame := TownParking.long_axis(area.rings[0])
					beds.append([p, atan2(-frame.y, frame.x), model])
					break


## Prop.BED, Prop.PLANTER or -1 for a bed at `p`.
func _bed_at(area: TownArea, p: Vector2, square: bool) -> int:
	var reach := rules.bed_size_m.length() * 0.5
	if _inset(area, p) < reach + 0.5 or not _open(p, rules.bed_house_m):
		return -1
	var soft := 0
	var paved := 0
	for d: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		var at := green.cell_of((p + d * reach) / _mpu)
		if at < 0 or green.keep(at) >= TownGreenRules.Keep.PLANTS:
			return -1
		var ground := green.ground_class(at)
		if ground == TownGroundRules.Ground.LAWN:
			soft += 1
		elif ground >= TownGroundRules.Ground.SETTS and ground <= TownGroundRules.Ground.ASPHALT:
			paved += 1
	if soft == 5:
		return Prop.BED
	return Prop.PLANTER if square and paved == 5 else -1


# --- the shader's data ---


func vertex_image() -> Image:
	return TreeLines._image(vertices)


## Texel n the piece, texel piece_count() + n its bounds.
func piece_image() -> Image:
	var both := pieces.duplicate()
	both.append_array(bounds)
	return TreeLines._image(both)
