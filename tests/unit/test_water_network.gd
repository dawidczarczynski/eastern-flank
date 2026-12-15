# gdlint: disable=max-public-methods
extends TestCase
## WaterNetwork (TASK-223c, ADR 0034 decisions 1, 2, 5): surface profiles that never rise and meet
## lakes and main rivers at one level, bed depth from the table, cut / low banks by curvature, the
## queries, determinism, and WaterValidator's surface rules at zero on the Suwalki data.

const SURFACE_RULES: Array[StringName] = [
	&"surface_rises", &"junction_step", &"lake_step", &"steep_water", &"orphan_end"
]


func _water() -> WaterGeometry:
	return WaterGeometry.new()


func _add_reach(
	water: WaterGeometry, points: PackedVector2Array, width: float = 10.0, id: int = -1
) -> void:
	water.reach_ids.append(id if id >= 0 else water.reach_count() + 1)
	water.reach_starts.append(0)
	water.reach_sizes.append(points.size())
	water.reach_classes.append(WaterGeometry.ReachClass.RIVER)
	water.reach_flags.append(0)
	water.reach_names.append("")
	for p in points:
		water.reach_points.append(p)
		water.reach_widths.append(width)
		water.reach_width_sources.append(WaterGeometry.WidthSource.TAG)


func _add_lake(
	water: WaterGeometry,
	rings: Array[PackedVector2Array],
	level: float,
	kind: int = WaterGeometry.PolygonKind.STILL
) -> void:
	water.polygon_ids.append(water.polygon_count() + 1)
	water.polygon_kinds.append(kind)
	water.polygon_levels.append(level)
	water.polygon_level_sources.append(WaterGeometry.LevelSource.TAG)
	water.polygon_ring_counts.append(rings.size())
	for ring in rings:
		water.ring_sizes.append(ring.size())
		water.ring_points.append_array(ring)


static func _line(from: Vector2, to: Vector2, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var count := maxi(1, ceili(from.distance_to(to) / step))
	for i in count + 1:
		out.append(from.lerp(to, float(i) / count))
	return out


static func _square(centre: Vector2, half: float) -> PackedVector2Array:
	return PackedVector2Array(
		[
			centre + Vector2(-half, -half),
			centre + Vector2(-half, half),
			centre + Vector2(half, half),
			centre + Vector2(half, -half),
		]
	)


func _assert_never_rises(reach: WaterNetwork.Reach, gradient: float) -> void:
	for i in range(1, reach.points.size()):
		var drop := reach.surface[i - 1] - reach.surface[i]
		assert_true(drop >= -1e-4, "rises at %d by %.3f" % [i, -drop])
		var run := reach.along[i] - reach.along[i - 1]
		assert_true(drop <= gradient * run + 1e-3, "steep at %d: %.4f" % [i, drop / run])


func _surface_violations(net: WaterNetwork, metres_per_unit: float) -> Dictionary:
	var counts := {}
	for rule in SURFACE_RULES:
		counts[rule] = 0
	var saved := MapScale.metres_per_unit
	MapScale.metres_per_unit = metres_per_unit
	for v in WaterValidator.check(net.to_sample(metres_per_unit)):
		if counts.has(v["rule"]):
			counts[v["rule"]] += 1
	MapScale.metres_per_unit = saved
	return counts


func test_the_bed_depth_table_is_data() -> void:
	var s := WaterNetworkSettings.shipped()
	assert_true(s != null)
	assert_eq(s.problem(), "")
	assert_true(s.bed_depth(1.0) >= 0.5 and s.bed_depth(1.0) <= 1.0)
	assert_eq(s.bed_depth(60.0), 4.0)
	assert_eq(s.bed_depth(200.0), 4.0)
	assert_true(s.bed_depth(20.0) > s.bed_depth(10.0))


func test_a_reach_gets_bed_depth_by_width() -> void:
	var water := _water()
	_add_reach(water, _line(Vector2.ZERO, Vector2(1000, 0), 50.0), 60.0)
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return 100.0)
	assert_eq(net.reaches.size(), 1)
	assert_true(absf(net.reaches[0].bed_depth[3] - 4.0) < 1e-4)


