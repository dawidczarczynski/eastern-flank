extends TestCase
## Mouths (TASK-229): where a narrow reach enters or leaves a lake, the lake gets a funnel-shaped
## bay along the reach's last stretch (as wide as the reach at its tip, widening towards the lake)
## whose corners with the shore are rounded; the mouth's lake share and marsh are pure functions.

const FLAT := 100.0
const SHORE_X := 1000.0


func _water() -> WaterGeometry:
	return WaterGeometry.new()


func _add_reach(
	water: WaterGeometry, points: PackedVector2Array, width: float, reach_class: int
) -> void:
	water.reach_ids.append(water.reach_count() + 1)
	water.reach_starts.append(0)
	water.reach_sizes.append(points.size())
	water.reach_classes.append(reach_class)
	water.reach_flags.append(0)
	water.reach_names.append("")
	for p in points:
		water.reach_points.append(p)
		water.reach_widths.append(width)
		water.reach_width_sources.append(WaterGeometry.WidthSource.TAG)


func _add_lake(water: WaterGeometry, ring: PackedVector2Array) -> void:
	water.polygon_ids.append(water.polygon_count() + 1)
	water.polygon_kinds.append(WaterGeometry.PolygonKind.STILL)
	water.polygon_levels.append(FLAT)
	water.polygon_level_sources.append(WaterGeometry.LevelSource.TAG)
	water.polygon_ring_counts.append(1)
	water.ring_sizes.append(ring.size())
	water.ring_points.append_array(ring)


