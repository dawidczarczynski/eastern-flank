extends TestCase
## The footprint query of the real buildings (TASK-195b, BuildingFootprints): point and rect
## queries with a margin on synthetic boxes, a courtyard and point structures, then the buildings
## of the imported Suwalki battle map (a theatre cut): a village found whole, thread safety and the
## build / query budget.

const Fixtures := preload("res://tests/fixtures.gd")

static var _grid: HexGrid
static var _buildings: BuildingGeometry
static var _footprints: BuildingFootprints


func before_all() -> void:
	_grid = ImportedMap.find(Scenario.SUWALKI_MAP_ID).to_grid()
	_buildings = _grid.buildings()
	_footprints = BuildingFootprints.new(_buildings)


func after_all() -> void:
	_grid = null
	_buildings = null
	_footprints = null


static func _box() -> BuildingFootprints:
	var ring := Fixtures.rect_ring(Vector2(0.0, 0.0), Vector2(10.0, 8.0))
	return BuildingFootprints.new(Fixtures.building_geometry([[ring]]))


static func _courtyard() -> BuildingFootprints:
	var outer := Fixtures.rect_ring(Vector2(100.0, 100.0), Vector2(140.0, 140.0))
	var hole := Fixtures.rect_ring(Vector2(110.0, 110.0), Vector2(130.0, 130.0), true)
	return BuildingFootprints.new(Fixtures.building_geometry([[outer, hole]]))


func assert_almost_eq(actual: float, expected: float, tolerance: float, message := "") -> void:
	assert_true(
		absf(actual - expected) <= tolerance, "%s: %f, expected %f" % [message, actual, expected]
	)


func test_a_box_contains_its_centre_and_the_margin_around_it() -> void:
	var fp := _box()
	assert_eq(fp.count(), 1)
	assert_true(fp.contains(Vector2(5.0, 4.0), 0.0), "centre")
	assert_true(fp.contains(Vector2(5.0, 4.0), 1.0))
	assert_true(fp.contains(Vector2(10.9, 4.0), 1.0), "0.9 m east of the wall")
	assert_true(fp.contains(Vector2(5.0, -0.9), 1.0), "0.9 m north")
	assert_false(fp.contains(Vector2(11.1, 4.0), 1.0), "1.1 m east")
	assert_false(fp.contains(Vector2(5.0, 9.1), 1.0), "1.1 m south")
	assert_false(fp.contains(Vector2(10.9, 4.0), 0.0), "outside without a margin")
	# A corner: 0.6 m out on both axes is 0.85 m away, 0.8 m out 1.13 m away.
	assert_true(fp.contains(Vector2(10.6, 8.6), 1.0))
	assert_false(fp.contains(Vector2(10.8, 8.8), 1.0))
	assert_false(fp.contains(Vector2(500.0, 500.0), 1.0), "far away")


func test_a_courtyard_is_free_farther_than_the_margin_inside_its_hole() -> void:
	var fp := _courtyard()
	assert_false(fp.contains(Vector2(120.0, 120.0), 1.0), "hole centre")
	assert_false(fp.contains(Vector2(120.0, 120.0), 0.0))
	assert_true(fp.contains(Vector2(105.0, 120.0), 0.0), "the west wing")
	assert_true(fp.contains(Vector2(110.9, 120.0), 1.0), "0.9 m into the hole")
	assert_false(fp.contains(Vector2(111.1, 120.0), 1.0), "1.1 m into the hole")
	assert_true(fp.contains(Vector2(139.0, 139.0), 0.0))


func test_signed_distance_is_negative_inside_and_capped() -> void:
	var fp := _box()
	assert_almost_eq(fp.signed_distance(Vector2(5.0, 4.0), 50.0), -4.0, 0.001)
	assert_almost_eq(fp.signed_distance(Vector2(13.0, 4.0), 50.0), 3.0, 0.001)
	assert_almost_eq(fp.signed_distance(Vector2(300.0, 4.0), 50.0), 50.0, 0.001, "capped")
	var court := _courtyard()
	assert_almost_eq(court.signed_distance(Vector2(120.0, 120.0), 50.0), 10.0, 0.001, "hole")
	assert_almost_eq(court.signed_distance(Vector2(105.0, 120.0), 50.0), -5.0, 0.001)
	for p: Vector2 in [Vector2(10.9, 4.0), Vector2(11.1, 4.0), Vector2(6.0, 3.0)]:
		assert_eq(fp.contains(p, 1.0), fp.signed_distance(p, 2.0) <= 1.0, str(p))


