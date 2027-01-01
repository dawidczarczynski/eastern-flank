extends TestCase
## Where the parked cars of the battle look stand (TASK-317f): only in bays and on the hard ground
## of yards, the same in any tiling, clear of roads, lawns, houses, trees and furniture.

const Fixtures := preload("res://tests/fixtures.gd")

const Paving := preload("res://tests/unit/test_town_paving.gd")
const Parking := preload("res://tests/unit/test_town_parking.gd")
const ZONE := TownGroundRules.Zone
const GROUND := TownGroundRules.Ground
const SEED := 11
const ALL := Rect2(0, 0, 512, 512)


func after_each() -> void:
	Paving._alive.clear()
	MapScale.reset()
	VisualScale.reset()


func _life() -> SceneLife:
	return SceneLook.shipped().life.duplicate() as SceneLife


func _park(life: SceneLife, turn := 0.0) -> Array:
	var town := Paving.Town.new().fill(ALL, ZONE.BLOCK_ESTATE)
	town.add_area(1, Parking.CAR_PARK, Parking.ring_of(Rect2(80, 100, 60, 40), turn))
	var paving: TownPaving = Paving.paved(town, [])[0]
	return [SceneCarPlan.new(paving, life, SEED), paving]


func test_a_car_park_is_partly_filled_and_every_car_is_in_a_bay() -> void:
	for turn: float in [0.0, 0.5]:
		var made := _park(_life(), turn)
		var cars: Array[SceneCarPlan.Car] = made[0].cars_in(ALL)
		var bays := 0
		var strips: Array[PackedVector2Array] = []
		for row in (made[1] as TownPaving).parking.rows(0):
			bays += row.bays
			strips.append(Geometry2D.offset_polygon(Parking.corners(row), 0.2)[0])
		assert_true(cars.size() > bays * 0.2 and cars.size() < bays * 0.85, "%d" % cars.size())
		for car in cars:
			for p in (made[0] as SceneCarPlan).outline(car, 0.0):
				var inside := false
				for strip in strips:
					inside = inside or Geometry2D.is_point_in_polygon(p, strip)
				assert_true(inside, "%s outside the bays" % p)


func test_the_cars_differ_and_do_not_touch() -> void:
	var life := _life()
	life.park_fill = Vector2.ONE
	var made := _park(life)
	var plan: SceneCarPlan = made[0]
	var cars := plan.cars_in(ALL)
	var types := {}
	var colours := {}
	var turns := {}
	for car in cars:
		types[car.type] = true
		colours[car.colour] = true
		turns[snappedf(car.ahead.angle(), 0.001)] = true
		for other in cars:
			if other != car and other.at.distance_to(car.at) < 6.0:
				for p in plan.outline(car, 0.0):
					assert_true(
						plan.distance_to(other, p) > 0.0, "%s meets %s" % [car.at, other.at]
					)
	assert_true(types.size() >= 3 and colours.size() >= 5)
	assert_true(turns.size() > cars.size() / 2.0, "no two stand alike")


func test_any_tiling_gives_the_same_cars() -> void:
	var plan: SceneCarPlan = _park(_life())[0]
	var whole := {}
	for car in plan.cars_in(ALL):
		whole[car.at] = car.type
	var parts := {}
	for x in 5:
		for y in 5:
			for car in plan.cars_in(Rect2(x * 103.0, y * 103.0, 103.0, 103.0)):
				assert_false(parts.has(car.at), "twice")
				parts[car.at] = car.type
	assert_eq(parts, whole)


func test_street_bays_hold_cars_beside_the_carriageway() -> void:
	var rules := TownPavingRules.shipped().duplicate() as TownPavingRules
	rules.bay_share = 1.0
	var life := _life()
	life.street_fill = 1.0
	var town := Paving.Town.new().fill(ALL, ZONE.BLOCK_ESTATE)
	var paving: TownPaving = (
		Paving.paved(town, [Paving.street(4, 128.0, 10.0, 400.0)], [], rules)[0]
	)
	var plan := SceneCarPlan.new(paving, life, SEED)
	var cars := plan.cars_in(ALL)
	assert_true(cars.size() >= 8, "%d cars" % cars.size())
	for car in cars:
		assert_true(absf(car.ahead.x) > 0.99, "along the street")
		for p in plan.outline(car, 0.0):
			var off := absf(p.y - 128.0) - paving.half_width(0)
			assert_true(off > 0.0 and off < rules.bay_depth_m + 0.1, "%.2f m off the edge" % off)
	life.street_fill = 0.0
	assert_eq(SceneCarPlan.new(paving, life, SEED).cars_in(ALL).size(), 0)