static func _line(from: Vector2, to: Vector2, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var count := maxi(1, ceili(from.distance_to(to) / step))
	for i in count + 1:
		out.append(from.lerp(to, float(i) / count))
	return out


## A 4 m stream flowing east into a square lake whose west shore is x = SHORE_X (or out of it,
## flowing west, with `outflow`).
func _stream_into_lake(outflow := false, width := 4.0) -> WaterNetwork:
	var water := _water()
	var line := _line(Vector2(0, 0), Vector2(SHORE_X, 0), 25.0)
	if outflow:
		line.reverse()
	_add_reach(water, line, width, WaterGeometry.ReachClass.STREAM)
	_add_lake(
		water,
		PackedVector2Array(
			[
				Vector2(SHORE_X, -400),
				Vector2(SHORE_X + 600, -400),
				Vector2(SHORE_X + 600, 400),
				Vector2(SHORE_X, 400)
			]
		)
	)
	return WaterNetwork.build(water, func(_p: Vector2) -> float: return FLAT)


func _lake_water(net: WaterNetwork, p: Vector2) -> bool:
	return WaterGeom.inside(p, net.bodies[0].rings)


## Half width (metres) of the lake's water across y at x (the bay), scanning outwards from y = 0.
func _bay_half_width(net: WaterNetwork, x: float) -> float:
	var y := 0.0
	while y < 200.0 and _lake_water(net, Vector2(x, y + 0.1)):
		y += 0.1
	return y


func test_an_inflow_gets_one_mouth_with_a_funnel_along_the_reach() -> void:
	var net := _stream_into_lake()
	assert_eq(net.mouths.size(), 1)
	var mouth := net.mouths[0]
	var reach := net.reaches[mouth.reach]
	var s := WaterNetworkSettings.shipped()
	assert_false(mouth.at_start)
	assert_eq(mouth.body, 0)
	assert_true(mouth.position.distance_to(Vector2(SHORE_X, 0)) < 1.0, "%s" % mouth.position)
	assert_true(mouth.direction.distance_to(Vector2.RIGHT) < 0.01, "into the lake")
	var end_width := reach.width[reach.width.size() - 1]
	assert_true(mouth.length_m >= s.mouth_funnel_min_m)
	assert_true(
		absf(mouth.length_m - maxf(s.mouth_funnel_widths * end_width, s.mouth_funnel_min_m)) < 0.5
	)
	assert_true(mouth.mouth_half_m > 2.0 * mouth.tip_half_m, "the mouth is far wider than the tip")


func test_the_bay_widens_towards_the_lake_like_a_trumpet() -> void:
	var net := _stream_into_lake()
	var mouth := net.mouths[0]
	var tip_x := SHORE_X - mouth.length_m
	assert_false(_lake_water(net, Vector2(tip_x - 5.0, 0)), "no bay above the tip")
	var near_tip := _bay_half_width(net, tip_x + mouth.length_m * 0.25)
	var middle := _bay_half_width(net, tip_x + mouth.length_m * 0.5)
	var near_shore := _bay_half_width(net, tip_x + mouth.length_m * 0.9)
	assert_true(near_tip <= mouth.tip_half_m * 1.3 + 0.2, "narrow near the tip: %.1f" % near_tip)
	assert_true(
		middle > near_tip and near_shore > middle, "%.1f %.1f %.1f" % [near_tip, middle, near_shore]
	)
	# Trumpet: it widens faster near the lake than near the tip.
	assert_true(near_shore - middle > middle - near_tip)
	assert_true(
		near_shore >= mouth.mouth_half_m * 0.8, "%.1f / %.1f" % [near_shore, mouth.mouth_half_m]
	)


func test_the_corners_of_the_mouth_are_rounded() -> void:
	var net := _stream_into_lake()
	var mouth := net.mouths[0]
	# The land corner where the bay side would meet the shore at a right angle is water now.
	var corner := Vector2(SHORE_X - 0.6, mouth.mouth_half_m + 0.6)
	assert_true(_lake_water(net, corner), "the sharp corner is filled")
	# The fillet runs out along the shore: far from the mouth the shore is untouched.
	assert_false(
		_lake_water(net, Vector2(SHORE_X - 1.0, mouth.mouth_half_m + mouth.fillet_m * 2.5))
	)
	assert_false(_lake_water(net, Vector2(SHORE_X - 1.0, 300.0)))
	assert_true(_lake_water(net, Vector2(SHORE_X + 1.0, 300.0)))


func test_an_outflow_gets_the_same_mouth_at_its_start() -> void:
	var net := _stream_into_lake(true)
	assert_eq(net.mouths.size(), 1)
	var mouth := net.mouths[0]
	assert_true(mouth.at_start)
	assert_true(mouth.direction.distance_to(Vector2.RIGHT) < 0.01, "into the lake")
	assert_true(_lake_water(net, Vector2(SHORE_X - mouth.length_m * 0.5, 0.0)))


func test_the_lake_share_rises_from_the_tip_to_the_shore() -> void:
	var net := _stream_into_lake()
	var mouth := net.mouths[0]
	var reach := net.reaches[mouth.reach]
	var total := reach.length()
	assert_eq(WaterMouths.lake_share(mouth, total - mouth.length_m - 5.0, total), 0.0)
	var mid := WaterMouths.lake_share(mouth, total - mouth.length_m * 0.5, total)
	assert_true(mid > 0.1 and mid < 0.9, "%.2f" % mid)
	assert_eq(WaterMouths.lake_share(mouth, total, total), 1.0)
	var out := _stream_into_lake(true)
	var m2 := out.mouths[0]
	var t2 := out.reaches[m2.reach].length()
	assert_eq(WaterMouths.lake_share(m2, 0.0, t2), 1.0)
	assert_eq(WaterMouths.lake_share(m2, m2.length_m + 5.0, t2), 0.0)


func test_the_marsh_surrounds_the_mouth_and_fades_out() -> void:
	var net := _stream_into_lake()
	var mouth := net.mouths[0]
	var beside := Vector2(SHORE_X - mouth.length_m * 0.5, mouth.mouth_half_m + 4.0)
	assert_true(WaterMouths.marsh_at(net, beside) > 0.5, "%.2f" % WaterMouths.marsh_at(net, beside))
	assert_eq(WaterMouths.marsh_at(net, Vector2(SHORE_X - 300.0, 150.0)), 0.0)
	assert_eq(WaterMouths.marsh_at(net, beside), WaterMouths.marsh_at(net, beside), "deterministic")


func test_a_short_reach_between_two_lakes_keeps_its_middle() -> void:
	var water := _water()
	_add_reach(
		water, _line(Vector2(0, 0), Vector2(60, 0), 10.0), 9.0, WaterGeometry.ReachClass.CANAL
	)
	_add_lake(
		water,
		PackedVector2Array(
			[Vector2(-300, -200), Vector2(0, -200), Vector2(0, 200), Vector2(-300, 200)]
		)
	)
	_add_lake(
		water,
		PackedVector2Array(
			[Vector2(60, -200), Vector2(360, -200), Vector2(360, 200), Vector2(60, 200)]
		)
	)
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return FLAT)
	assert_eq(net.mouths.size(), 2)
	for mouth in net.mouths:
		assert_true(
			mouth.length_m <= 60.0 * WaterNetworkSettings.shipped().mouth_funnel_max_share + 0.5
		)
	assert_false(WaterGeom.inside(Vector2(30, 0), net.bodies[0].rings))
	assert_false(WaterGeom.inside(Vector2(30, 0), net.bodies[1].rings))