func test_the_surface_never_rises_over_a_bumpy_valley() -> void:
	var water := _water()
	_add_reach(water, _line(Vector2.ZERO, Vector2(3000, 0), 20.0))
	var dem := func(p: Vector2) -> float: return 100.0 - 0.002 * p.x + 6.0 * sin(p.x / 300.0)
	var net := WaterNetwork.build(water, dem)
	var reach := net.reaches[0]
	_assert_never_rises(reach, WaterNetworkSettings.shipped().max_gradient)
	assert_true(reach.surface[0] > reach.surface[reach.points.size() - 1] + 1.0)


func test_the_surface_is_smoothed_over_short_noise() -> void:
	var water := _water()
	_add_reach(water, _line(Vector2.ZERO, Vector2(2000, 0), 10.0))
	var dem := func(p: Vector2) -> float: return 100.0 + 2.0 * sin(p.x * TAU / 50.0)
	var reach := WaterNetwork.build(water, dem).reaches[0]
	var low := INF
	var high := -INF
	for h in reach.surface:
		low = minf(low, h)
		high = maxf(high, h)
	assert_true(high - low < 0.5, "range %.2f" % (high - low))


func test_an_inflow_meets_the_lake_level() -> void:
	var water := _water()
	_add_reach(water, _line(Vector2.ZERO, Vector2(1000, 0), 50.0))
	_add_lake(water, [_square(Vector2(1200, 0), 190.0)], 95.0)
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return 100.0)
	var reach := net.reaches[0]
	assert_true(absf(reach.surface[reach.points.size() - 1] - 95.0) < 1e-4)
	_assert_never_rises(reach, WaterNetworkSettings.shipped().max_gradient)
	assert_eq(net.junctions.size(), 1)
	assert_eq(net.junctions[0].kind, WaterNetwork.JunctionKind.INFLOW)


func test_an_outflow_leaves_at_the_lake_level() -> void:
	var water := _water()
	_add_lake(water, [_square(Vector2(-200, 0), 150.0)], 104.0)
	_add_reach(water, _line(Vector2(-100, 0), Vector2(2000, 0), 50.0))
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return 100.0)
	var reach := net.reaches[0]
	assert_true(absf(reach.surface[0] - 104.0) < 1e-4)
	assert_true(absf(reach.surface[reach.points.size() - 1] - 100.0) < 1e-4)
	_assert_never_rises(reach, WaterNetworkSettings.shipped().max_gradient)


func test_a_tributary_meets_the_main_river_at_its_level() -> void:
	var water := _water()
	# The tributary comes first in the data: the main river must still be solved before it.
	_add_reach(water, _line(Vector2(1000, -1500), Vector2(1000, 0), 50.0), 5.0)
	_add_reach(water, _line(Vector2.ZERO, Vector2(3000, 0), 50.0), 30.0)
	# The valley falls east; the tributary's own ground is 3 m lower than the main at the mouth.
	var dem := func(p: Vector2) -> float:
		return 100.0 - 0.004 * p.x + (-3.0 if p.y < -20.0 and p.y > -400.0 else 0.0)
	var net := WaterNetwork.build(water, dem)
	var tributary := net.reaches[0]
	var main := net.reaches[1]
	var at := net.nearest_reach(Vector2(1000, 0), 1.0, 0)
	assert_eq(int(at["reach"]), 1)
	var mouth := tributary.surface[tributary.points.size() - 1]
	assert_true(absf(mouth - float(at["surface"])) < 1e-4, "%.3f vs %.3f" % [mouth, at["surface"]])
	_assert_never_rises(tributary, WaterNetworkSettings.shipped().max_gradient)
	_assert_never_rises(main, WaterNetworkSettings.shipped().max_gradient)
	var confluence := 0
	for j in net.junctions:
		if j.kind == WaterNetwork.JunctionKind.CONFLUENCE and j.reach == 0 and j.other == 1:
			confluence += 1
	assert_eq(confluence, 1)