func test_a_rect_touching_a_wall_within_the_margin_overlaps() -> void:
	var fp := _box()
	var near := Rect2(Vector2(10.9, 2.0), Vector2(5.0, 2.0))
	var beyond := Rect2(Vector2(11.1, 2.0), Vector2(5.0, 2.0))
	assert_true(fp.overlaps_rect(near, 1.0), "0.9 m from the wall")
	assert_false(fp.overlaps_rect(beyond, 1.0), "1.1 m from the wall: 0.1 m beyond the margin")
	assert_eq(fp.in_rect(near, 1.0), PackedInt32Array([0]))
	assert_eq(fp.in_rect(beyond, 1.0), PackedInt32Array())
	assert_true(fp.overlaps_rect(Rect2(3.0, 3.0, 1.0, 1.0), 0.0), "a rect inside the house")
	assert_true(fp.overlaps_rect(Rect2(-50.0, -50.0, 100.0, 100.0), 0.0), "around the house")
	# Diagonal off a corner: bounds overlap with the margin, the wall is 1.13 m away.
	assert_false(fp.overlaps_rect(Rect2(10.8, 8.8, 3.0, 3.0), 1.0))
	var court := _courtyard()
	assert_false(court.overlaps_rect(Rect2(115.0, 115.0, 10.0, 10.0), 1.0), "inside the hole")
	assert_true(
		court.overlaps_rect(Rect2(110.5, 115.0, 10.0, 10.0), 1.0), "0.5 m from the hole wall"
	)


func test_in_rect_lists_each_building_once_over_cells() -> void:
	var big := Fixtures.rect_ring(Vector2(-100.0, -100.0), Vector2(100.0, 100.0))
	var small := Fixtures.rect_ring(Vector2(200.0, 0.0), Vector2(210.0, 10.0))
	var fp := BuildingFootprints.new(Fixtures.building_geometry([[small], [big]]))
	assert_eq(fp.in_rect(Rect2(-300.0, -300.0, 600.0, 600.0), 0.0), PackedInt32Array([0, 1]))
	assert_eq(fp.in_rect(Rect2(-30.0, -30.0, 200.0, 60.0), 0.0), PackedInt32Array([1]))
	assert_eq(fp.candidates(Rect2(150.0, -10.0, 100.0, 30.0)), PackedInt32Array([0]))
	assert_eq(fp.bounds(1), Rect2(-100.0, -100.0, 200.0, 200.0))
	assert_eq(fp.rings(0)[0], small)


func test_a_point_structure_is_a_disc_of_its_type_s_radius() -> void:
	var fp := BuildingFootprints.new(Fixtures.building_geometry([Vector2(50.0, 50.0)]))
	assert_true(fp.is_point(0))
	assert_almost_eq(fp.point_radius_m(0), BuildingFootprints.DEFAULT_POINT_RADIUS_M, 0.0001)
	assert_almost_eq(fp.point_radius_m(0), 4.0, 0.0001, "untagged: 4 m")
	assert_true(fp.contains(Vector2(53.9, 50.0), 0.0))
	assert_false(fp.contains(Vector2(54.1, 50.0), 0.0))
	assert_true(fp.contains(Vector2(54.9, 50.0), 1.0))
	assert_true(fp.overlaps_rect(Rect2(54.5, 40.0, 5.0, 20.0), 1.0))
	assert_false(fp.overlaps_rect(Rect2(55.1, 40.0, 5.0, 20.0), 1.0))
	var chimney := BuildingTags.shipped().type_id("chimney")
	var stack := BuildingFootprints.new(Fixtures.building_geometry([Vector2.ZERO], chimney))
	assert_almost_eq(stack.point_radius_m(0), 1.5, 0.0001)


func test_no_buildings_answer_false() -> void:
	for fp: BuildingFootprints in [
		BuildingFootprints.new(null), BuildingFootprints.new(BuildingGeometry.new())
	]:
		assert_eq(fp.count(), 0)
		assert_false(fp.contains(Vector2.ZERO, 1.0))
		assert_false(fp.overlaps_rect(Rect2(-10.0, -10.0, 20.0, 20.0), 1.0))
		assert_eq(fp.in_rect(Rect2(-10.0, -10.0, 20.0, 20.0), 1.0), PackedInt32Array())
		assert_almost_eq(fp.signed_distance(Vector2.ZERO, 5.0), 5.0, 0.0001)


## The village: the densest village of the map, the `suwalki/village` perf view (Fixtures).
static func _village() -> Rect2:
	return Fixtures.suwalki_village_m()


## Independent test (Geometry2D) whether building `i` touches `rect`.
static func _touches(i: int, rect: Rect2) -> bool:
	if _buildings.is_point(i):
		var r := BuildingFootprints.point_radius_for(int(_buildings.types[i]))
		return rect.grow(r).has_point(_buildings.anchor(i))
	var outer := _buildings.outer_ring(i)
	for p in outer:
		if rect.has_point(p):
			return true
	var corners := PackedVector2Array(
		[
			rect.position,
			Vector2(rect.end.x, rect.position.y),
			rect.end,
			Vector2(rect.position.x, rect.end.y)
		]
	)
	for c in corners:
		if Geometry2D.is_point_in_polygon(c, outer):
			return true
	return not Geometry2D.intersect_polygons(outer, corners).is_empty()


