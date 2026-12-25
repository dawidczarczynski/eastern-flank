class_name TownParking
extends RefCounted
## The markings of the car parks and squares of the towns (TASK-274b): rows of bays along the long
## axis of a car park with lanes between them, and a kerb line along the outline. Rows keep clear of
## buildings, roads, railway beds and water. Owned by TownPaving; RoadRibbonChunks draws the pieces
## whose middle lies in its cell into MeshArrays.base (under every road and sidewalk).
## Pure geometry in metres, no randomness; an area is planned once, when a cell first needs it.

## Side of a lookup cell and the longest drawn piece (the ribbon is draped at its vertices).
const CELL_M := 256.0
const PIECE_M := 5.0
## Bays in a row at least; steps in which the rows are moved to make room for the mapped lanes.
const MIN_BAYS := 2
const SHIFT_M := 1.0
const PAINT := TownPavingLook.Paint
const EPS := 0.001


## A row of bays: from `start` along `along` for `bays` bays; `heads` points from its middle line to
## the closed end of the bays.
class Row:
	extends RefCounted
	var start := Vector2.ZERO
	var along := Vector2.RIGHT
	var heads := Vector2.DOWN
	var bays := 0


## What blocks bays in the frame of one car park: per obstacle its corners (u, v) and thickness.
class Blocks:
	extends RefCounted
	var shapes: Array[PackedVector2Array] = []
	var pads := PackedFloat32Array()


var _rules: TownPavingRules
var _footprints: BuildingFootprints
## TownPaving.water and .road_legs (no reference to the owner: a Callable keeps none).
var _water := Callable()
var _road_legs := Callable()
var _areas: Array[TownArea] = []
var _bays := PackedByteArray()
## Lookup cell -> PackedInt32Array of areas.
var _cells := {}
## Area -> Array[Row].
var _rows := {}
var _mutex := Mutex.new()


func _init(paving: TownPaving) -> void:
	var rules := paving.rules
	_rules = rules
	_footprints = paving.footprints
	_water = paving.water
	_road_legs = paving.road_legs
	var parking := TownPavingRules.kinds_of(rules.parking_tags)
	var lined := TownPavingRules.kinds_of(rules.kerb_line_tags)
	for area in paving.ground.areas():
		var with_bays := area.kind in parking
		if not with_bays and not area.kind in lined:
			continue
		if with_bays and area_m2(area) < rules.parking_min_m2:
			continue
		var n := _areas.size()
		_areas.append(area)
		_bays.append(1 if with_bays else 0)
		var box := area.bounds().grow(1.0)
		var last := Vector2i((box.end / CELL_M).floor())
		var first := Vector2i((box.position / CELL_M).floor())
		for x in range(first.x, last.x + 1):
			for y in range(first.y, last.y + 1):
				var cell := Vector2i(x, y)
				var list: PackedInt32Array = _cells.get(cell, PackedInt32Array())
				list.append(n)
				_cells[cell] = list


## Area of the outer ring without the holes.
static func area_m2(area: TownArea) -> float:
	var total := 0.0
	for r in area.rings.size():
		var ring := area.rings[r]
		var twice := 0.0
		for k in ring.size():
			# (from a corner: a cross product of far coordinates is rounded to whole metres)
			twice += (ring[k] - ring[0]).cross(ring[(k + 1) % ring.size()] - ring[0])
		total += absf(twice) * (0.5 if r == 0 else -0.5)
	return total


## The areas with markings near `rect` (metres), ascending.
func areas_in(rect: Rect2) -> PackedInt32Array:
	var seen := {}
	var first := Vector2i((rect.position / CELL_M).floor())
	var last := Vector2i((rect.end / CELL_M).floor())
	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			for n: int in _cells.get(Vector2i(x, y), PackedInt32Array()):
				seen[n] = true
	var out := PackedInt32Array(seen.keys())
	out.sort()
	return out


## The rows of bays of area `n`; cached, any thread.
func rows(n: int) -> Array[Row]:
	_mutex.lock()
	var found: Variant = _rows.get(n)
	_mutex.unlock()
	if found != null:
		return found
	var made: Array[Row] = []
	if _bays[n] != 0:
		made = _plan(_areas[n])
	_mutex.lock()
	_rows[n] = made
	_mutex.unlock()
	return made


## The rings of area `n` when it is a car park with bays; none for a square.
func bay_rings(n: int) -> Array[PackedVector2Array]:
	var none: Array[PackedVector2Array] = []
	return _areas[n].rings if _bays[n] != 0 else none