func test_a_lake_below_a_river_is_never_higher_than_the_lake_above() -> void:
	var water := _water()
	_add_lake(water, [_square(Vector2(-200, 0), 150.0)], 100.0)
	_add_lake(water, [_square(Vector2(1200, 0), 150.0)], 103.0)
	_add_reach(water, _line(Vector2(-100, 0), Vector2(1100, 0), 50.0))
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return 101.0)
	assert_eq(net.adjusted_lakes, 1)
	assert_true(absf(net.bodies[1].level - 100.0) < 1e-4)
	_assert_never_rises(net.reaches[0], 1.0)


func test_a_lake_far_below_a_short_link_is_raised_to_the_gradient() -> void:
	var water := _water()
	_add_lake(water, [_square(Vector2(-200, 0), 140.0)], 100.0)
	_add_lake(water, [_square(Vector2(345, 0), 140.0)], 90.0)
	# The reach is split at the shores (TASK-223h): the link runs from x = -60 to 205.
	_add_reach(water, _line(Vector2(-300, 0), Vector2(400, 0), 50.0))
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return 95.0)
	var gradient := WaterNetworkSettings.shipped().max_gradient
	assert_eq(net.adjusted_lakes, 1)
	assert_true(absf(net.bodies[1].level - (100.0 - gradient * 265.0)) < 1e-3)
	_assert_never_rises(net.reaches[0], gradient)


# --- TASK-223h: rivers join lakes ------------------------------------------------------------


func _junctions_of(
	net: WaterNetwork, kind: WaterNetwork.JunctionKind
) -> Array[WaterNetwork.Junction]:
	var out: Array[WaterNetwork.Junction] = []
	for j in net.junctions:
		if j.kind == kind:
			out.append(j)
	return out


func _last(reach: WaterNetwork.Reach) -> Vector2:
	return reach.points[reach.points.size() - 1]


func test_the_lake_snap_distance_is_data() -> void:
	var s := WaterNetworkSettings.shipped()
	assert_eq(s.lake_snap_m, 100.0)
	assert_eq(s.lake_snap_m, WaterValidator.LAKE_SNAP_M)


func test_an_end_short_of_a_lake_is_extended_along_its_direction() -> void:
	var water := _water()
	_add_reach(water, _line(Vector2.ZERO, Vector2(1000, 0), 50.0))
	# The shore is 80 m ahead: beyond lake_probe_m, within lake_snap_m.
	_add_lake(water, [_square(Vector2(1250, 0), 170.0)], 95.0)
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return 100.0)
	var reach := net.reaches[0]
	assert_true(_last(reach).distance_to(Vector2(1080, 0)) < 0.5, str(_last(reach)))
	assert_true(absf(reach.surface[reach.points.size() - 1] - 95.0) < 1e-4)
	assert_true(absf(reach.length() - 1080.0) < 0.5)
	var inflows := _junctions_of(net, WaterNetwork.JunctionKind.INFLOW)
	assert_eq(inflows.size(), 1)
	assert_eq(inflows[0].other, 0)
	assert_true(absf(inflows[0].level - 95.0) < 1e-4)
	assert_eq(_surface_violations(net, MapScale.DEFAULT_METRES_PER_UNIT)[&"orphan_end"], 0)


func test_an_end_beside_a_lake_takes_the_shortest_path_to_the_shore() -> void:
	var water := _water()
	_add_reach(water, _line(Vector2.ZERO, Vector2(1000, 0), 50.0))
	# Straight ahead misses the lake; its shore is 90 m to the side (z = 90).
	_add_lake(water, [_square(Vector2(1000, 150), 60.0)], 95.0)
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return 100.0)
	var reach := net.reaches[0]
	assert_true(_last(reach).distance_to(Vector2(1000, 90)) < 0.5, str(_last(reach)))
	assert_true(absf(reach.surface[reach.points.size() - 1] - 95.0) < 1e-4)
	assert_eq(_junctions_of(net, WaterNetwork.JunctionKind.INFLOW).size(), 1)