func test_the_lakes_stay_one_ring_and_the_build_is_deterministic() -> void:
	var a := _stream_into_lake()
	var b := _stream_into_lake()
	assert_eq(a.bodies[0].rings.size(), 1)
	assert_eq(a.bodies[0].rings[0], b.bodies[0].rings[0])
	assert_true(
		a.bodies[0].box.has_point(a.mouths[0].position - Vector2(a.mouths[0].length_m * 0.5, 0))
	)
	# The body index follows the bay.
	var inside := a.nearest_body(Vector2(SHORE_X - a.mouths[0].length_m * 0.3, 0), 0.5)
	assert_false(inside.is_empty())


func test_the_water_field_blends_the_colour_along_the_funnel_and_marks_the_marsh() -> void:
	var net := _stream_into_lake()
	var mouth := net.mouths[0]
	var field := WaterField.build(net, Rect2(Vector2(-100, -500), Vector2(1800, 1000)))
	var above := field.mouth_at(Vector2(SHORE_X - mouth.length_m - 12.0, 0))
	var middle := field.mouth_at(Vector2(SHORE_X - mouth.length_m * 0.5, 0))
	var lake := field.mouth_at(Vector2(SHORE_X + 12.0, 0))
	assert_true(above.x < 0.2, "river colour above the tip: %s" % above)
	assert_true(middle.x > above.x and middle.x < lake.x, "%s %s %s" % [above, middle, lake])
	assert_true(lake.x > 0.8 and lake.y > 0.5, "lake colour at the shore: %s" % lake)
	assert_true(field.mouth_at(Vector2(SHORE_X - 20.0, 20.0)).z > 0.5, "marsh beside the mouth")
	assert_eq(field.mouth_at(Vector2(200, 300)), Vector3.ZERO)


func test_the_marsh_is_bank_habitat_and_the_channel_stays_free_of_reeds() -> void:
	var net := _stream_into_lake()
	var mouth := net.mouths[0]
	var mpu := MapScale.metres_per_unit
	var rect := Rect2(Vector2(600, -300) / mpu, Vector2(800, 600) / mpu)
	var masks := VegetationMasks.build(rect, {"water": net})
	var beside := (mouth.marsh_centre + Vector2(0, mouth.mouth_half_m + 6.0)) / mpu
	assert_eq(masks.habitat_at(beside.x, beside.y), VegetationMasks.Habitat.BANK)
	var far := Vector2(700, 250) / mpu
	assert_true(masks.habitat_at(far.x, far.y) != VegetationMasks.Habitat.BANK)
	var water := _water()
	_add_reach(
		water, _line(Vector2(0, 0), Vector2(SHORE_X, 0), 25.0), 4.0, WaterGeometry.ReachClass.STREAM
	)
	_add_lake(
		water,
		PackedVector2Array(
			[
				Vector2(SHORE_X, -400),
				Vector2(SHORE_X + 600, -400),
				Vector2(SHORE_X + 600, 400),
				Vector2(SHORE_X, 400)
			]
		)
	)
	var settings := WaterTerrainSettings.shipped().duplicate() as WaterTerrainSettings
	settings.smoothing_m = 0.0
	var field := RenderHeightfield.from_dem(
		func(_p: Vector2) -> float: return FLAT + 0.5, Rect2(-200, -600, 2000, 1200), settings
	)
	var terrain := WaterTerrain.from_field(field, water, mpu, Vector2(1.0, 0.0), settings)
	var shore := ShoreField.build(terrain)
	var bay := Vector2(SHORE_X - 4.0, mouth.mouth_half_m * 0.6)
	assert_false(shore.sample(bay).is_empty(), "the bay's shallows are shore water")
	assert_true(shore.sample(Vector2(SHORE_X - mouth.length_m * 0.3, 0)).is_empty(), "channel open")


