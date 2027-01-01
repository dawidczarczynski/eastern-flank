class_name SceneCarPlan
extends RefCounted
## Where the parked cars of the battle look stand (TASK-317f): in the bays of the car parks
## (TownParking), in the bays beside the streets (TownPavingLook) and in short rows on the hard
## ground of the yards. Never on a carriageway, a sidewalk, a lawn or a path, in a house, a tree or
## a thing of the street furniture. Pure and deterministic: what stands in a place follows from the
## place alone, so any tiling gives the same cars. Metres; any thread. The map's paving is CPU data
## (bays are cut where lanes, houses and rails are), so this is a plan per tile, not a hash in a
## shader.

const SALT_PARK := 3170
const SALT_BAY := 3171
const SALT_YARD := 3172
const SALT_CAR := 3173
const GROUND := TownGroundRules.Ground
const LANE := TownPavingLook.Lane
const HARD: Array[int] = [GROUND.ASPHALT, GROUND.GRAVEL]
## Rows of the yards remembered at most (the cells of neighbour tiles overlap).
const ROWS_MAX := 20000
## Directions tried for the run of a narrow lane, and ground cells looked at to each side.
const LANE_WAYS := 8
const LANE_STEPS := 5
## Cells a row reaches from its own at most: half a row, a shift and half a car.
const SPREAD := 2
## A car of any type and stray reaches so far to both ends of its place (metres).
const SURE_M := 1.5


class Car:
	extends RefCounted
	var at := Vector2.ZERO
	## Unit vector of its nose.
	var ahead := Vector2.RIGHT
	var type := 0
	var colour := 0
	var seed := 0.0
	## Stands in a yard, not in a bay.
	var in_yard := false


## The fences of the towns (null: none): cars keep off them; they also know the street furniture.
var fences: TownFences

var _paving: TownPaving
var _life: SceneLife
var _seed := 0
var _footprints: BuildingFootprints
## Null in tests: nothing but the paving is kept clear of.
var _town: TownFurniture
var _planner: RoadFurniturePlanner
## Vector2i yard cell -> Array[Car] of its row (its cars before rows give way to each other).
var _rows := {}
var _mutex := Mutex.new()


func _init(
	paving: TownPaving,
	life: SceneLife,
	seed_value: int,
	town: TownFurniture = null,
	planner: RoadFurniturePlanner = null
) -> void:
	_paving = paving
	_life = life
	_seed = seed_value & 0xFFFFFFFF
	_footprints = paving.footprints
	_town = town
	_planner = planner


## The cars of `rect` (its far edges belong to the neighbours): bays by the place of the car, yards
## by that of the cell its row belongs to.
func cars_in(rect: Rect2) -> Array[Car]:
	return bay_cars(rect) + yard_cars(rect)


## Those in the bays of car parks and streets.
func bay_cars(rect: Rect2) -> Array[Car]:
	var out: Array[Car] = []
	_car_parks(rect, out)
	_street_bays(rect, out)
	return _without_things(out)


## Those on the hard ground of the yards.
func yard_cars(rect: Rect2) -> Array[Car]:
	var out: Array[Car] = []
	_yards(rect, out)
	return _without_things(out)


func _roll(at: Vector2, salt: int, part := 0) -> float:
	var cell := Vector2i((at * 4.0).round())
	return VegetationHash.unit(VegetationHash.cell_hash(_seed, cell, salt), part)


## A car in the place `spot`, nose along `ahead`; `room` how far it strays (across, along).
func _car(spot: Vector2, ahead: Vector2, room: Vector2, turn_share := 1.0) -> Car:
	var car := Car.new()
	car.type = SceneLife.pick(_life.car_type_weights, _roll(spot, SALT_CAR))
	car.colour = SceneLife.pick(_life.car_colour_weights, _roll(spot, SALT_CAR, 1))
	car.seed = _roll(spot, SALT_CAR, 2)
	var off := Vector2(_roll(spot, SALT_CAR, 3), _roll(spot, SALT_CAR, 4)) * 2.0 - Vector2.ONE
	var turn := (_roll(spot, SALT_CAR, 5) * 2.0 - 1.0) * _life.stray_deg * turn_share
	car.at = spot + ahead.orthogonal() * off.x * room.x + ahead * off.y * room.y
	car.ahead = ahead.rotated(deg_to_rad(turn))
	return car