func test_a_start_short_of_a_lake_becomes_an_outflow_at_its_level() -> void:
	var water := _water()
	_add_lake(water, [_square(Vector2(-250, 0), 170.0)], 104.0)
	_add_reach(water, _line(Vector2.ZERO, Vector2(2000, 0), 50.0))
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return 100.0)
	var reach := net.reaches[0]
	assert_true(reach.points[0].distance_to(Vector2(-80, 0)) < 0.5, str(reach.points[0]))
	assert_true(absf(reach.surface[0] - 104.0) < 1e-4)
	var outflows := _junctions_of(net, WaterNetwork.JunctionKind.OUTFLOW)
	assert_eq(outflows.size(), 1)
	assert_true(outflows[0].at_start)
	_assert_never_rises(reach, WaterNetworkSettings.shipped().max_gradient)


func test_an_end_farther_than_lake_snap_m_is_left_alone() -> void:
	var water := _water()
	_add_reach(water, _line(Vector2.ZERO, Vector2(1000, 0), 50.0))
	_add_lake(water, [_square(Vector2(1300, 0), 170.0)], 95.0)  # shore 130 m ahead
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return 100.0)
	assert_eq(_last(net.reaches[0]), Vector2(1000, 0))
	assert_eq(net.junctions.size(), 0)


func test_a_confluence_wins_over_a_lake_nearby() -> void:
	var water := _water()
	_add_reach(water, _line(Vector2(1000, -1000), Vector2(1000, 0), 50.0), 5.0)
	_add_reach(water, _line(Vector2.ZERO, Vector2(3000, 0), 50.0), 30.0)
	_add_lake(water, [_square(Vector2(1000, 120), 50.0)], 90.0)  # shore 70 m past the mouth
	var net := WaterNetwork.build(water, func(p: Vector2) -> float: return 100.0 - 0.002 * p.x)
	# The tributary ends at the main river's bank (TASK-223j), still within the join distance.
	assert_true(_last(net.reaches[0]).distance_to(Vector2(1000, 0)) <= 15.0)
	assert_eq(_junctions_of(net, WaterNetwork.JunctionKind.INFLOW).size(), 0)
	assert_eq(_junctions_of(net, WaterNetwork.JunctionKind.CONFLUENCE).size(), 1)


func test_a_reach_across_a_lake_is_split_at_the_shores() -> void:
	var lake := _square(Vector2(1000, 0), 200.0)
	# With a vertex inside the lake, and as one straight segment across it.
	for step: float in [500.0, 2000.0]:
		var water := _water()
		_add_lake(water, [lake], 95.0)
		_add_reach(water, _line(Vector2.ZERO, Vector2(2000, 0), step))
		var net := WaterNetwork.build(water, func(p: Vector2) -> float: return 100.0 - 0.002 * p.x)
		assert_eq(net.reaches.size(), 2, "step %.0f" % step)
		var up := net.reaches[0]
		var down := net.reaches[1]
		assert_true(_last(up).distance_to(Vector2(800, 0)) < 0.01, str(_last(up)))
		assert_true(down.points[0].distance_to(Vector2(1200, 0)) < 0.01, str(down.points[0]))
		assert_true(absf(up.surface[up.points.size() - 1] - 95.0) < 1e-4)
		assert_true(absf(down.surface[0] - 95.0) < 1e-4)
		for r in net.reaches.size():
			var reach := net.reaches[r]
			for i in reach.points.size() - 1:
				var mid := reach.points[i].lerp(reach.points[i + 1], 0.5)
				# The mouth's funnel is a bay of the lake (WaterMouths, TASK-229).
				var along := (reach.along[i] + reach.along[i + 1]) * 0.5
				if WaterMouths.reach_lake_share(net, r, along) > 0.0:
					continue
				assert_eq(net.body_at(mid, true), -1, "a reach segment inside the lake")
		assert_eq(_junctions_of(net, WaterNetwork.JunctionKind.INFLOW).size(), 1)
		assert_eq(_junctions_of(net, WaterNetwork.JunctionKind.OUTFLOW).size(), 1)
		assert_eq(net.surface_at(Vector2(1000, 0)), 95.0)
		var counts := _surface_violations(net, MapScale.DEFAULT_METRES_PER_UNIT)
		for rule: StringName in counts:
			assert_eq(counts[rule], 0, rule)


