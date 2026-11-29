extends TestCase
## River shape (TASK-223j, ADR 0034 decisions 1, 2, 4): width from the upstream length (never
## narrower downstream, clamped by class, measured widths win), natural variation and bends that
## never move the centre line, tributaries that flare and end at the bank, lake mouths that flare.

const FLAT := 100.0


func _water() -> WaterGeometry:
	return WaterGeometry.new()


func _add_reach(
	water: WaterGeometry,
	points: PackedVector2Array,
	width: float,
	source: int,
	reach_class: int = WaterGeometry.ReachClass.RIVER,
	id: int = -1
) -> void:
	water.reach_ids.append(id if id >= 0 else water.reach_count() + 1)
	water.reach_starts.append(0)
	water.reach_sizes.append(points.size())
	water.reach_classes.append(reach_class)
	water.reach_flags.append(0)
	water.reach_names.append("")
	for p in points:
		water.reach_points.append(p)
		water.reach_widths.append(width)
		water.reach_width_sources.append(source)


func _add_lake(water: WaterGeometry, ring: PackedVector2Array, level: float) -> void:
	water.polygon_ids.append(water.polygon_count() + 1)
	water.polygon_kinds.append(WaterGeometry.PolygonKind.STILL)
	water.polygon_levels.append(level)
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


func _build(water: WaterGeometry) -> WaterNetwork:
	return WaterNetwork.build(water, func(_p: Vector2) -> float: return FLAT)


func _default(water: WaterGeometry, points: PackedVector2Array, reach_class: int, id := -1) -> void:
	_add_reach(water, points, 8.0, WaterGeometry.WidthSource.CLASS_DEFAULT, reach_class, id)


func test_the_hack_table_is_data_and_never_narrower_downstream() -> void:
	var s := WaterNetworkSettings.shipped()
	assert_eq(s.problem(), "")
	for reach_class in WaterNetworkSettings.CLASS_COUNT:
		var last := 0.0
		for k in 60:
			var width := s.hack_width(k * 3000.0, reach_class)
			assert_true(width >= last - 1e-5, "class %d at %d" % [reach_class, k])
			assert_true(width >= s.class_min_width_m[reach_class] - 1e-5)
			assert_true(width <= s.class_max_width_m[reach_class] + 1e-5)
			last = width
	assert_true(s.hack_width(0.0, WaterGeometry.ReachClass.RIVER) < 5.0, "small at the source")
	assert_true(s.hack_width(60000.0, WaterGeometry.ReachClass.RIVER) > 12.0, "wide far down")
	assert_eq(s.hack_width(50000.0, WaterGeometry.ReachClass.DITCH), 2.0, "a ditch is a ditch")


func test_a_default_width_grows_with_the_upstream_length() -> void:
	var water := _water()
	_default(water, _line(Vector2.ZERO, Vector2(30000, 0), 100.0), WaterGeometry.ReachClass.RIVER)
	var reach := _build(water).reaches[0]
	var s := WaterNetworkSettings.shipped()
	var share := s.variation_share
	var n := reach.points.size()
	for i in n:
		var base := s.hack_width(reach.along[i], WaterGeometry.ReachClass.RIVER)
		assert_true(reach.width[i] >= base * (1.0 - share) - 1e-3, "not below noise at %d" % i)
		assert_true(reach.width[i] <= base * (1.0 + share) + 1e-3, "not above noise at %d" % i)
	assert_true(reach.width[n - 1] > reach.width[2] * 1.5, "wider downstream")


func test_a_measured_width_always_wins() -> void:
	var water := _water()
	_add_reach(
		water, _line(Vector2.ZERO, Vector2(3000, 0), 100.0), 13.0, WaterGeometry.WidthSource.TAG
	)
	var reach := _build(water).reaches[0]
	for w in reach.width:
		assert_eq(w, 13.0)


