extends TestCase
## The orchards and wind breaks of the farmsteads on the open land (TASK-350): FarmGreen.

const Fixtures := preload("res://tests/fixtures.gd")
const AREA := Rect2(-100.0, -100.0, 2200.0, 2200.0)

static var _settings: RealParcelLook


func before_all() -> void:
	_settings = RealParcelLook.load_open_land()


func after_all() -> void:
	_settings = null


func _house(at: Vector2, size := Vector2(14.0, 9.0)) -> Array:
	return [
		PackedVector2Array([at, at + Vector2(size.x, 0.0), at + size, at + Vector2(0.0, size.y)])
	]


## Houses `step` metres apart, `n` x `n`.
func _farms(step: float, n: int) -> FarmGreen:
	var houses: Array = []
	for i in n:
		for j in n:
			houses.append(_house(Vector2(i, j) * step))
	var footprints := BuildingFootprints.new(Fixtures.building_geometry(houses))
	return FarmGreen.new(footprints, _settings, 5, AREA)


func _anywhere(_p: Vector2) -> bool:
	return true


func test_farms_keep_their_distance() -> void:
	var farms := _farms(40.0, 12)
	assert_true(farms.count() > 5, "%d farms" % farms.count())
	for a in farms.count():
		for b in range(a + 1, farms.count()):
			var d := farms.place(a) - farms.place(b)
			assert_true(maxf(absf(d.x), absf(d.y)) > _settings.farm_distance_m - 15.0)


func test_a_dense_street_and_a_hall_are_no_farm() -> void:
	assert_eq(_farms(20.0, 8).count() < 16, true, "only the rim of a dense block")
	var hall := BuildingFootprints.new(
		Fixtures.building_geometry([_house(Vector2.ZERO, Vector2(60.0, 30.0))])
	)
	assert_eq(FarmGreen.new(hall, _settings, 5, AREA).count(), 0)


func test_an_orchard_has_rows_off_every_house() -> void:
	var farms := _farms(200.0, 6)
	assert_eq(farms.count(), 36)
	var breaks := 0
	for n in farms.count():
		var rows: Array[PackedVector2Array] = []
		for entry: Array in farms.lines_of(n, _anywhere):
			if entry[1] == TreeLines.Kind.ORCHARD:
				rows.append(entry[0])
			else:
				breaks += 1
		assert_true(rows.size() >= 3, "%d rows" % rows.size())
		var reach := 0.0
		for row in rows:
			for p in row:
				reach = maxf(reach, p.distance_to(farms.place(n)))
				assert_true(p.distance_to(farms.place(n)) > _settings.farm_yard_m)
		assert_true(reach < 80.0, "beside the house: %.0f m" % reach)
	assert_true(breaks > 8 and breaks < 36, "%d wind breaks" % breaks)


func test_nothing_grows_without_room() -> void:
	var farms := _farms(200.0, 2)
	assert_eq(farms.lines_of(0, func(_p: Vector2) -> bool: return false), [])


func test_a_house_between_blocks_of_flats_is_no_farm() -> void:
	var houses: Array = [_house(Vector2.ZERO)]
	for at: Vector2 in [Vector2(-75, -60), Vector2(45, -60), Vector2(-75, 45), Vector2(45, 45)]:
		houses.append(_house(at, Vector2(55.0, 45.0)))
	var town := BuildingFootprints.new(Fixtures.building_geometry(houses))
	assert_eq(FarmGreen.new(town, _settings, 5, AREA).count(), 0)


func test_a_crown_keeps_off_every_building() -> void:
	var houses: Array = [_house(Vector2.ZERO), _house(Vector2(40.0, 0.0), Vector2(30.0, 30.0))]
	var farms := FarmGreen.new(
		BuildingFootprints.new(Fixtures.building_geometry(houses)), _settings, 5, AREA
	)
	var room := _settings.farm_crown_m
	assert_true(not farms.has_room(Vector2(40.0 - room + 1.0, 15.0), TreeLines.Kind.OLD_TREES))
	assert_true(farms.has_room(Vector2(40.0 - room - 1.0, 15.0), TreeLines.Kind.OLD_TREES))
	assert_true(farms.has_room(Vector2(40.0 - room + 1.0, 15.0), TreeLines.Kind.ORCHARD))