## A lake drained by a stream into a main river that lies higher than the lake's (rough) level.
func _drained_lake(level: float) -> WaterNetwork:
	var water := _water()
	_add_reach(water, _line(Vector2(0, 500), Vector2(3000, 500), 50.0), 30.0)
	_add_lake(water, [_square(Vector2(1000, -300), 100.0)], level)
	_add_reach(water, _line(Vector2(1000, -190), Vector2(1000, 500), 50.0), 3.0)
	return WaterNetwork.build(water, func(p: Vector2) -> float: return 105.0 - 0.0005 * p.x)


func test_a_lake_below_the_river_its_outflow_joins_is_raised_to_it() -> void:
	var net := _drained_lake(101.0)
	var outflow := net.reaches[1]
	assert_true(net.bodies[0].level > 104.0, "lake at %.2f" % net.bodies[0].level)
	assert_true(absf(outflow.surface[0] - net.bodies[0].level) < 1e-3)
	assert_true(net.adjusted_lakes >= 1)
	assert_eq(_junctions_of(net, WaterNetwork.JunctionKind.OUTFLOW).size(), 1)
	var counts := _surface_violations(net, MapScale.DEFAULT_METRES_PER_UNIT)
	for rule: StringName in counts:
		assert_eq(counts[rule], 0, rule)


func test_a_lake_far_below_its_outflow_is_not_raised_but_reported() -> void:
	var s := WaterNetworkSettings.shipped()
	var low := 104.5 - s.max_lake_raise_m - 2.0
	var net := _drained_lake(low)
	assert_eq(net.bodies[0].level, low)
	assert_eq(_surface_violations(net, MapScale.DEFAULT_METRES_PER_UNIT)[&"orphan_end"], 1)


func test_a_short_dry_step_out_of_the_same_lake_is_no_reach() -> void:
	var water := _water()
	# A lake with a 6 m notch in its south shore at x = 1000: the line leaves the water for 6 m.
	var ring := PackedVector2Array(
		[
			Vector2(600, -200),
			Vector2(600, 200),
			Vector2(1400, 200),
			Vector2(1400, -200),
			Vector2(1003, -200),
			Vector2(1003, 10),
			Vector2(997, 10),
			Vector2(997, -200),
		]
	)
	_add_lake(water, [ring], 95.0)
	_add_reach(water, _line(Vector2(0, 0), Vector2(2000, 0), 100.0))
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return 100.0)
	assert_eq(net.reaches.size(), 2)
	assert_eq(net.junctions.size(), 2)


func test_a_short_link_between_two_reaches_continues_the_upper_one() -> void:
	var water := _water()
	# The upper river flows into a 6 m link (another class in OSM), which flows into the lower one:
	# the link's start is fed by the upper river, it does not leave the lower one.
	_add_reach(water, _line(Vector2.ZERO, Vector2(1000, 0), 50.0))
	_add_reach(water, PackedVector2Array([Vector2(1000, 0), Vector2(1006, 0)]))
	_add_reach(water, _line(Vector2(1006, 0), Vector2(2000, 0), 50.0))
	var net := WaterNetwork.build(water, func(p: Vector2) -> float: return 100.0 - 0.002 * p.x)
	var pairs := []
	for j in net.junctions:
		pairs.append([j.reach, j.other, j.at_start])
	pairs.sort()
	assert_eq(pairs, [[0, 1, false], [1, 2, false]])