# --- car parks ---


func _car_parks(rect: Rect2, out: Array[Car]) -> void:
	var bay := _paving.rules.parking_bay_m
	for n in _paving.parking.areas_in(rect):
		for row in _paving.parking.rows(n):
			var length := row.along * row.bays * bay.x
			var box := Rect2(row.start, Vector2.ZERO).expand(row.start + length)
			if not box.grow(bay.y).intersects(rect):
				continue
			# Every row has its own fill: those by the entrance are taken first.
			var fill := lerpf(_life.park_fill.x, _life.park_fill.y, _roll(row.start, SALT_PARK))
			for k in row.bays:
				var spot := row.start + row.along * (k + 0.5) * bay.x
				if not rect.has_point(spot) or _roll(spot, SALT_PARK, 1) >= fill:
					continue
				var nose := row.heads if _roll(spot, SALT_PARK, 2) >= _life.nose_out else -row.heads
				# (a long car has less room before and behind it than its bay is deep)
				out.append(_car(spot, nose, Vector2(_life.stray_m.x, _life.stray_m.y * 0.5), 0.8))


# --- bays beside the street ---


func _street_bays(rect: Rect2, out: Array[Car]) -> void:
	var rules := _paving.rules
	for run in _paving.runs_near(rect.grow(rules.bay_length_m + rules.bay_depth_m + 10.0)):
		if _paving.roads().run_classes[run] != rules.bay_class:
			continue
		var look := _paving.look(run)
		if look == null:
			continue
		for i in look.intervals():
			if look.drawn[i] == 0:
				continue
			for side in 2:
				_bays_of(rect, look, i, side, out)


func _bays_of(rect: Rect2, look: TownPavingLook, i: int, side: int, out: Array[Car]) -> void:
	var rules := _paving.rules
	var a := look.points[i]
	var b := look.points[i + 1]
	var from := look.along[i]
	var to := look.along[i + 1]
	if to - from < 0.01:
		return
	var ahead := (b - a).normalized()
	var beside := Vector2(-ahead.y, ahead.x) * (1.0 if side == 1 else -1.0)
	var size := rules.bay_length_m
	for k in range(floori(from / size), ceili(to / size)):
		var middle := (k + 0.5) * size
		# The interval that holds the middle has the car; a bay runs on into the next one.
		if middle < from or middle >= to:
			continue
		if not _is_bay(look, k * size + 0.4, side) or not _is_bay(look, (k + 1) * size - 0.4, side):
			continue
		var edge := look.half_at(i, middle)
		var spot := (
			a.lerp(b, (middle - from) / (to - from)) + beside * (edge + rules.bay_depth_m * 0.5)
		)
		if not rect.has_point(spot) or _roll(spot, SALT_BAY) >= _life.street_fill:
			continue
		# Parked with the traffic, now and then against it.
		var nose := (
			ahead
			if (side == 1) == (_roll(spot, SALT_BAY, 1) < _life.street_with_traffic)
			else -ahead
		)
		out.append(_car(spot, nose, Vector2(_life.stray_m.x, _life.stray_m.y), 0.6))


## Whether the bays beside the street are full depth `at` metres along.
func _is_bay(look: TownPavingLook, at: float, side: int) -> bool:
	if at < 0.0 or at > look.along[look.along.size() - 1]:
		return false
	var i := look.interval_at(at)
	var depth := look.side_at(i, at, side)[LANE.BAY]
	return look.drawn[i] != 0 and depth >= _paving.rules.bay_depth_m - 0.05


# --- yards ---