func test_a_tributary_makes_the_main_river_wider_below_the_join() -> void:
	var water := _water()
	_default(water, _line(Vector2(0, 0), Vector2(6000, 0), 100.0), WaterGeometry.ReachClass.RIVER)
	_default(
		water, _line(Vector2(3000, 8000), Vector2(3000, 0), 100.0), WaterGeometry.ReachClass.RIVER
	)
	var net := _build(water)
	var main := net.reaches[0]
	var s := WaterNetworkSettings.shipped()
	var above := WaterWidths.upstream_lengths(net, 0, WaterWidths._links(net, s), {}, s)
	assert_true(above[above.size() - 1] > 6000.0 + 7000.0, "the tributary counts")
	var before := 0.0
	var after := 0.0
	for i in main.points.size():
		if absf(main.along[i] - 2000.0) < 1.0:
			before = s.hack_width(above[i], WaterGeometry.ReachClass.RIVER)
		if absf(main.along[i] - 5000.0) < 1.0:
			after = s.hack_width(above[i], WaterGeometry.ReachClass.RIVER)
	assert_true(after > before + 1.0, "%.1f above, %.1f below the join" % [before, after])


func test_the_variation_is_deterministic_and_bounded() -> void:
	for k in 200:
		var v := WaterWidths.noise(7, k * 13.7, 180.0)
		assert_true(v >= -1.0 and v <= 1.0)
		assert_eq(v, WaterWidths.noise(7, k * 13.7, 180.0))
	assert_true(WaterWidths.noise(7, 50.0, 180.0) != WaterWidths.noise(8, 50.0, 180.0))
	var low := 1.0
	var high := -1.0
	for k in 400:
		var v := WaterWidths.noise(3, k * 5.0, 180.0)
		low = minf(low, v)
		high = maxf(high, v)
	assert_true(low < -0.5 and high > 0.5, "it varies: %.2f .. %.2f" % [low, high])


func test_the_centre_line_is_never_moved_on_a_straight_reach() -> void:
	var water := _water()
	var line := _line(Vector2.ZERO, Vector2(2000, 0), 50.0)
	_default(water, line, WaterGeometry.ReachClass.RIVER)
	var reach := _build(water).reaches[0]
	assert_eq(reach.points.size(), line.size())
	for i in line.size():
		assert_eq(reach.points[i], line[i])


func test_a_bend_is_wider_by_at_most_the_bend_share() -> void:
	var water := _water()
	var points := PackedVector2Array()
	for i in 41:
		var a := PI * float(i) / 40.0
		points.append(Vector2(sin(a) * 120.0, cos(a) * 120.0 + 120.0))
	_default(water, points, WaterGeometry.ReachClass.STREAM)
	var reach := _build(water).reaches[0]
	var s := WaterNetworkSettings.shipped()
	var widest := 0.0
	for i in reach.points.size():
		var base := s.hack_width(reach.along[i], WaterGeometry.ReachClass.STREAM)
		widest = maxf(widest, reach.width[i] / base)
		assert_true(reach.width[i] <= base * (1.0 + s.variation_share) * 1.2 + 1e-3)
	assert_true(widest > 1.05 or WaterWidths.noise(1, 0.0, 180.0) < 0.0, "bend widening")


func test_a_ditch_keeps_its_width() -> void:
	var water := _water()
	_default(water, _line(Vector2.ZERO, Vector2(900, 100), 30.0), WaterGeometry.ReachClass.DITCH)
	for w in _build(water).reaches[0].width:
		assert_eq(w, 2.0)