func test_yard_cars_stand_on_hard_ground_clear_of_walls_and_roads() -> void:
	var life := _life()
	life.yard_fill = 1.0
	var house := Rect2(120, 150, 60, 14)
	var runs := [Paving.street(3, 128.0, 10.0, 400.0)]
	var yard := Paving.Town.new().fill(ALL, ZONE.INNER_CITY, GROUND.ASPHALT)
	var paving: TownPaving = Paving.paved(yard, runs, [house])[0]
	var plan := SceneCarPlan.new(paving, life, SEED)
	var cars := plan.cars_in(Rect2(0, 0, 390, 512))
	assert_true(cars.size() > 20, "%d cars" % cars.size())
	for car in cars:
		assert_true(absf(car.at.y - 128.0) < life.yard_road_m + 8.0, "near a road")
		for p in plan.outline(car, 0.0):
			assert_false(house.grow(1.0).has_point(p), "%s at the wall" % p)
			assert_true(absf(p.y - 128.0) > paving.half_width(0), "%s on the road" % p)
			assert_false(paving.paved_at(p), "%s on the sidewalk" % p)
			for other in cars:
				if other != car and other.at.distance_to(car.at) < 7.0:
					assert_true(plan.distance_to(other, p) > 0.0, "%s in another car" % p)
	var parts := 0
	for x in 3:
		for y in 4:
			parts += plan.cars_in(Rect2(x * 130.0, y * 128.0, 130.0, 128.0)).size()
	assert_eq(parts, cars.size(), "the same in any tiling")
	var lawn := Paving.Town.new().fill(ALL, ZONE.INNER_CITY, GROUND.LAWN)
	var green: TownPaving = Paving.paved(lawn, runs, [house])[0]
	assert_eq(SceneCarPlan.new(green, life, SEED).cars_in(ALL).size(), 0, "none on a lawn")


func test_a_tree_keeps_its_bay_free() -> void:
	var life := _life()
	life.park_fill = Vector2.ONE
	var made := _park(life)
	var paving: TownPaving = made[1]
	var town := TownFurniture.make(
		paving, Paving._alive[-1], null, TownFurnitureRules.load_default()
	)
	var row := paving.parking.rows(0)[0]
	var tree := row.start + row.along * 2.5 * 3.5
	town.avoid(PackedVector2Array([tree]), PackedVector2Array())
	var plan := SceneCarPlan.new(paving, life, SEED, town)
	var free := (made[0] as SceneCarPlan).cars_in(ALL).size()
	var cars := plan.cars_in(ALL)
	assert_true(cars.size() < free and cars.size() >= free - 3)
	for car in cars:
		assert_true(plan.distance_to(car, tree) >= _life().trunk_m)


func test_yard_cars_keep_off_the_rails() -> void:
	var life := _life()
	life.yard_fill = 1.0
	var yard := Paving.Town.new().fill(ALL, ZONE.INNER_CITY, GROUND.ASPHALT)
	var runs := [Paving.street(3, 128.0, 10.0, 400.0)]
	var free: TownPaving = Paving.paved(yard, runs)[0]
	var paving: TownPaving = Paving.paved(yard, runs)[0]
	var rail := PackedVector2Array([Vector2(20, 200), Vector2(380, 214)])
	var half := 2.5
	paving.add_rail(rail, half)
	var on_the_bed := func(plan: SceneCarPlan) -> int:
		var count := 0
		for car in plan.yard_cars(Rect2(0, 0, 400, 400)):
			if SceneCars.gap(car.at, car.ahead, _half(life, car), rail[0], rail[1]) < half:
				count += 1
		return count
	assert_true(on_the_bed.call(SceneCarPlan.new(free, life, SEED)) > 3, "cars there without it")
	var plan := SceneCarPlan.new(paving, life, SEED)
	assert_eq(on_the_bed.call(plan), 0)
	assert_true(plan.yard_cars(Rect2(0, 0, 400, 400)).size() > 20, "and cars elsewhere")


func _half(life: SceneLife, car: SceneCarPlan.Car) -> Vector2:
	return (
		Vector2(
			life.shape(car.type, SceneCarModels.Shape.LENGTH),
			life.shape(car.type, SceneCarModels.Shape.WIDTH)
		)
		* 0.5
	)