## The rows of the cells whose middle lies in `rect`: a car may stand a little outside it.
func _yards(rect: Rect2, out: Array[Car]) -> void:
	var side := _life.yard_cell_m
	var first := Vector2i((rect.position / side - Vector2(0.5, 0.5)).ceil())
	var end := Vector2i((rect.end / side - Vector2(0.5, 0.5)).ceil())
	# Cell -> its row, with the cells round about: rows give way to each other.
	var rows := {}
	var wanted: Array[Vector2i] = []
	for x in range(first.x - SPREAD, end.x + SPREAD):
		for y in range(first.y - SPREAD, end.y + SPREAD):
			var cell := Vector2i(x, y)
			if not _may_hold(cell):
				continue
			var known: Variant = _known_row(cell)
			if known == null:
				wanted.append(cell)
			elif not (known as Array).is_empty():
				rows[cell] = known
	var own := Rect2i(first, end - first)
	var is_own := func(cell: Vector2i) -> bool: return own.has_point(cell)
	if not rows.keys().any(is_own) and not wanted.any(is_own):
		return
	if not wanted.is_empty():
		var box := Rect2(_centre(wanted[0]), Vector2.ZERO)
		for cell in wanted:
			box = box.expand(_centre(cell))
		var roads := SceneCarRoads.new(_paving, box.grow(_life.yard_road_m))
		for cell in wanted:
			var row := _row_in_yard(_centre(cell), roads)
			_keep_row(cell, row)
			if not row.is_empty():
				rows[cell] = row
	for cell: Vector2i in rows:
		if not own.has_point(cell):
			continue
		for car: Car in rows[cell]:
			if not _gives_way(car, cell, rows):
				out.append(car)


func _known_row(cell: Vector2i) -> Variant:
	_mutex.lock()
	var found: Variant = _rows.get(cell)
	_mutex.unlock()
	return found


func _keep_row(cell: Vector2i, row: Array[Car]) -> void:
	_mutex.lock()
	if _rows.size() >= ROWS_MAX:
		_rows.clear()
	_rows[cell] = row
	_mutex.unlock()