func test_a_tributary_ends_at_the_bank_and_flares() -> void:
	var water := _water()
	_add_reach(
		water, _line(Vector2(0, 0), Vector2(1000, 0), 50.0), 20.0, WaterGeometry.WidthSource.TAG
	)
	_add_reach(
		water, _line(Vector2(500, 300), Vector2(500, 0), 50.0), 6.0, WaterGeometry.WidthSource.TAG
	)
	var net := _build(water)
	var trib := net.reaches[1]
	var end := trib.points[trib.points.size() - 1]
	assert_true(end.y >= 10.0 - 0.01, "ends at the bank (z %.2f), not the centre line" % end.y)
	assert_true(end.y <= 15.0, "still joined (z %.2f)" % end.y)
	var s := WaterNetworkSettings.shipped()
	assert_true(trib.width[trib.width.size() - 1] > 6.0 * (1.0 + s.confluence_flare_share) - 0.01)
	var flare_start := 0.0
	for i in trib.points.size():
		if trib.width[i] < 6.001:
			flare_start = trib.length() - trib.along[i]
	assert_true(absf(flare_start - 2.0 * 6.0) < 6.0, "flares over ~2 widths: %.1f" % flare_start)
	assert_true(absf(net.junctions[0].position.y - end.y) < 1e-3, "junction follows the end")
	assert_true(end.distance_to(Vector2(500, 0)) <= s.join_m, "within the join distance")
	assert_true(absf(trib.surface[trib.surface.size() - 1] - net.junctions[0].level) < 1e-4)
	var saved := MapScale.metres_per_unit
	MapScale.metres_per_unit = 1.0
	for v in WaterValidator.check(net.to_sample(1.0)):
		assert_true(
			not (v["rule"] in [&"junction_step", &"orphan_end", &"width_jump", &"surface_rises"]),
			str(v["rule"])
		)
	MapScale.metres_per_unit = saved


func test_one_water_layer_over_the_junction() -> void:
	var water := _water()
	_add_reach(
		water, _line(Vector2(0, 0), Vector2(1000, 0), 50.0), 20.0, WaterGeometry.WidthSource.TAG
	)
	_add_reach(
		water, _line(Vector2(500, 300), Vector2(600, 0), 50.0), 6.0, WaterGeometry.WidthSource.TAG
	)
	var net := _build(water)
	var layers := 0
	for ix in 120:
		for iz in 60:
			var p := Vector2(440.0 + ix, -30.0 + iz)
			var count := 0
			for reach in net.reaches:
				for i in reach.points.size() - 1:
					if Geometry2D.is_point_in_polygon(p, net._channel_quad(reach, i)):
						count += 1
						break
			layers = maxi(layers, count)
	assert_eq(layers, 1, "no point lies in two reach channels")


func test_a_chain_continuation_keeps_going_wider() -> void:
	var water := _water()
	_default(water, _line(Vector2(0, 0), Vector2(5000, 0), 100.0), WaterGeometry.ReachClass.RIVER)
	_default(
		water, _line(Vector2(5000, 0), Vector2(30000, 0), 100.0), WaterGeometry.ReachClass.RIVER
	)
	var net := _build(water)
	var s := WaterNetworkSettings.shipped()
	var up := WaterWidths.upstream_lengths(net, 1, WaterWidths._links(net, s), {}, s)
	assert_true(up[0] >= 5000.0 - 1.0, "the second reach starts with the first one's length")


func test_a_lake_mouth_flares_over_three_widths() -> void:
	var water := _water()
	_add_reach(
		water, _line(Vector2(0, 0), Vector2(1000, 0), 50.0), 8.0, WaterGeometry.WidthSource.TAG
	)
	_add_lake(
		water,
		PackedVector2Array(
			[Vector2(1010, -200), Vector2(1400, -200), Vector2(1400, 200), Vector2(1010, 200)]
		),
		FLAT
	)
	var net := _build(water)
	var reach := net.reaches[0]
	var n := reach.points.size()
	var s := WaterNetworkSettings.shipped()
	assert_eq(net.junctions[0].kind, WaterNetwork.JunctionKind.INFLOW)
	assert_true(absf(reach.width[n - 1] - 8.0 * (1.0 + s.lake_flare_share)) < 0.05)
	assert_eq(reach.width[0], 8.0)
	var from := 0.0
	for i in n:
		if reach.width[i] < 8.001:
			from = reach.length() - reach.along[i]
	assert_true(absf(from - 24.0) < 8.0, "flares over ~3 widths: %.1f" % from)


