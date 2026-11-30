extends TestCase
## Water data normalisation (TASK-229, playtest 4): the polygons of the data overlap (a lake drawn
## twice, a lake and the water area round it, a river area reaching into a lake: on Suwalki 8 lake
## pairs share 2.7 km2, some with levels 0.3 m+ apart). WaterNormalize makes one water of them
## before anything else reads the bodies: overlapping lakes are one lake, a river area ends at a
## lake, overlapping river areas are one area.

const FLAT := 100.0


func _water() -> WaterGeometry:
	return WaterGeometry.new()


func _add_body(
	water: WaterGeometry, rings: Array[PackedVector2Array], kind: int, level: float
) -> void:
	water.polygon_ids.append(water.polygon_count() + 1)
	water.polygon_kinds.append(kind)
	water.polygon_levels.append(level)
	water.polygon_level_sources.append(WaterGeometry.LevelSource.TAG)
	water.polygon_ring_counts.append(rings.size())
	for ring in rings:
		water.ring_sizes.append(ring.size())
		water.ring_points.append_array(ring)


static func _box(x0: float, y0: float, x1: float, y1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])


func _build(water: WaterGeometry) -> WaterNetwork:
	return WaterNetwork.build(water, func(_p: Vector2) -> float: return FLAT + 2.0)


static func _area(ring: PackedVector2Array) -> float:
	var total := 0.0
	for i in ring.size():
		total += ring[i].cross(ring[(i + 1) % ring.size()])
	return absf(total) * 0.5


func _still(net: WaterNetwork) -> Array[WaterNetwork.Body]:
	var out: Array[WaterNetwork.Body] = []
	for body in net.bodies:
		if body.kind == WaterGeometry.PolygonKind.STILL:
			out.append(body)
	return out


func test_overlapping_lakes_are_one_lake_at_the_larger_ones_level() -> void:
	var water := _water()
	_add_body(water, [_box(0, 0, 1000, 1000)], WaterGeometry.PolygonKind.STILL, FLAT)
	_add_body(water, [_box(800, 200, 1400, 600)], WaterGeometry.PolygonKind.STILL, FLAT - 1.5)
	var lakes := _still(_build(water))
	assert_eq(lakes.size(), 1)
	assert_eq(lakes[0].level, FLAT)
	assert_true(WaterGeom.inside(Vector2(1300, 400), lakes[0].rings), "the smaller lake's water")
	assert_true(WaterGeom.inside(Vector2(500, 500), lakes[0].rings))
	assert_false(WaterGeom.inside(Vector2(1300, 800), lakes[0].rings))


func test_a_lake_drawn_twice_is_one_lake() -> void:
	var water := _water()
	_add_body(water, [_box(0, 0, 1000, 1000)], WaterGeometry.PolygonKind.STILL, FLAT)
	_add_body(water, [_box(100, 100, 900, 900)], WaterGeometry.PolygonKind.STILL, FLAT + 0.5)
	var lakes := _still(_build(water))
	assert_eq(lakes.size(), 1)
	assert_true(absf(_area(lakes[0].rings[0]) - 1.0e6) < 5000.0, "%.0f" % _area(lakes[0].rings[0]))


func test_islands_stay_land_unless_the_other_lake_covers_them() -> void:
	var water := _water()
	_add_body(
		water,
		[_box(0, 0, 1000, 1000), _box(200, 200, 300, 300), _box(700, 700, 800, 800)],
		WaterGeometry.PolygonKind.STILL,
		FLAT
	)
	# The second lake covers the second island (it is water there in the data too).
	_add_body(water, [_box(650, 650, 1200, 1200)], WaterGeometry.PolygonKind.STILL, FLAT)
	var lakes := _still(_build(water))
	assert_eq(lakes.size(), 1)
	assert_false(WaterGeom.inside(Vector2(250, 250), lakes[0].rings), "island kept")
	assert_true(WaterGeom.inside(Vector2(750, 750), lakes[0].rings), "covered island is water")
	assert_true(WaterGeom.inside(Vector2(1100, 1100), lakes[0].rings))


func test_a_river_area_ends_at_a_lake() -> void:
	var water := _water()
	_add_body(water, [_box(0, 0, 1000, 1000)], WaterGeometry.PolygonKind.STILL, FLAT)
	_add_body(water, [_box(900, 400, 1600, 480)], WaterGeometry.PolygonKind.RIVER, FLAT - 1.0)
	var net := _build(water)
	var area: WaterNetwork.Body = null
	for body in net.bodies:
		if body.kind == WaterGeometry.PolygonKind.RIVER:
			area = body
	assert_true(area != null, "the river area is kept")
	assert_false(WaterGeom.inside(Vector2(950, 440), area.rings), "no river area in the lake")
	assert_true(WaterGeom.inside(Vector2(1300, 440), area.rings))


func test_overlapping_river_areas_are_one_area() -> void:
	var water := _water()
	_add_body(water, [_box(0, 0, 600, 80)], WaterGeometry.PolygonKind.RIVER, FLAT)
	_add_body(water, [_box(500, 0, 1200, 80)], WaterGeometry.PolygonKind.RIVER, FLAT - 0.5)
	var net := _build(water)
	assert_eq(net.bodies.size(), 1)
	assert_true(WaterGeom.inside(Vector2(1100, 40), net.bodies[0].rings))


func test_bodies_apart_are_left_as_they_are() -> void:
	var water := _water()
	_add_body(water, [_box(0, 0, 500, 500)], WaterGeometry.PolygonKind.STILL, FLAT)
	_add_body(water, [_box(600, 0, 900, 500)], WaterGeometry.PolygonKind.STILL, FLAT - 3.0)
	var lakes := _still(_build(water))
	assert_eq(lakes.size(), 2)
	assert_eq(lakes[1].level, FLAT - 3.0)