func test_a_ditch_between_two_rivers_that_would_rise_splits_the_step() -> void:
	var water := _water()
	_add_reach(water, _line(Vector2.ZERO, Vector2(3000, 0), 50.0), 20.0)
	_add_reach(water, _line(Vector2(0, -100), Vector2(3000, -100), 50.0), 20.0)
	# A ditch from the lower river to the one 0.16 m higher: its end gives way by link_step_m.
	_add_reach(water, _line(Vector2(1000, 0), Vector2(1000, -100), 25.0), 2.0)
	var dem := func(p: Vector2) -> float:
		return 100.0 - 0.002 * p.x + (0.16 if p.y < -50.0 else 0.0)
	var net := WaterNetwork.build(water, dem)
	var ditch := net.reaches[2]
	var low := float(net.nearest_reach(Vector2(1000, 0), 1.0, 2)["surface"])
	var high := float(net.nearest_reach(Vector2(1000, -100), 1.0, 2)["surface"])
	assert_true(high - low > 0.15, "the rivers %.3f / %.3f" % [low, high])
	var step := WaterNetworkSettings.shipped().link_step_m
	assert_true(step < WaterValidator.JUNCTION_STEP_M)
	var end := ditch.surface[ditch.points.size() - 1]
	assert_true(absf(end - (high - step)) < 1e-3, "end %.3f" % end)
	assert_true(absf(ditch.surface[0] - end) < 1e-3)
	_assert_never_rises(ditch, 1.0)


func test_a_reach_wholly_inside_a_lake_is_dropped() -> void:
	var water := _water()
	_add_lake(water, [_square(Vector2(1000, 0), 400.0)], 95.0)
	_add_reach(water, _line(Vector2(800, 0), Vector2(1200, 0), 50.0))
	_add_reach(water, _line(Vector2(0, 1000), Vector2(2000, 1000), 50.0))
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return 100.0)
	assert_eq(net.reaches.size(), 1)
	assert_eq(net.reaches[0].points[0], Vector2(0, 1000))


func test_the_outer_bank_of_a_bend_is_a_cut_bank() -> void:
	var water := _water()
	var points := PackedVector2Array()
	# East, then a right turn (towards south, z grows) of radius 100 m.
	for k in 41:
		var a := PI * k / 40.0
		points.append(Vector2(100.0 * sin(a), 100.0 - 100.0 * cos(a)))
	_add_reach(water, points, 10.0)
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return 101.0)
	var reach := net.reaches[0]
	var i := 20
	assert_eq(reach.cut_bank_left[i], 1)
	assert_eq(reach.cut_bank_right[i], 0)
	assert_true(reach.bank_height_left[i] >= 1.5)
	assert_true(reach.bank_height_right[i] <= 0.5)
	assert_true(reach.bank_steepness_left[i] > reach.bank_steepness_right[i])


func test_a_straight_bank_takes_its_height_from_the_dem() -> void:
	var water := _water()
	_add_reach(water, _line(Vector2.ZERO, Vector2(1000, 0), 50.0), 10.0)
	# Higher ground to the north (z < 0), i.e. on the left of an eastward flow.
	var dem := func(p: Vector2) -> float: return 100.0 + (3.0 if p.y < -10.0 else 0.0)
	var reach := WaterNetwork.build(water, dem).reaches[0]
	var i := 10
	assert_eq(reach.cut_bank_left[i], 0)
	assert_true(absf(reach.bank_height_left[i] - 3.0) < 0.2, "%.2f" % reach.bank_height_left[i])
	assert_true(reach.bank_height_right[i] < 0.2)
	assert_true(reach.current[i] > 0.0)