## Appends the markings whose pieces have their middle in `rect` (metres; `owns`: Callable(point)
## -> bool).
func append(out: RoadRibbons.MeshArrays, rect: Rect2, owns: Callable, mpu: float) -> void:
	var rules := _rules
	for n in areas_in(rect):
		if not _areas[n].bounds().grow(1.0).intersects(rect, true):
			continue
		for row in rows(n):
			var per := maxi(floori(PIECE_M / rules.parking_bay_m.x), 1)
			var at := 0
			while at < row.bays:
				var to := mini(at + per, row.bays)
				_piece(
					out,
					row.start + row.along * at * rules.parking_bay_m.x,
					row.start + row.along * to * rules.parking_bay_m.x,
					row.heads,
					[at * rules.parking_bay_m.x, rules.parking_bay_m.y * 0.5, PAINT.BAY_LINES],
					owns,
					mpu
				)
				at = to
		for ring in _areas[n].rings:
			for k in ring.size():
				var a := ring[k]
				var b := ring[(k + 1) % ring.size()]
				var length := a.distance_to(b)
				if length < EPS:
					continue
				var along := (b - a) / length
				var parts := maxi(ceili(length / PIECE_M), 1)
				for p in parts:
					_piece(
						out,
						a.lerp(b, float(p) / parts),
						a.lerp(b, float(p + 1) / parts),
						Vector2(-along.y, along.x),
						[length * p / parts, rules.kerb_line_m * 0.5, PAINT.KERB_LINE],
						owns,
						mpu
					)


## One quad along `a` - `b`; `numbers`: metres along at `a`, half width, paint and, for a KERB_LINE,
## 1 when it is white paint (the lines of a pitch).
static func _piece(
	out: RoadRibbons.MeshArrays,
	a: Vector2,
	b: Vector2,
	side: Vector2,
	numbers: Array,
	owns: Callable,
	mpu: float
) -> void:
	if not owns.call((a + b) * 0.5):
		return
	var half: float = numbers[1]
	var bits := TownPavingLook.CLEAN | (int(numbers[2]) << TownPavingLook.PAINT_SHIFT)
	var white: float = numbers[3] if numbers.size() > 3 else 0.0
	var base := out.points.size()
	for end in 2:
		var centre := b if end == 1 else a
		var at: float = numbers[0] + (a.distance_to(b) if end == 1 else 0.0)
		for s: float in [-1.0, 1.0]:
			out.points.append((centre + side * half * s) / mpu)
			out.uv.append(Vector2(at, half * s))
			out.dirs.append(side * s)
			out.custom0.append_array([side.x * s, side.y * s, 0.0, 1.0])
			out.custom1.append_array([half, white, float(TownPavingLook.EXT_UNIT * bits), 0.0])
			out.lift.append(0.0)
	TownPavingMesh.quad(out.points, out.base, base, base + 1, base + 2, base + 3)


# --- rows ---


func _plan(area: TownArea) -> Array[Row]:
	var frame := long_axis(area.rings[0])
	var u := Vector2(frame.x, frame.y)
	var v := Vector2(-u.y, u.x)
	var rings: Array[PackedVector2Array] = []
	for ring in area.rings:
		var turned := PackedVector2Array()
		for p in ring:
			turned.append(Vector2(p.dot(u), p.dot(v)))
		rings.append(turned)
	var box := Rect2(rings[0][0], Vector2.ZERO)
	for p in rings[0]:
		box = box.expand(p)
	var blocks := _blocks(area.bounds(), u, v)
	var best: Array[Row] = []
	var most := 0
	for layout in _layouts(box.position.y, box.end.y, not blocks.pads.is_empty()):
		var made: Array[Row] = []
		var total := 0
		for band: Vector2 in layout:
			for free in _free(rings, blocks, band.x):
				var width := _rules.parking_bay_m.x
				var bays := floori((free.y - free.x + EPS) / width)
				if bays < MIN_BAYS:
					continue
				var row := Row.new()
				row.bays = bays
				row.along = u
				row.heads = v * band.y
				var from := (free.x + free.y - bays * width) * 0.5
				row.start = u * from + v * (band.x + _rules.parking_bay_m.y * 0.5)
				if _dry(row):
					made.append(row)
					total += bays
		if total > most:
			most = total
			best = made
	return best


## Lists of rows (v of the lower edge, side of the heads) to try between `low` and `high`: rows on
## both sides of lanes that share the spare width; `shifted`: also the narrowest lanes at every
## offset, to fit the lanes that are mapped as roads.
func _layouts(low: float, high: float, shifted: bool) -> Array:
	var deep := _rules.parking_bay_m.y
	var lane := _rules.parking_lane_m
	var module := 2.0 * deep + lane
	var width := high - low
	var count := floori((width + EPS) / module)
	var layouts: Array = []
	if count == 0:
		if width >= deep + lane:
			layouts.append([Vector2(low, -1.0)])
			layouts.append([Vector2(high - deep, 1.0)])
		return layouts
	var spare := width - count * module
	var single := spare >= deep + lane
	if single:
		spare -= deep + lane
	var wide := lane + spare / (count + (1 if single else 0))
	var rows_of: Array[Vector2] = []
	var at := low
	for _n in count:
		rows_of.append(Vector2(at, -1.0))
		rows_of.append(Vector2(at + deep + wide, 1.0))
		at += 2.0 * deep + wide
	if single:
		rows_of.append(Vector2(at, -1.0))
	layouts.append(rows_of)
	if shifted:
		for step in floori(module / SHIFT_M):
			var moved: Array[Vector2] = []
			var from := low + step * SHIFT_M - module
			while from < high:
				if from >= low and from + deep + lane <= high:
					moved.append(Vector2(from, -1.0))
				if from + deep >= low and from + module <= high:
					moved.append(Vector2(from + deep + lane, 1.0))
				from += module
			layouts.append(moved)
	return layouts