func _centre(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * _life.yard_cell_m


## Whether the roll and the ground let `cell` hold a row (cheap: no roads, no houses).
func _may_hold(cell: Vector2i) -> bool:
	var centre := _centre(cell)
	return (
		_paving.ground.ground_at(centre) in HARD
		and _paving.ground.zone_at(centre) in _life.yard_zones
		and _roll(centre, SALT_YARD) < _life.yard_fill
	)


## Whether `car` of the row in `cell` stands in the way of a neighbour cell that comes first.
func _gives_way(car: Car, cell: Vector2i, rows: Dictionary) -> bool:
	for x in range(-SPREAD, SPREAD + 1):
		for y in range(-SPREAD, SPREAD + 1):
			var other := cell + Vector2i(x, y)
			if other >= cell or not rows.has(other):
				continue
			for one: Car in rows[other]:
				if one.at.distance_to(car.at) > _life.yard_near_m:
					continue
				for p in outline(car, _life.yard_margin_m):
					if distance_to(one, p) < _life.yard_margin_m:
						return true
	return false


## A short row of cars about `centre`: noses to the nearest wall, else across the nearest road. The
## hard ground of a yard is a patch of any shape, so the row takes the place near `centre` (of
## SceneLife.yard_shifts_m) and the direction where most of its cars fit; two in three of them are
## good enough, and another direction is only tried where at most one fits. On a narrow lane they
## stand one behind the other.
func _row_in_yard(centre: Vector2, roads: SceneCarRoads) -> Array[Car]:
	var best: Array[Car] = []
	var faces := _facing(centre, roads)
	# (the hard ground of the map runs on under the streets: most cells end here)
	if faces == Vector2.ZERO or roads.meets(centre, 1.0, PackedVector2Array([centre])):
		return best
	var least := _life.yard_row.x
	var count := least + floori(_roll(centre, SALT_YARD, 1) * (_life.yard_row.y - least + 1))
	for way in 3:
		var ahead := faces
		var along := faces.orthogonal() * _life.yard_step_m
		if way == 1:
			ahead = faces.orthogonal()
			along = faces * _life.yard_step_m
		elif way == 2:
			ahead = _along_ground(centre)
			along = ahead * _life.yard_lane_step_m
		for shift in _life.yard_shifts_m:
			var middle := centre + ahead * shift.x + ahead.orthogonal() * shift.y
			var row := _row_at(middle, ahead, along, count, roads, best.size())
			if row.size() > best.size():
				best = row
			if best.size() * 3 >= count * 2:
				return best
		if best.size() > 1:
			return best
	return best


## The way the hard ground about `centre` runs on the furthest: a car on a narrow lane between two
## lawns stands along it.
func _along_ground(centre: Vector2) -> Vector2:
	var best := Vector2.RIGHT
	var most := -1
	for k in LANE_WAYS:
		var way := Vector2.from_angle(PI * k / LANE_WAYS)
		var hard := 0
		for step in LANE_STEPS:
			for side: float in [-1.0, 1.0]:
				var p := centre + way * side * (step + 1) * TownData.CELL_M
				hard += int(_paving.ground.ground_at(p) in HARD)
		if hard > most:
			most = hard
			best = way
	return best


## The cars of a row that fit, `along` from one to the next; none when it cannot have more than
## `beaten` of them (the ground alone tells for most places a row tries).
func _row_at(
	middle: Vector2, faces: Vector2, along: Vector2, count: int, roads: SceneCarRoads, beaten: int
) -> Array[Car]:
	var out: Array[Car] = []
	var spots := PackedVector2Array()
	for k in count:
		var spot := middle + along * (k - (count - 1) * 0.5)
		if _all_hard(spot, faces):
			spots.append(spot)
	for k in spots.size():
		if out.size() + spots.size() - k <= beaten:
			break
		var spot := spots[k]
		var nose := faces if _roll(spot, SALT_YARD, 2) >= _life.nose_out else -faces
		var car := _car(spot, nose, _life.stray_m)
		car.in_yard = true
		if _yard_takes(car, roads):
			out.append(car)
	return out


## Whether a car on `spot` along `ahead` may stand on hard ground only: its middle and its ends.
func _all_hard(spot: Vector2, ahead: Vector2) -> bool:
	for step: float in [0.0, 1.0, -1.0]:
		if not _paving.ground.ground_at(spot + ahead * step * SURE_M) in HARD:
			return false
	return true


## Direction of the nearest wall within reach, else of the nearest road; zero where no road comes
## near (nobody could have driven there).
func _facing(p: Vector2, roads: SceneCarRoads) -> Vector2:
	var road := roads.nearest_road(p, _life.yard_road_m)
	if road == Vector2.INF:
		return Vector2.ZERO
	var wall := Vector2.INF
	var room := _life.yard_face_wall_m
	if _footprints != null:
		for i in _footprints.in_rect(Rect2(p, Vector2.ZERO).grow(room), 0.0):
			if _footprints.is_point(i):
				continue
			for ring in _footprints.rings(i):
				var closed := ring.duplicate()
				closed.append(ring[0])
				var near := _nearest_on(closed, p)
				if near.distance_to(p) < room:
					room = near.distance_to(p)
					wall = near
	var to := (wall if wall != Vector2.INF else road) - p
	return to.normalized() if to.length() > 0.1 else Vector2.ZERO


static func _nearest_on(line: PackedVector2Array, p: Vector2) -> Vector2:
	var best := Vector2.INF
	for k in range(1, line.size()):
		var near := Geometry2D.get_closest_point_to_segment(p, line[k - 1], line[k])
		if near.distance_squared_to(p) < best.distance_squared_to(p):
			best = near
	return best


## Whether the ground of a yard takes `car`: hard ground under all of it, off walls, roads,
## sidewalks, railways and car parks. The cheap questions come first.
func _yard_takes(car: Car, roads: SceneCarRoads) -> bool:
	var margin := _life.yard_margin_m
	var points := outline(car, margin)
	for p in points:
		if not _paving.ground.ground_at(p) in HARD:
			return false
	var radius := points[0].distance_to(car.at)
	if roads.meets(car.at, radius, points) or _near_wall(car.at, radius, points):
		return false
	var in_park := not _paving.parking.areas_in(Rect2(car.at, Vector2.ZERO).grow(radius)).is_empty()
	for p in points:
		if in_park and _paving.in_car_park(p):
			return false
	# The four corners.
	for k in range(0, 8, 2):
		if _paving.water.is_valid() and _paving.water.call(points[k]):
			return false
	return true


func _near_wall(at: Vector2, radius: float, points: PackedVector2Array) -> bool:
	if _footprints == null:
		return false
	var room := _life.yard_wall_m - _life.yard_margin_m
	if _footprints.signed_distance(at, radius + room + 1.0) >= radius + room:
		return false
	for p in points:
		if _footprints.signed_distance(p, room + 1.0) < room:
			return true
	return false


## Eight points round `car`, `margin` outside its body, then its middle.
func outline(car: Car, margin: float) -> PackedVector2Array:
	var half := Vector2(
		_life.shape(car.type, SceneCarModels.Shape.LENGTH),
		_life.shape(car.type, SceneCarModels.Shape.WIDTH)
	)
	half = half * 0.5 + Vector2(margin, margin)
	var along := car.ahead * half.x
	var across := car.ahead.orthogonal() * half.y
	return PackedVector2Array(
		[
			car.at + along + across,
			car.at + along,
			car.at + along - across,
			car.at - across,
			car.at - along - across,
			car.at - along,
			car.at - along + across,
			car.at + across,
			car.at
		]
	)


# --- things that stand there already ---


## `cars` without those a street tree, a town place, a fence, a pole or a thing of the street
## furniture stands in. Furniture, fences and poles keep off car parks and bays themselves
## (TownFurnitureSpace, TownFenceSpace.solid_room), so only the cars of the
## yards ask for them: planning them for a whole tile takes up to seconds.
func _without_things(cars: Array[Car]) -> Array[Car]:
	if _town == null or cars.is_empty():
		return cars
	_town.ready_points()
	var out: Array[Car] = []
	for car in cars:
		if _meets_point(car) or (car.in_yard and _meets_yard(car)):
			continue
		out.append(car)
	return out


## (No poles: power lines run in villages and the outskirts, whose yards hold no cars.)
func _meets_yard(car: Car) -> bool:
	return (
		_meets_line(car)
		or _meets_item(car, _furniture_near(car.at))
		or (fences != null and _meets_item(car, _transformers_near(car.at)))
	)


func _transformers_near(at: Vector2) -> Array[Dictionary]:
	return fences.transformers_in(Rect2(at, Vector2.ZERO).grow(6.0))


func _furniture_near(at: Vector2) -> Array[Dictionary]:
	if fences != null:
		return fences.furniture_near(at, 4.0)
	if _planner != null:
		return _town.standing(_planner, Rect2(at, Vector2.ZERO).grow(6.0))
	return []


## Metres from `p` to the body of `car` (0 inside).
func distance_to(car: Car, p: Vector2) -> float:
	var from := p - car.at
	var half := Vector2(
		_life.shape(car.type, SceneCarModels.Shape.LENGTH),
		_life.shape(car.type, SceneCarModels.Shape.WIDTH)
	)
	var local := Vector2(from.dot(car.ahead), from.dot(car.ahead.orthogonal())).abs() - half * 0.5
	return local.max(Vector2.ZERO).length()


func _meets_point(car: Car) -> bool:
	var size := TownFurniture.POINT_CELL_M
	var first := Vector2i(((car.at - Vector2(4, 4)) / size).floor())
	var last := Vector2i(((car.at + Vector2(4, 4)) / size).floor())
	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			for points: Dictionary in [_town.trees, _town.places]:
				for p: Vector2 in points.get(Vector2i(x, y), PackedVector2Array()):
					if distance_to(car, p) < _life.trunk_m:
						return true
	return false


func _meets_line(car: Car) -> bool:
	if fences == null:
		return false
	for line in fences.lines_in(Rect2(car.at, Vector2.ZERO).grow(4.0)):
		if line.distance(car.at, 4.0) >= 4.0:
			continue
		for p in outline(car, 0.0):
			if line.distance(p, 1.0) < _life.yard_thing_m * 0.5:
				return true
	return false


func _meets_item(car: Car, items: Array[Dictionary]) -> bool:
	for item in items:
		if (item["position"] as Vector2).distance_to(car.at) > 8.0:
			continue
		for p in outline(car, 0.0):
			if TownFurniture.distance_to(item, p) < _life.yard_thing_m * 0.5:
				return true
		if distance_to(car, item["position"]) < _life.yard_thing_m * 0.5:
			return true
	return false