func test_surface_and_water_queries() -> void:
	var water := _water()
	_add_reach(water, _line(Vector2.ZERO, Vector2(1000, 0), 50.0), 20.0)
	var ring := _square(Vector2(0, 1000), 200.0)
	var island := _square(Vector2(0, 1000), 50.0)
	island.reverse()
	_add_lake(water, [ring, island], 90.0)
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return 100.0)
	assert_eq(net.surface_at(Vector2(150, 1000)), 90.0)
	assert_true(is_nan(net.surface_at(Vector2(0, 1000))), "an island is dry")
	assert_true(absf(net.surface_at(Vector2(500, 8)) - 100.0) < 1e-3)
	assert_true(is_nan(net.surface_at(Vector2(500, 15))))
	assert_eq(net.water_at(Vector2(500, 0))["kind"], &"reach")
	assert_eq(net.water_at(Vector2(150, 1000))["kind"], &"body")
	assert_eq(net.water_at(Vector2(500, 500))["kind"], &"none")


func test_crossings_of_a_move_list_entry_and_exit() -> void:
	var water := _water()
	_add_reach(water, _line(Vector2.ZERO, Vector2(1000, 0), 50.0), 20.0)
	var ring := _square(Vector2(500, 1000), 200.0)
	var island := _square(Vector2(500, 1000), 50.0)
	island.reverse()
	_add_lake(water, [ring, island], 90.0)
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return 100.0)
	var found := net.crossings_of(Vector2(500, -100), Vector2(500, 1500))
	assert_eq(found.size(), 3, "the river, then the lake on both sides of the island")
	assert_eq(found[0]["kind"], &"reach")
	assert_true((found[0]["entry"] as Vector2).distance_to(Vector2(500, -10)) < 0.01)
	assert_true((found[0]["exit"] as Vector2).distance_to(Vector2(500, 10)) < 0.01)
	assert_eq(found[1]["kind"], &"body")
	assert_true((found[1]["entry"] as Vector2).distance_to(Vector2(500, 800)) < 0.01)
	assert_true((found[1]["exit"] as Vector2).distance_to(Vector2(500, 950)) < 0.01)
	assert_true((found[2]["exit"] as Vector2).distance_to(Vector2(500, 1200)) < 0.01)
	assert_eq(net.crossings_of(Vector2(0, 300), Vector2(1000, 300)).size(), 0)


func test_a_move_along_a_bending_river_is_one_crossing() -> void:
	var water := _water()
	var points := PackedVector2Array()
	for k in 41:
		var a := PI * k / 40.0
		points.append(Vector2(100.0 * sin(a), 100.0 - 100.0 * cos(a)))
	_add_reach(water, points, 30.0)
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return 100.0)
	var found := net.crossings_of(Vector2(-50, 0), Vector2(150, 0))
	assert_eq(found.size(), 1)


func test_the_build_is_deterministic() -> void:
	var water := _water()
	_add_reach(water, _line(Vector2(1000, -1500), Vector2(1000, 0), 50.0), 5.0)
	_add_reach(water, _line(Vector2.ZERO, Vector2(3000, 0), 50.0), 30.0)
	_add_lake(water, [_square(Vector2(3200, 0), 190.0)], 80.0)
	var dem := func(p: Vector2) -> float: return 100.0 - 0.004 * p.x + sin(p.y / 70.0)
	var a := WaterNetwork.build(water, dem)
	var b := WaterNetwork.build(water, dem)
	for r in a.reaches.size():
		assert_eq(a.reaches[r].surface, b.reaches[r].surface)
		assert_eq(a.reaches[r].bank_height_left, b.reaches[r].bank_height_left)
	assert_eq(a.junctions.size(), b.junctions.size())