## A wide river into a lake whose shore runs obliquely to it (lake water lies beside the funnel,
## short of the shore line through the mouth).
func _river_into_oblique_lake() -> WaterNetwork:
	var water := _water()
	_add_reach(
		water, _line(Vector2(0, 0), Vector2(SHORE_X, 0), 25.0), 40.0, WaterGeometry.ReachClass.RIVER
	)
	_add_lake(
		water,
		PackedVector2Array(
			[
				Vector2(SHORE_X - 200, -800),
				Vector2(SHORE_X + 800, -800),
				Vector2(SHORE_X + 800, 800),
				Vector2(SHORE_X + 200, 800)
			]
		)
	)
	return WaterNetwork.build(water, func(_p: Vector2) -> float: return FLAT)


func test_a_wide_river_gets_a_bounded_funnel() -> void:
	var net := _river_into_oblique_lake()
	var mouth := net.mouths[0]
	var s := WaterNetworkSettings.shipped()
	assert_true(mouth.length_m <= s.mouth_funnel_max_m + 0.01, "%.0f" % mouth.length_m)
	assert_true(mouth.mouth_half_m <= mouth.tip_half_m + s.mouth_extra_max_m + 0.01)


func test_the_lake_beside_the_funnel_keeps_its_colour() -> void:
	var net := _river_into_oblique_lake()
	var mouth := net.mouths[0]
	var field := WaterField.build(net, Rect2(Vector2(-100, -900), Vector2(2000, 1800)))
	# Lake water short of the shore line through the mouth, well off the funnel.
	var worst := 1.0
	for y in range(-160, -40, 8):
		var p := Vector2(SHORE_X - 20.0, float(y))
		if not WaterGeom.inside(p, net.bodies[0].rings):
			continue
		var m := field.mouth_at(p)
		var share := lerpf(1.0, m.x, clampf(m.y, 0.0, 1.0))
		if WaterGeom.inside(p, net.bodies[0].rings) and absf(p.y) > mouth.mouth_half_m + 10.0:
			worst = minf(worst, share)
	assert_true(worst > 0.95, "lake colour beside the funnel: %.2f" % worst)


## A stream into lake A beside which another lake B (a different level) lies where the bay and its
## rounding would reach.
func _mouth_beside_another_lake() -> WaterNetwork:
	var water := _water()
	_add_reach(
		water, _line(Vector2(0, 0), Vector2(SHORE_X, 0), 25.0), 6.0, WaterGeometry.ReachClass.STREAM
	)
	_add_lake(
		water,
		PackedVector2Array(
			[
				Vector2(SHORE_X, -400),
				Vector2(SHORE_X + 600, -400),
				Vector2(SHORE_X + 600, 400),
				Vector2(SHORE_X, 400)
			]
		)
	)
	_add_lake(
		water,
		PackedVector2Array(
			[
				Vector2(SHORE_X - 300, 6),
				Vector2(SHORE_X - 2, 6),
				Vector2(SHORE_X - 2, 300),
				Vector2(SHORE_X - 300, 300)
			]
		)
	)
	water.polygon_levels[1] = FLAT - 1.5
	return WaterNetwork.build(water, func(_p: Vector2) -> float: return FLAT + 1.0)


func test_a_bay_never_reaches_into_another_lake() -> void:
	var net := _mouth_beside_another_lake()
	assert_true(net.mouths.size() >= 1)
	var a := -1
	var b := -1
	for i in net.bodies.size():
		if net.bodies[i].box.has_point(Vector2(SHORE_X + 300, 0)):
			a = i
		else:
			b = i
	var overlap := 0
	for x in range(int(SHORE_X) - 80, int(SHORE_X), 2):
		for y in range(8, 80, 2):
			var p := Vector2(x, y)
			if (
				WaterGeom.inside(p, net.bodies[b].rings)
				and WaterGeom.inside(p, net.bodies[a].rings)
			):
				overlap += 1
	assert_eq(overlap, 0, "points of lake B inside lake A's bay")


