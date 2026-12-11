extends TestCase
## Rounded road bends (TASK-202 follow-up, RoadCurves): fillet arcs between junctions, sharp
## junction vertices, a smooth joint where one road is split into two OSM ways.

const MAX_KINK := 0.11


func _roads(polys: Array[PackedVector2Array]) -> RoadGeometry:
	var roads := RoadGeometry.new()
	for i in polys.size():
		roads.run_way_ids.append(100 + i)
		roads.run_starts.append(0)
		roads.run_sizes.append(polys[i].size())
		roads.run_classes.append(4)
		roads.run_surfaces.append(0)
		roads.run_widths.append(0.0)
		roads.run_width_sources.append(RoadGeometry.WidthSource.CLASS_DEFAULT)
		roads.run_flags.append(0)
		roads.run_layers.append(0)
		roads.run_points.append_array(polys[i])
	return roads


func _radii(count: int, radius: float) -> PackedFloat32Array:
	var radii := PackedFloat32Array()
	for i in count:
		radii.append(radius)
	return radii


## Largest change of direction between two consecutive segments, radians.
func _max_kink(line: PackedVector2Array) -> float:
	var worst := 0.0
	for k in range(1, line.size() - 1):
		var a := (line[k] - line[k - 1]).normalized()
		var b := (line[k + 1] - line[k]).normalized()
		worst = maxf(worst, acos(clampf(a.dot(b), -1.0, 1.0)))
	return worst


func test_a_corner_becomes_an_arc_of_the_radius_tangent_to_both_segments() -> void:
	var arc := RoadCurves.fillet(Vector2(-100, 0), Vector2.ZERO, Vector2(0, 100), 20.0)
	assert_true(arc[0].distance_to(Vector2(-20, 0)) < 1e-3, "leaves the road 20 m before")
	assert_true(arc[arc.size() - 1].distance_to(Vector2(0, 20)) < 1e-3, "joins it 20 m after")
	var centre := Vector2(-20, 20)
	for p in arc:
		assert_true(absf(p.distance_to(centre) - 20.0) < 1e-3, "on the circle")
	assert_true(_max_kink(arc) <= MAX_KINK)
	assert_eq(arc.size() % 2, 1, "an odd point count: the middle is a point")


func test_a_short_segment_shrinks_the_arc_to_half_of_it() -> void:
	var arc := RoadCurves.fillet(Vector2(-10, 0), Vector2.ZERO, Vector2(0, 100), 50.0)
	assert_true(arc[0].distance_to(Vector2(-5, 0)) < 1e-3)
	assert_true(arc[arc.size() - 1].distance_to(Vector2(0, 5)) < 1e-3)


func test_a_straight_vertex_stays_a_single_point() -> void:
	var arc := RoadCurves.fillet(Vector2(-10, 0), Vector2.ZERO, Vector2(10, 0), 50.0)
	assert_eq(arc, PackedVector2Array([Vector2.ZERO]))


func test_runs_keep_their_ends_and_bend_smoothly_between_them() -> void:
	var poly := PackedVector2Array(
		[Vector2(-100, 0), Vector2(0, 0), Vector2(40, 60), Vector2(140, 60)]
	)
	var smooth := RoadCurves.smooth_runs(_roads([poly]), _radii(1, 30.0))[0]
	assert_eq(smooth[0], poly[0])
	assert_eq(smooth[smooth.size() - 1], poly[3])
	assert_true(_max_kink(poly) > 0.9, "the OSM line kinks")
	assert_true(_max_kink(smooth) <= MAX_KINK, "%f" % _max_kink(smooth))
	var unchanged := RoadCurves.smooth_runs(_roads([poly]), _radii(1, 0.0))[0]
	assert_eq(unchanged, poly, "radius 0 keeps the OSM line")


func test_a_junction_vertex_stays_sharp() -> void:
	var main := PackedVector2Array([Vector2(-100, 0), Vector2(0, 0), Vector2(80, 60)])
	var side := PackedVector2Array([Vector2(0, -100), Vector2(0, 0)])
	var smooth := RoadCurves.smooth_runs(_roads([main, side]), _radii(2, 30.0))
	assert_true(Vector2.ZERO in smooth[0], "the main road still passes the junction node")
	assert_eq(smooth[1], side)
	var alone := RoadCurves.smooth_runs(_roads([main]), _radii(1, 30.0))[0]
	assert_false(Vector2.ZERO in alone, "without the side road the bend is rounded")


func test_two_ways_of_one_road_meet_on_a_shared_smooth_joint() -> void:
	var a := PackedVector2Array([Vector2(-100, 0), Vector2(0, 0)])
	var b := PackedVector2Array([Vector2(0, 0), Vector2(60, 60)])
	for flip in [false, true]:
		var second := b.duplicate()
		if flip:
			second.reverse()
		var smooth := RoadCurves.smooth_runs(_roads([a, second]), _radii(2, 30.0))
		var joint := smooth[0][smooth[0].size() - 1]
		var other := smooth[1][smooth[1].size() - 1] if flip else smooth[1][0]
		assert_eq(joint, other, "both ways end on the same point (flip %s)" % flip)
		assert_true(joint.distance_to(Vector2.ZERO) > 0.5, "off the sharp OSM node")
		var joined := smooth[0].duplicate()
		var rest := smooth[1].duplicate()
		if flip:
			rest.reverse()
		joined.append_array(rest.slice(1))
		assert_true(_max_kink(joined) <= MAX_KINK, "%f" % _max_kink(joined))


func test_same_input_gives_the_same_courses() -> void:
	var poly := PackedVector2Array(
		[Vector2(-50, 3), Vector2(7, -9), Vector2(33, 41), Vector2(90, 0)]
	)
	var a := RoadCurves.smooth_runs(_roads([poly]), _radii(1, 25.0))
	var b := RoadCurves.smooth_runs(_roads([poly]), _radii(1, 25.0))
	assert_eq(a[0], b[0])


func test_fillets_meeting_on_a_segment_middle_leave_no_repeated_point() -> void:
	var poly := PackedVector2Array(
		[Vector2(-100, 0), Vector2(0, 0), Vector2(20, 10), Vector2(120, 10)]
	)
	var smooth := RoadCurves.smooth_runs(_roads([poly]), _radii(1, 200.0))[0]
	for k in range(1, smooth.size()):
		assert_true(smooth[k].distance_to(smooth[k - 1]) > RoadCurves.DUPLICATE_M, "point %d" % k)