## The index of a tile answers as TownPaving and the whole runs do.
func test_the_roads_of_a_tile_answer_as_the_whole_paving() -> void:
	var town := Paving.Town.new().fill(ALL, ZONE.INNER_CITY, GROUND.ASPHALT)
	var runs := [
		Paving.street(3, 128.0, 10.0, 400.0),
		Paving.street(2, 190.0, 40.0, 300.0),
		Paving.street(5, 260.0, 10.0, 200.0),
	]
	var paving: TownPaving = Paving.paved(town, runs)[0]
	var roads := SceneCarRoads.new(paving, Rect2(60, 60, 300, 300))
	var paved := 0
	for n in 900:
		var p := Vector2(70 + (n % 30) * 9.3, 70 + n / 30 * 9.1)
		var wanted := paving.paved_at(p)
		var nearest := INF
		for run in 3:
			var line := paving.course(run)
			for k in range(1, line.size()):
				var near := Geometry2D.get_closest_point_to_segment(p, line[k - 1], line[k])
				nearest = minf(nearest, near.distance_to(p))
				wanted = wanted or near.distance_to(p) < paving.half_width(run)
		assert_eq(roads.meets(p, 0.0, PackedVector2Array([p])), wanted, "%s" % p)
		var found := roads.nearest_road(p, 60.0)
		assert_eq(found == Vector2.INF, nearest >= 60.0, "%s" % p)
		if found != Vector2.INF:
			assert_true(absf(found.distance_to(p) - nearest) < 0.01, "%s" % p)
		paved += int(wanted)
	assert_true(paved > 60 and paved < 600, "%d paved" % paved)


func _built(life: SceneLife, plan: SceneCarPlan) -> SceneCars:
	var cars := SceneCars.new()
	cars.setup(life, plan, func(_x: float, _z: float) -> float: return 0.0)
	_build_all(cars)
	return cars


func _build_all(cars: SceneCars) -> void:
	for in_yard: bool in [false, true]:
		var most := ceili(512.0 / MapScale.metres_per_unit / SceneCars.tile_size(in_yard))
		for x in most:
			for y in most:
				var tile := Vector2i(x, y)
				cars._build(tile, cars.plan_tile(tile, in_yard), in_yard)


func test_every_car_is_in_one_layer() -> void:
	var life := _life()
	life.yard_fill = 1.0
	var yard := Paving.Town.new().fill(ALL, ZONE.INNER_CITY, GROUND.ASPHALT)
	yard.add_area(1, Parking.CAR_PARK, Parking.ring_of(Rect2(80, 160, 60, 40), 0.0))
	var paving: TownPaving = Paving.paved(yard, [Paving.street(3, 128.0, 10.0, 400.0)])[0]
	var plan := SceneCarPlan.new(paving, life, SEED)
	var cars := _built(life, plan)
	assert_true(cars.count(false) > 10 and cars.count(true) > 10)
	assert_eq(cars.count(false) + cars.count(true), plan.cars_in(ALL).size())
	var layers := cars.layers(Rect2(0, 0, 4, 4))
	assert_eq(layers.size(), 2)
	assert_eq(layers[0].reach_m, life.car_reach_m)
	assert_eq(layers[1].reach_m, life.yard_reach_m)
	var fences := TownFenceRules.load_default()
	assert_true(life.yard_reach_m <= fences.wall_range_m, "no fence planned for the cars alone")
	# Each ends at a distance of its own within the last share of its reach.
	var ends := {}
	for car in plan.yard_cars(ALL):
		var end := cars._row(car, Vector2.ZERO)[18] * MapScale.metres_per_unit
		assert_true(end <= life.yard_reach_m * 1.001)
		assert_true(end >= life.yard_reach_m * (1.0 - life.car_thin) * 0.999)
		ends[snappedf(end, 1.0)] = true
	assert_true(ends.size() > 5, "%d ends" % ends.size())
	cars.free()


## Distances of a car's body to a way, against points along the way.
func test_the_gap_between_a_way_and_a_car() -> void:
	var at := Vector2(3.0, 1.0)
	var half := Vector2(2.3, 0.9)
	for turn in 7:
		var ahead := Vector2.from_angle(turn * 0.9)
		for k in 40:
			var from := at + Vector2.from_angle(k * 1.7) * (0.5 + 0.2 * k)
			var to := at + Vector2.from_angle(k * 2.9 + 1.0) * 6.0
			var least := INF
			for i in 201:
				var off := from.lerp(to, i / 200.0) - at
				var local := Vector2(off.dot(ahead), off.dot(ahead.orthogonal())).abs() - half
				least = minf(least, local.max(Vector2.ZERO).length())
			var gap := SceneCars.gap(at, ahead, half, from, to)
			assert_true(absf(gap - least) < 0.06, "%f for %f" % [gap, least])