## A point inside the footprint of building `i` (Geometry2D), or Vector2.INF.
static func _interior(i: int) -> Vector2:
	if _buildings.is_point(i):
		return _buildings.anchor(i)
	var all := _buildings.rings(i)
	var box := _buildings.bounds(i)
	for step in [2, 4, 8, 16, 32]:
		for zi in range(1, step):
			for xi in range(1, step):
				var p := box.position + box.size * Vector2(xi, zi) / float(step)
				if not Geometry2D.is_point_in_polygon(p, all[0]):
					continue
				var in_hole := false
				for r in range(1, all.size()):
					in_hole = in_hole or Geometry2D.is_point_in_polygon(p, all[r])
				if not in_hole:
					return p
	return Vector2.INF


func test_every_building_of_a_suwalki_village_is_found() -> void:
	assert_true(_buildings != null and _buildings.count() > 500, "the battle map has buildings")
	assert_eq(_footprints.count(), _buildings.count())
	var area := _village()
	var expected := PackedInt32Array()
	for i in _buildings.count():
		if _buildings.bounds(i).intersects(area, true) and _touches(i, area):
			expected.append(i)
	var found := _footprints.in_rect(area, 0.0)
	assert_true(expected.size() >= 15, "%d buildings in the village %s" % [expected.size(), area])
	assert_eq(found, expected, "in_rect over the village = the buildings there")
	var checked := 0
	for i in found:
		var p := _interior(i)
		if p == Vector2.INF:
			continue
		checked += 1
		assert_true(_footprints.contains(p, 0.0), "building %d at %s" % [i, p])
	assert_true(checked >= found.size() - 1, "%d of %d checked" % [checked, found.size()])
	_print_tiles(area)


## The hex tile centres of the village (and of the whole map) inside a footprint + 1 m (input for
## TASK-254 / TASK-263).
func _print_tiles(area: Rect2) -> void:
	var m := ImportedMap.find(Scenario.SUWALKI_MAP_ID).metres_per_world_unit()
	var village: Array[String] = []
	var inside: Array[String] = []
	for c in _grid.coords():
		var w := Hex.to_world(c, 1.0) * m
		var p := Vector2(w.x, w.z)
		var o := MapGenerator.axial_to_offset(c)
		var text := "(%d, %d)" % [o.x, o.y]
		if area.has_point(p):
			village.append(text)
		if _footprints.contains(p, 1.0):
			inside.append(text + (" village" if area.has_point(p) else ""))
	print(
		(
			"  village %s: %d buildings, tile centres (offset) %s; on the map inside footprint + 1 m: %s"
			% [area, _footprints.in_rect(area, 0.0).size(), ", ".join(village), ", ".join(inside)]
		)
	)


func _queries(count: int) -> PackedByteArray:
	var out := PackedByteArray()
	var box := _village()
	for k in count:
		var p := (
			box.position + box.size * Vector2(fmod(k * 0.6180339, 1.0), fmod(k * 0.7548777, 1.0))
		)
		var answer := int(_footprints.contains(p, 1.0))
		answer |= int(_footprints.overlaps_rect(Rect2(p, Vector2(3.0, 2.0)), 0.5)) << 1
		out.append(answer)
	return out


func test_queries_from_four_threads_equal_the_sequential_answers() -> void:
	var expected := _queries(10000)
	var threads: Array[Thread] = []
	for t in 4:
		var thread := Thread.new()
		thread.start(_queries.bind(10000))
		threads.append(thread)
	for thread in threads:
		assert_eq(thread.wait_to_finish(), expected)
	var hits := 0
	for a in expected:
		hits += a & 1
	assert_true(hits > 50 and hits < 9000, "%d of 10000 points in a footprint + 1 m" % hits)


func test_the_suwalki_battle_cut_indexes_and_answers_within_budget() -> void:
	var start := Time.get_ticks_usec()
	var fp := BuildingFootprints.new(_buildings)
	var build_ms := (Time.get_ticks_usec() - start) / 1000.0
	assert_eq(fp.count(), _buildings.count())
	var box := _village().grow(2000.0)
	var n := 20000
	start = Time.get_ticks_usec()
	for k in n:
		var p := (
			box.position + box.size * Vector2(fmod(k * 0.6180339, 1.0), fmod(k * 0.7548777, 1.0))
		)
		fp.contains(p, 1.0)
	var query_ms := (Time.get_ticks_usec() - start) / 1000.0 / n
	print(
		(
			"  %d buildings: index %.1f ms, contains %.4f ms per query"
			% [fp.count(), build_ms, query_ms]
		)
	)
	assert_true(build_ms <= 200.0, "index build %.1f ms" % build_ms)
	assert_true(query_ms <= 0.02, "query %.4f ms" % query_ms)
