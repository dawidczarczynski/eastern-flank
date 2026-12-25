extends TestCase
## The sidewalks of TASK-274b beside other roads, at wider roads, zebras, links and foot bridges,
## and the plants that keep off them.

const Paving := preload("res://tests/unit/test_town_paving.gd")
const ZONE := TownGroundRules.Zone
const LANE := TownPavingLook.Lane


static func paved(town: TownGround, runs: Array, houses: Array = []) -> Array:
	return Paving.paved(town, runs, houses)


static func street(class_id: int, z := 128.0, from := 10.0, to := 246.0) -> Dictionary:
	return Paving.street(class_id, z, from, to)


static func middle(look: TownPavingLook, side: int) -> PackedFloat32Array:
	return Paving.middle(look, side)


func _close(actual: float, expected: float, within: float, message := "") -> void:
	assert_true(
		absf(actual - expected) <= within, "%.3f, not %.3f. %s" % [actual, expected, message]
	)


func after_each() -> void:
	Paving._alive.clear()
	MapScale.reset()
	VisualScale.reset()


func test_plants_keep_off_the_sidewalks_and_not_farther_off_foot_ways() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 256, 256), ZONE.INNER_CITY)
	var map := TownGroundMap.of_ground(town, 100.0)
	var line := PackedVector2Array([Vector2(1, 1), Vector2(2, 1), Vector2(5, 1)])
	var halves := PackedFloat32Array([0.04, 0.04, 0.04])
	var grown := VegetationMasks.paved_halves(line, halves, 3, map)
	_close(grown[0], 0.04 + 0.025, 0.0001, "2.5 m of sidewalk")
	_close(grown[2], 0.04, 0.0001, "outside the town")
	var with_bays := VegetationMasks.paved_halves(line, halves, 4, map)
	_close(with_bays[0], 0.04 + 0.045, 0.0001, "bays and sidewalk")
	for class_id: int in [1, 5, 6]:
		assert_eq(VegetationMasks.paved_halves(line, halves, class_id, map), halves)


func test_a_road_beside_the_street_limits_the_sidewalk() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 256, 256), ZONE.INNER_CITY)
	# A service road whose edge lies 1.8 m (its half width: 1.5 m) from the street's; one across it.
	var beside := street(5, 128.0 + 2.5 + 1.8 + 1.5, 60.0, 190.0)
	var across := {"class": 5, "points": PackedVector2Array([Vector2(220, 60), Vector2(220, 200)])}
	var made := paved(town, [street(3), beside, across])
	var half: PackedFloat32Array = (made[1] as RoadRibbonChunks).half_widths()
	var gap := 1.8 + 1.5 - half[1] + 2.5 - half[0]
	var look: TownPavingLook = made[0].look(0)
	var lane := middle(look, 1)
	assert_true(lane[LANE.OUTER] <= gap + 0.001, "%.2f m on %.2f m" % [lane[LANE.OUTER], gap])
	_close(middle(look, 0)[LANE.OUTER], 2.5, 0.001, "the free side")
	var at := 210.0
	_close(look.side_at(look.interval_at(at), at, 1)[LANE.OUTER], 2.5, 0.001, "at the mouth")


func test_the_village_side_counts_only_its_own_stretch() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 512, 256), ZONE.LARGE_VILLAGE)
	# One run through the junction at x = 250: two houses south before it, three north after it.
	var course := PackedVector2Array([Vector2(10, 128), Vector2(250, 128), Vector2(500, 128)])
	var side := {"class": 4, "points": PackedVector2Array([Vector2(250, 128), Vector2(250, 240)])}
	var houses := [
		Rect2(60, 142, 10, 10),
		Rect2(120, 142, 10, 10),
		Rect2(280, 105, 10, 10),
		Rect2(330, 105, 10, 10),
		Rect2(400, 105, 10, 10)
	]
	var look: TownPavingLook = paved(town, [{"class": 3, "points": course}, side], houses)[0].look(
		0
	)
	for i in look.intervals():
		var x := (look.points[i].x + look.points[i + 1].x) * 0.5
		assert_true(look.has_walk(i, 1 if x < 250.0 else 0), "x %.0f" % x)