func test_a_way_clears_the_cars_it_touches_for_good() -> void:
	var life := _life()
	life.park_fill = Vector2.ONE
	var plan: SceneCarPlan = _park(life)[0]
	var cars := _built(life, plan)
	var before := cars.standing()
	assert_eq(before.size(), cars.count(false))
	assert_true(before.size() > 20, "%d cars" % before.size())
	var u := 1.0 / MapScale.metres_per_unit
	var from := before[0]
	var to := before[0].lerp(before[before.size() - 1], 0.4)
	cars.clear_way(from, to, 1.9 * u)
	var left := cars.standing()
	assert_true(left.size() < before.size() and not left.is_empty(), "%d left" % left.size())
	var stand := {}
	for at in left:
		stand[at.snapped(Vector2.ONE * 0.0001)] = true
	for car in plan.cars_in(ALL):
		var gap := SceneCars.gap(car.at * u, car.ahead, _half(life, car) * u, from, to)
		assert_eq(
			stand.has((car.at * u).snapped(Vector2.ONE * 0.0001)), gap > 1.9 * u, "%s" % car.at
		)
	# Tiles that are freed and built again stay cleared.
	_build_all(cars)
	assert_eq(cars.standing(), left)
	cars.free()


func test_a_straight_drive_is_one_way() -> void:
	var cars := SceneCars.new()
	for k in 50:
		cars.clear_way(Vector2(k * 0.02, 1.0), Vector2(k * 0.02 + 0.06, 1.0), 0.02)
	assert_eq(cars._ways.size(), 1)
	assert_true((cars._ways[0][1] as Vector2).is_equal_approx(Vector2(49 * 0.02 + 0.06, 1.0)))
	cars.clear_way(Vector2(1.0, 1.0), Vector2(1.0, 1.4), 0.02)
	assert_eq(cars._ways.size(), 2, "a turn starts another")
	cars.clear_way(Vector2(1.0, 1.4), Vector2(1.0, 0.7), 0.02)
	assert_eq(cars._ways.size(), 3, "so does a way back past its start")
	cars.free()


## The longest vehicle and a squad, at spawn and on a move, end to end.
func test_units_clear_the_cars_under_them_and_on_their_way() -> void:
	MapScale.apply_map_id(&"suwalki_tactical")
	var life := _life()
	life.park_fill = Vector2.ONE
	var plan: SceneCarPlan = _park(life)[0]
	var u := 1.0 / MapScale.metres_per_unit
	for entry: Array in [[&"homar_k", 9.0], [&"pl_mech_infantry", 2.0]]:
		var cars := _built(life, plan)
		var all := cars.standing()
		var hud := Control.new()
		var view := _view(entry[0], all[all.size() / 2], hud)
		var box := view.model_box()
		assert_true(box.size.x > entry[1] * u, "%s: %f m" % [entry[0], box.size.x / u])
		CarClearance.new(cars, life, view).update()
		var spawned := cars.standing().size()
		assert_true(spawned < all.size(), "%s: the place it appears on is free" % entry[0])
		assert_true(spawned > all.size() - 12, "%s: %d of %d" % [entry[0], spawned, all.size()])
		_no_car_under(plan, cars, view)
		var clearance := CarClearance.new(cars, life, view)
		var start := view.position
		for step in 60:
			view.position = start + Vector3(0.6 * step * u, 0.0, 0.25 * step * u)
			view.set_facing_yaw(atan2(-0.25, 0.6))
			clearance.update()
			_no_car_under(plan, cars, view)
		assert_true(cars.standing().size() < spawned, "%s: more on its way" % entry[0])
		assert_true(cars.standing().size() > all.size() / 3.0, "%s: not all" % entry[0])
		view.free()
		hud.free()
		cars.free()


func _view(id: StringName, at: Vector2, hud: Control) -> UnitView:
	var faction := FactionRegistry.get_faction(&"poland")
	var definition: UnitDefinition = null
	for candidate in faction.roster:
		if candidate.id == id:
			definition = candidate
	var level := func(_x: float, _z: float) -> float: return 0.0
	var view := UnitView.new()
	view.footing = level
	view.setup(
		Unit.new(1, 0, definition, Fixtures.at(Vector2i.ZERO)),
		faction,
		Vector3(at.x, 0.0, at.y),
		hud,
		level
	)
	return view


## No standing car within the hull of `view`: its middle line from end to end, half its width.
func _no_car_under(plan: SceneCarPlan, cars: SceneCars, view: UnitView) -> void:
	var u := 1.0 / MapScale.metres_per_unit
	var ahead := TrackLanes.direction(view.facing_yaw())
	var at := Vector2(view.position.x, view.position.z)
	var box := view.model_box()
	var half := maxf(absf(box.position.z), box.end.z)
	var stand := {}
	for place in cars.standing():
		stand[place.snapped(Vector2.ONE * 0.0001)] = true
	var hits := 0
	for car in plan.bay_cars(ALL):
		if not stand.has((car.at * u).snapped(Vector2.ONE * 0.0001)):
			continue
		var gap := SceneCars.gap(
			car.at * u,
			car.ahead,
			_half(SceneLook.shipped().life, car) * u,
			at + ahead * box.position.x,
			at + ahead * box.end.x
		)
		hits += int(gap < half)
	assert_eq(hits, 0, "cars under the unit at %s" % (at / u))