func test_the_validator_reads_the_network() -> void:
	var water := _water()
	_add_reach(water, _line(Vector2(1000, -1500), Vector2(1000, 0), 50.0), 5.0)
	_add_reach(water, _line(Vector2.ZERO, Vector2(3000, 0), 50.0), 30.0)
	_add_lake(water, [_square(Vector2(3200, 0), 190.0)], 80.0)
	var dem := func(p: Vector2) -> float: return 100.0 - 0.004 * p.x + 5.0 * sin(p.y / 70.0)
	var net := WaterNetwork.build(water, dem)
	var sample := net.to_sample(MapScale.DEFAULT_METRES_PER_UNIT)
	assert_eq(sample.reaches.size(), 2)
	var counts := _surface_violations(net, MapScale.DEFAULT_METRES_PER_UNIT)
	for rule: StringName in counts:
		assert_eq(counts[rule], 0, rule)


## The cut of the Suwalki theatre the devtools terrain viewer shows at operational hex 47, 45
## (as tools/water_report.sh --map=suwalki_theatre --region=47:45).
func test_suwalki_theatre_cut_has_no_surface_errors_and_builds_in_budget() -> void:
	var setup := TerrainViewSetup.build(&"suwalki_theatre", MapTiles.offset_to_axial(47, 45))
	var layer := TacticalLayer.find(setup.map_id)
	var grid := layer.region_grid(setup.map_region)
	var water := RegionWater.cut(layer, setup.map_region, 500.0)
	var dem := HexDem.new(grid, layer.metres_per_world_unit())
	assert_true(water.reach_count() > 0 and water.polygon_count() > 0)
	var started := Time.get_ticks_usec()
	var net := WaterNetwork.build(water, dem.height_at)
	var ms := (Time.get_ticks_usec() - started) / 1000.0
	print(
		(
			"  WaterNetwork suwalki_theatre 47:45: %d reaches, %d bodies, %d junctions, %.1f ms"
			% [net.reaches.size(), net.bodies.size(), net.junctions.size(), ms]
		)
	)
	assert_true(ms < 300.0, "build %.1f ms" % ms)
	var counts := _surface_violations(net, layer.metres_per_world_unit())
	for rule: StringName in counts:
		assert_eq(counts[rule], 0, rule)


func test_suwalki_battle_map_has_no_surface_errors() -> void:
	var map := load("res://data/maps/suwalki.tres") as ImportedMap
	var dem := HexDem.new(map.to_grid(), map.metres_per_world_unit())
	var started := Time.get_ticks_usec()
	var net := WaterNetwork.build(map.water, dem.height_at)
	var ms := (Time.get_ticks_usec() - started) / 1000.0
	print(
		(
			"  WaterNetwork suwalki: %d reaches, %d bodies, %d junctions, %.1f ms"
			% [net.reaches.size(), net.bodies.size(), net.junctions.size(), ms]
		)
	)
	assert_true(net.reaches.size() > 0)
	var counts := _surface_violations(net, map.metres_per_world_unit())
	for rule: StringName in counts:
		assert_eq(counts[rule], 0, rule)


func test_segments_in_a_box_come_from_the_index_not_whole_reaches() -> void:
	var water := _water()
	_add_reach(water, _line(Vector2(0, 0), Vector2(2000, 0), 10.0))
	_add_reach(water, _line(Vector2(0, 900), Vector2(2000, 900), 10.0))
	var net := WaterNetwork.build(water, func(_p: Vector2) -> float: return 100.0)
	var box := Rect2(Vector2(1000, -20), Vector2(30, 40))
	var pairs := net.segments_in(box)
	var found := {}
	for k in range(0, pairs.size(), 2):
		assert_eq(pairs[k], 0, "only the reach through the box")
		found[pairs[k + 1]] = true
	assert_eq(found.size(), pairs.size() / 2, "each segment once")
	assert_true(
		found.size() < 40, "%d segments: a cell neighbourhood, not the reach" % found.size()
	)
	var points := net.reaches[0].points
	for s in points.size() - 1:
		if Rect2(points[s], Vector2.ZERO).expand(points[s + 1]).intersects(box, true):
			assert_true(found.has(s), "segment %d crosses the box" % s)