## The stretches (u from, u to) of the band `low` .. `low` + bay depth that are inside `rings` and
## off every obstacle.
func _free(rings: Array[PackedVector2Array], blocks: Blocks, low: float) -> Array[Vector2]:
	var high := low + _rules.parking_bay_m.y
	var taken: Array[Vector2] = []
	for ring in rings:
		for k in ring.size():
			_take(taken, ring[k], ring[(k + 1) % ring.size()], low + EPS, high - EPS, 0.0)
	for b in blocks.shapes.size():
		var shape := blocks.shapes[b]
		var pad := blocks.pads[b]
		var span: Array[Vector2] = []
		for k in shape.size():
			_take(span, shape[k], shape[(k + 1) % shape.size()], low, high, pad)
		if span.is_empty():
			continue
		var whole := span[0]
		for part in span:
			whole = Vector2(minf(whole.x, part.x), maxf(whole.y, part.y))
		taken.append(whole)
	taken.sort()
	var out: Array[Vector2] = []
	var middle := (low + high) * 0.5
	for k in taken.size():
		if k > 0:
			taken[k].y = maxf(taken[k].y, taken[k - 1].y)
		if k + 1 >= taken.size() or taken[k + 1].x - taken[k].y < EPS:
			continue
		var at := Vector2((taken[k].y + taken[k + 1].x) * 0.5, middle)
		if _inside(rings, at):
			out.append(Vector2(taken[k].y, taken[k + 1].x))
	return out


## Adds the part of the edge `a` - `b`, `pad` thick, in the open band `low` .. `high` to `taken`.
static func _take(
	taken: Array[Vector2], a: Vector2, b: Vector2, low: float, high: float, pad: float
) -> void:
	var from := low - pad
	var to := high + pad
	if a.y > b.y:
		var swap := a
		a = b
		b = swap
	if b.y <= from or a.y >= to:
		return
	var rise := b.y - a.y
	var x0 := a.x if a.y >= from or rise < EPS else lerpf(a.x, b.x, (from - a.y) / rise)
	var x1 := b.x if b.y <= to or rise < EPS else lerpf(a.x, b.x, (to - a.y) / rise)
	taken.append(Vector2(minf(x0, x1) - pad, maxf(x0, x1) + pad))


static func _inside(rings: Array[PackedVector2Array], p: Vector2) -> bool:
	var inside := false
	for ring in rings:
		if Geometry2D.is_point_in_polygon(p, ring):
			inside = not inside
	return inside


## Footprints, railway beds, and roads with the sidewalks they may have.
func _blocks(box: Rect2, u: Vector2, v: Vector2) -> Blocks:
	var out := Blocks.new()
	var shapes: Array = []
	var footprints := _footprints
	if footprints != null:
		for i in footprints.candidates(box):
			var ring := footprints.rings(i)[0]
			shapes.append([ring, footprints.point_radius_m(i) if ring.size() == 1 else 0.0])
	for road: Array in _road_legs.call(box):
		shapes.append(road)
	for shape: Array in shapes:
		var turned := PackedVector2Array()
		for p: Vector2 in shape[0]:
			turned.append(Vector2(p.dot(u), p.dot(v)))
		out.shapes.append(turned)
		out.pads.append(shape[1])
	return out


## Whether no bay of `row` stands in water.
func _dry(row: Row) -> bool:
	if not _water.is_valid():
		return true
	for k in row.bays + 1:
		var at := row.start + row.along * k * _rules.parking_bay_m.x
		for s: float in [-0.5, 0.5]:
			if _water.call(at + row.heads * _rules.parking_bay_m.y * s):
				return false
	return true


## Direction of the longer side of the smallest rectangle round `ring`.
static func long_axis(ring: PackedVector2Array) -> Vector2:
	var hull := Geometry2D.convex_hull(ring)
	var best := Vector2.RIGHT
	var least := INF
	for k in range(1, hull.size()):
		var u := (hull[k] - hull[k - 1]).normalized()
		if u == Vector2.ZERO:
			continue
		var low := Vector2(INF, INF)
		var high := -low
		for p in hull:
			var at := Vector2(p.dot(u), p.cross(u))
			low = low.min(at)
			high = high.max(at)
		var size := high - low
		if size.x * size.y < least - EPS:
			least = size.x * size.y
			best = u if size.x >= size.y else Vector2(-u.y, u.x)
	return best