func test_the_sidewalk_runs_on_where_the_road_becomes_wider() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 512, 256), ZONE.BLOCK_ESTATE)
	var made := paved(town, [street(2, 128.0, 250.0, 500.0), street(3, 128.0, 10.0, 250.0)])
	var paving: TownPaving = made[0]
	var wide := paving.look(0)
	var narrow := paving.look(1)
	# TASK-314: the wider road begins as wide as the other and its sidewalk follows the taper.
	_close(wide.half[0], narrow.half_to[narrow.intervals() - 1], 0.001)
	assert_true(wide.half_to[wide.intervals() - 1] > narrow.half[0] + 0.5)
	for i in range(1, wide.intervals()):
		_close(wide.half[i], wide.half_to[i - 1], 0.001, "no step")
	var end := narrow.along[narrow.intervals()]
	for side in 2:
		var a := wide.side_at(0, 0.0, side)[LANE.INNER] + wide.half[0]
		var last := narrow.intervals() - 1
		var b := narrow.side_at(last, end, side)[LANE.INNER] + narrow.half[0]
		_close(a, b, 0.01, "side %d" % side)
		_close(narrow.side_at(last - 6, end - 30.0, side)[LANE.INNER], 2.0, 0.01, "eased out")
		for i in range(1, narrow.intervals()):
			var step := narrow.along[i + 1] - narrow.along[i]
			var from := narrow.lanes[TownPavingLook.lane(i, side, 0) + LANE.INNER]
			var to := narrow.lanes[TownPavingLook.lane(i, side, 1) + LANE.INNER]
			assert_true(absf(to - from) <= 0.2 * step + 0.001, "a gentle shift")


func test_a_link_between_two_carriageways_has_no_sidewalk() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 512, 256), ZONE.INNER_CITY)
	var link := {
		"class": 3,
		"points": PackedVector2Array([Vector2(250, 120), Vector2(250, 132)]),
		"flags": RoadGeometry.FLAG_ONEWAY
	}
	var north := {
		"class": 3,
		"points": PackedVector2Array([Vector2(10, 120), Vector2(250, 120), Vector2(500, 120)])
	}
	var south := {
		"class": 3,
		"points": PackedVector2Array([Vector2(10, 132), Vector2(250, 132), Vector2(500, 132)])
	}
	var look: TownPavingLook = paved(town, [link, north, south])[0].look(0)
	for i in look.intervals():
		assert_true(not look.has_walk(i, 0) and not look.has_walk(i, 1))


func test_the_kerb_is_lowered_at_a_zebra_and_the_paving_reaches_it() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 512, 512), ZONE.BLOCK_ESTATE)
	var minor := {"class": 3, "points": PackedVector2Array([Vector2(250, 128), Vector2(250, 400)])}
	var paving: TownPaving = paved(
		town, [street(2, 128.0, 10.0, 250.0), street(2, 128.0, 250.0, 500.0), minor]
	)[0]
	var crossings := paving._crossings(2, 3, 272.0)
	assert_eq(crossings.size(), 1, "a zebra on the minor arm")
	var look := paving.look(2)
	var at := crossings[0]
	for side in 2:
		var lane := look.side_at(look.interval_at(at), at, side)
		_close(lane[LANE.LOW], 1.0, 0.001, "lowered")
		_close(lane[LANE.INNER], 0.0, 0.001, "paved up to the kerb")
		_close(lane[LANE.OUTER], 4.5, 0.001, "the line runs on")
		var far := middle(look, side)
		_close(far[LANE.LOW], 0.0, 0.001)
		_close(far[LANE.INNER], 2.0, 0.001)


func test_an_unpaved_foot_bridge_in_a_town_is_drawn_as_before() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 256, 256), ZONE.INNER_CITY)
	var bridge := street(6)
	bridge["flags"] = RoadGeometry.FLAG_BRIDGE
	bridge["surface"] = 3
	assert_true(paved(town, [bridge])[0].look(0) == null)


func test_the_masks_of_a_map_keep_plants_off_the_sidewalks() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 512, 512), ZONE.INNER_CITY)
	var runs := []
	for class_id: int in [3, 6]:
		var z := 60.0 * class_id - 60.0
		var course := PackedVector2Array([Vector2(10, z), Vector2(500, z + 60.0)])
		runs.append({"class": class_id, "points": course})
	var grid: HexGrid = paved(town, runs)[2]
	var mpu := MapScale.metres_per_unit
	var map := TownGroundMap.of_ground(town, mpu)
	var area := Rect2(0, 0, 512.0 / mpu, 512.0 / mpu)
	# Texels where nothing grows with and without the town, near the street and near the foot way.
	var counts: Array[int] = []
	for masks: VegetationMasks in [
		VegetationMasks.from_map(grid, area, null, null, null, null, null, [], map),
		VegetationMasks.from_map(grid, area, null, null, null)
	]:
		for from: float in [80.0, 280.0]:
			var kept := 0
			for x in range(50, 450, 4):
				for z in range(int(from), int(from) + 140, 4):
					var habitat := masks.habitat_at(x / mpu, z / mpu)
					kept += 1 if habitat == VegetationMasks.Habitat.KEEP_OFF else 0
			counts.append(kept)
	# 2.5 m more on both sides over 400 m, in texels of 4 x 4 m.
	_close(counts[0] - counts[2], 2.0 * 2.5 * 400.0 / 16.0, 40.0, "sidewalks")
	assert_eq(counts[1], counts[3], "a foot way keeps its own")