func test_suwalki_widths_grow_and_the_width_rules_stay_clean() -> void:
	var map := load("res://data/maps/suwalki.tres") as ImportedMap
	var dem := HexDem.new(map.to_grid(), map.metres_per_world_unit())
	var net := WaterNetwork.build(map.water, dem.height_at)
	var saved := MapScale.metres_per_unit
	MapScale.metres_per_unit = map.metres_per_world_unit()
	var bad := 0
	for v in WaterValidator.check(net.to_sample(map.metres_per_world_unit())):
		if v["rule"] == &"width_jump":
			bad += 1
	MapScale.metres_per_unit = saved
	assert_eq(bad, 0, "width_jump")
	var narrow := 0.0
	var wide := 0.0
	for reach in net.reaches:
		if reach.reach_class == WaterGeometry.ReachClass.RIVER and reach.length() > 3000.0:
			narrow = reach.width[1]
			wide = maxf(wide, reach.width[reach.width.size() - 2])
	assert_true(wide > narrow, "a long river is wider downstream than at its source")


func test_the_variation_has_no_seam_at_a_chain_continuation() -> void:
	var water := _water()
	for id in [3, 11, 40]:
		water = _water()
		_default(
			water, _line(Vector2(0, 0), Vector2(5000, 0), 100.0), WaterGeometry.ReachClass.RIVER, id
		)
		_default(
			water,
			_line(Vector2(5000, 0), Vector2(9000, 0), 100.0),
			WaterGeometry.ReachClass.RIVER,
			id + 1
		)
		var net := _build(water)
		var first := net.reaches[0]
		var second := net.reaches[1]
		var a := first.width[first.width.size() - 1]
		var b := second.width[0]
		var ratio := maxf(a, b) / minf(a, b)
		assert_true(ratio < 1.1, "seam %.2f for id %d (%.2f vs %.2f)" % [ratio, id, a, b])


func test_widths_stay_inside_the_class_range() -> void:
	var s := WaterNetworkSettings.shipped()
	var water := _water()
	_default(water, _line(Vector2.ZERO, Vector2(3000, 0), 50.0), WaterGeometry.ReachClass.STREAM)
	for w in _build(water).reaches[0].width:
		assert_true(w >= s.class_min_width_m[0] - 1e-4 and w <= s.class_max_width_m[0] + 1e-4)


func test_a_second_reach_ending_at_a_continued_start_counts_as_a_tributary() -> void:
	var water := _water()
	_default(water, _line(Vector2(0, 0), Vector2(2000, 0), 100.0), WaterGeometry.ReachClass.RIVER)
	_default(
		water, _line(Vector2(2000, 0), Vector2(6000, 0), 100.0), WaterGeometry.ReachClass.RIVER
	)
	_default(
		water, _line(Vector2(2000, 3000), Vector2(2002, 0), 100.0), WaterGeometry.ReachClass.RIVER
	)
	var net := _build(water)
	var s := WaterNetworkSettings.shipped()
	var links := WaterWidths._links(net, s)
	var counted := 0
	for r in net.reaches.size():
		counted += (
			(links["tributaries"].get(r, []) as Array).size()
			+ (1 if links["continues"].has(r) else 0)
		)
	assert_eq(counted, 2, "both the continuation and the late tributary are upstream links")


func test_a_river_clipped_by_the_area_edge_is_not_a_dead_end() -> void:
	var net := WaterNetwork.new()
	var reach := WaterNetwork.Reach.new()
	reach.reach_class = WaterGeometry.ReachClass.STREAM
	reach.points = PackedVector2Array([Vector2(0, 0), Vector2(100, 0)])
	reach.along = PackedFloat32Array([0.0, 100.0])
	net.reaches.append(reach)
	assert_true(WaterSurfaces.ends_dead(net, 0), "no area: a dead end")
	assert_false(WaterSurfaces.ends_dead(net, 0, Rect2(-50, -50, 150, 100)), "cut by the edge")
	assert_true(WaterSurfaces.ends_dead(net, 0, Rect2(-500, -500, 1000, 1000)), "inside the area")
	reach.reach_class = WaterGeometry.ReachClass.RIVER
	assert_false(
		WaterSurfaces.ends_dead(net, 0, Rect2(-500, -500, 1000, 1000)), "rivers never taper"
	)