func test_the_ground_in_any_lake_lies_below_its_level_where_lakes_touch() -> void:
	var water := _water()
	_add_reach(
		water, _line(Vector2(0, 0), Vector2(SHORE_X, 0), 25.0), 6.0, WaterGeometry.ReachClass.STREAM
	)
	var ring_a := PackedVector2Array(
		[
			Vector2(SHORE_X, -400),
			Vector2(SHORE_X + 600, -400),
			Vector2(SHORE_X + 600, 400),
			Vector2(SHORE_X, 400)
		]
	)
	# Lake B overlaps lake A's west edge (as data sometimes does) and lies lower.
	var ring_b := PackedVector2Array(
		[
			Vector2(SHORE_X - 300, 6),
			Vector2(SHORE_X + 20, 6),
			Vector2(SHORE_X + 20, 300),
			Vector2(SHORE_X - 300, 300)
		]
	)
	_add_lake(water, ring_a)
	_add_lake(water, ring_b)
	water.polygon_levels[1] = FLAT - 1.5
	var settings := WaterTerrainSettings.shipped().duplicate() as WaterTerrainSettings
	settings.smoothing_m = 0.0
	var field := RenderHeightfield.from_dem(
		func(_p: Vector2) -> float: return FLAT + 1.0, Rect2(-200, -600, 2000, 1200), settings
	)
	var terrain := WaterTerrain.from_field(
		field, water, MapScale.metres_per_unit, Vector2(1.0, 0.0), settings
	)
	var net := terrain.network
	var above := 0
	for x in range(int(SHORE_X) - 60, int(SHORE_X) + 60, 3):
		for y in range(-60, 120, 3):
			var p := Vector2(x, y)
			for body in net.bodies:
				if _deep_inside(p, body.rings) and terrain.height_m(p) > body.level + 0.01:
					above += 1
	assert_eq(above, 0, "ground above the water inside a lake")


## `p` and the points 1 m round it lie in `rings` (not on a shore line).
static func _deep_inside(p: Vector2, rings: Array[PackedVector2Array]) -> bool:
	for d in [Vector2.ZERO, Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		if not WaterGeom.inside(p + d, rings):
			return false
	return true


## Playtest 35, 40: a river area of the data wider than (or off) its reach had its bed carved but
## no water drawn beside the reach's strip. The field paints a river area's whole inside as river.
func test_a_river_area_is_river_water_beyond_its_reach() -> void:
	var water := _water()
	_add_reach(
		water, _line(Vector2(0, 0), Vector2(800, 0), 25.0), 20.0, WaterGeometry.ReachClass.RIVER
	)
	var area := PackedVector2Array(
		[Vector2(100, -10), Vector2(700, -10), Vector2(700, 40), Vector2(100, 40)]
	)
	water.polygon_ids.append(water.polygon_count() + 1)
	water.polygon_kinds.append(WaterGeometry.PolygonKind.RIVER)
	water.polygon_levels.append(FLAT)
	water.polygon_level_sources.append(WaterGeometry.LevelSource.TAG)
	water.polygon_ring_counts.append(1)
	water.ring_sizes.append(area.size())
	water.ring_points.append_array(area)
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return FLAT + 1.0)
	var field := WaterField.build(net, Rect2(Vector2(-100, -200), Vector2(1000, 400)))
	assert_true(field.distance_at(Vector2(400, 30), 0) < -1.0, "inside the area, off the reach")
	assert_true(field.distance_at(Vector2(400, 0), 0) < -1.0, "on the reach")
	assert_true(field.distance_at(Vector2(400, 80), 0) > 1.0, "land beyond the area")


## Playtest 35, 40 (not a mouth): a lake's edges are indexed in the cells their bounding box,
## grown by the shore band, touches, so a long straight diagonal shore of another lake lands in
## cells deep inside this one. There only that far edge was weighed and the ground was the raw DEM
## (a block standing out of the water).
func test_the_deep_inside_of_a_lake_is_its_bed_under_another_lakes_long_shore() -> void:
	var water := _water()
	_add_lake(
		water,
		PackedVector2Array([Vector2(0, 0), Vector2(600, 0), Vector2(600, 600), Vector2(0, 600)])
	)
	# Lake B north-west of A behind a long straight diagonal shore y = x + 640.
	_add_lake(
		water,
		PackedVector2Array(
			[Vector2(-340, 300), Vector2(300, 940), Vector2(260, 980), Vector2(-380, 340)]
		)
	)
	water.polygon_levels[1] = FLAT + 2.0
	var settings := WaterTerrainSettings.shipped().duplicate() as WaterTerrainSettings
	settings.smoothing_m = 0.0
	var field := RenderHeightfield.from_dem(
		func(_p: Vector2) -> float: return FLAT + 4.0, Rect2(-500, -200, 1300, 1300), settings
	)
	var terrain := WaterTerrain.from_field(
		field, water, MapScale.metres_per_unit, Vector2(1.0, 0.0), settings
	)
	var above := 0
	for x in range(60, 540, 10):
		for y in range(60, 540, 10):
			if terrain.height_m(Vector2(x, y)) > FLAT + 0.01:
				above += 1
	assert_eq(above, 0, "ground above lake A's water deep inside it")
