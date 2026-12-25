extends TestCase
## Junction rules of the real roads (TASK-202 follow-up, RoadJunctions): through road, minor arms
## cut at their kerb returns, mouth / pad patches without markings, shared mitre of a through road
## made of two runs, grade-separated crossings left alone.

const Fixtures := preload("res://tests/fixtures.gd")

var _styles := RoadStyles.load_default()


func before_each() -> void:
	pass


func after_each() -> void:
	VisualScale.reset()
	MapScale.reset()


func _grid(runs: Array[Dictionary]) -> HexGrid:
	var roads := RoadGeometry.new()
	var way := 100
	for run in runs:
		var pts: PackedVector2Array = run["points"]
		roads.run_way_ids.append(way)
		way += 1
		roads.run_starts.append(0)
		roads.run_sizes.append(pts.size())
		roads.run_classes.append(run.get("class", 3))
		roads.run_surfaces.append(run.get("surface", 0))
		roads.run_widths.append(run.get("width", 0.0))
		roads.run_width_sources.append(
			(
				RoadGeometry.WidthSource.TAG
				if run.has("width")
				else RoadGeometry.WidthSource.CLASS_DEFAULT
			)
		)
		roads.run_flags.append(run.get("flags", 0))
		roads.run_layers.append(run.get("layer", 0))
		roads.run_points.append_array(pts)
	var grid := Fixtures.plains_grid(4)
	grid.set_roads(roads)
	return grid


func _run(points: Array, klass: int, extra := {}) -> Dictionary:
	var run := {"points": PackedVector2Array(points), "class": klass}
	run.merge(extra, true)
	return run


func _half(klass: int) -> float:
	return _styles.width_m(RoadStyles.make_style(klass, 0)) * 0.5


func _radius(klass: int) -> float:
	return _styles.corner_radius_m(RoadStyles.make_style(klass, 0))


func test_a_t_junction_keeps_the_through_road_and_cuts_the_stem_at_its_kerb_returns() -> void:
	var main := _run([Vector2(-100, 0), Vector2(0, 0), Vector2(100, 0)], 3)
	var stem := _run([Vector2(0, 100), Vector2(0, 0)], 4)
	var joins := RoadRibbons.junctions(_grid([main, stem]))
	var cuts: Dictionary = joins["cuts"]
	assert_false(cuts.has(0), "the through road is not cut")
	var expected := _half(3) - RoadJunctions.MOUTH_INSET_M + _radius(4)
	var span: Vector2 = cuts[1][0]
	assert_true(
		absf(span.y - 100.0) < 1e-3 and absf(span.y - span.x - expected) < 0.05, "%s" % span
	)
	var patches: Array = joins["patches"]
	assert_eq(patches.size(), 1, "one mouth, on the stem's side")
	var patch: Dictionary = patches[0]
	assert_eq(patch["rank"], RoadRibbons.rank(3) + 1, "above the through road")
	assert_eq(patch["surface"], _styles.surface(RoadStyles.make_style(4, 0)))
	# Two kerb returns of the stem's radius, tangent to the through edge and the stem's edges.
	var chains: Array = patch["chains"]
	assert_eq(chains.size(), 2)
	var edge_y := _half(3) - RoadJunctions.MOUTH_INSET_M
	for chain: Dictionary in chains:
		var pts: PackedVector2Array = chain["points"]
		var on_edge := false
		var on_stem := false
		for p in pts:
			on_edge = (
				on_edge
				or (absf(p.y - edge_y) < 1e-3 and absf(absf(p.x) - (_half(4) + _radius(4))) < 0.05)
			)
			on_stem = on_stem or (absf(absf(p.x) - _half(4)) < 1e-3 and absf(p.y - expected) < 0.05)
		assert_true(on_edge and on_stem, "kerb return from the through edge to the stem edge")


func test_a_crossing_of_equals_cuts_every_arm_under_one_pad() -> void:
	var a := _run([Vector2(-100, 0), Vector2(0, 0), Vector2(100, 0)], 4)
	var b := _run([Vector2(0, -100), Vector2(0, 0), Vector2(0, 100)], 4)
	var joins := RoadRibbons.junctions(_grid([a, b]))
	var cuts: Dictionary = joins["cuts"]
	assert_true(cuts.has(0) and cuts.has(1), "both roads cut")
	var patches: Array = joins["patches"]
	assert_eq(patches.size(), 1)
	assert_eq((patches[0]["chains"] as Array).size(), 4, "four kerb returns")
	assert_eq(patches[0]["rank"], RoadRibbons.rank(4) + 1)


func test_a_minor_road_crossing_a_major_one_gets_a_mouth_on_each_side() -> void:
	var major := _run([Vector2(-100, 0), Vector2(0, 0), Vector2(100, 0)], 2)
	var minor := _run([Vector2(0, -100), Vector2(0, 0), Vector2(0, 100)], 5)
	var joins := RoadRibbons.junctions(_grid([major, minor]))
	var cuts: Dictionary = joins["cuts"]
	assert_false(cuts.has(0))
	assert_eq((cuts[1] as Array).size(), 2, "the minor road cut on both sides")
	assert_eq((joins["patches"] as Array).size(), 2)


func test_a_through_road_of_two_runs_meets_on_one_mitre() -> void:
	var west := _run([Vector2(-100, 0), Vector2(0, 0)], 3)
	var east := _run([Vector2(0, 0), Vector2(100, 20)], 3)
	var stem := _run([Vector2(0, 100), Vector2(0, 0)], 5)
	var joins := RoadRibbons.junctions(_grid([west, east, stem]))
	var tangents: Dictionary = joins["tangents"]
	var t_west: Vector2 = tangents[Vector2i(0, 1)]
	var t_east: Vector2 = tangents[Vector2i(1, 0)]
	assert_true(t_west.distance_to(t_east) < 1e-5, "one travel tangent for both ends")
	var data := RoadRibbons.mesh(_grid([west, east, stem]))
	assert_true((data["points"] as PackedVector2Array).size() > 0)


func test_patches_carry_no_markings_and_are_flagged_for_the_shader() -> void:
	var main := _run([Vector2(-100, 0), Vector2(0, 0), Vector2(100, 0)], 2)
	var stem := _run([Vector2(0, 100), Vector2(0, 0)], 3)
	var data := RoadRibbons.mesh(_grid([main, stem]))
	var custom1: PackedFloat32Array = data["custom1"]
	var flagged := 0
	for v in custom1.size() / 4:
		if custom1[4 * v + 3] == 1.0:
			flagged += 1
			var code := int(custom1[4 * v + 2])
			assert_eq((code / RoadRibbons.MARKING_BITS) % 4, 0, "no marking on a patch")
			assert_eq(code & RoadRibbons.RUTS_BIT, 0, "no ruts on a patch")
	assert_true(flagged > 0, "the mouth is drawn")


func test_a_slip_road_merges_in_a_taper_to_the_gore_nose() -> void:
	var west := _run([Vector2(-200, 0), Vector2(0, 0)], 1)
	var east := _run([Vector2(0, 0), Vector2(200, 0)], 1)
	var exit_angle := deg_to_rad(10.0)
	var ramp := _run([Vector2(0, 0), Vector2(cos(exit_angle), sin(exit_angle)) * 200.0], 1)
	var joins := RoadRibbons.junctions(_grid([west, east, ramp]))
	var cuts: Dictionary = joins["cuts"]
	assert_false(cuts.has(0) or cuts.has(1), "the carriageway runs on")
	var span: Vector2 = cuts[2][0]
	# The edges part where (h_main - inset) + h_ramp = s * sin(angle) (measured along the ramp).
	var nose := (_half(1) - RoadJunctions.MOUTH_INSET_M + _half(1)) / sin(exit_angle)
	nose = minf(nose, RoadJunctions.MAX_CUT_M)
	assert_true(absf(span.y - span.x - nose) < 0.5, "ramp starts at %f m" % (span.y - span.x))
	for chain: Dictionary in (joins["patches"][0] as Dictionary)["chains"]:
		assert_true((chain["points"] as PackedVector2Array).size() <= 4, "straight taper, no arc")


func test_a_minor_road_stays_off_the_through_road_when_its_next_junction_is_near() -> void:
	# 14 m street, a service road from the side that crosses a path 10 m from the street's middle:
	# its share of those 10 m is less than half the street.
	var runs: Array[Dictionary] = [
		_run([Vector2(0, 0), Vector2(100, 0), Vector2(200, 0)], 3, {"width": 14.0}),
		_run([Vector2(100, 0), Vector2(100, 10), Vector2(100, 60)], 5),
		_run([Vector2(60, 10), Vector2(100, 10), Vector2(140, 10)], 6),
	]
	var made := RoadRibbons.junctions(_grid(runs))
	var span := Vector2(INF, 0.0)
	for cut: Vector2 in made["cuts"][1]:
		if cut.x < 0.01:
			span = cut
	assert_true(span.y >= 6.7 - 0.01 and span.y < 10.0, "cut %s" % span)
	for patch: Dictionary in made["patches"]:
		for p: Vector2 in patch["points"]:
			var least := 7.0 - RoadJunctions.MOUTH_INSET_M - 0.01
			assert_true(absf(p.y) >= least, "%s lies on the street" % p)


func test_a_repeated_vertex_is_no_junction() -> void:
	var road := _run([Vector2(-100, 0), Vector2(0, 0), Vector2(0, 0), Vector2(100, 5)], 3)
	var joins := RoadRibbons.junctions(_grid([road]))
	assert_true((joins["cuts"] as Dictionary).is_empty())
	assert_true((joins["patches"] as Array).is_empty())


func test_two_ways_along_one_line_through_a_node_are_no_junction() -> void:
	var road := _run([Vector2(-100, 0), Vector2(0, 0), Vector2(100, 0)], 3)
	var overlap := _run([Vector2(-50, 0), Vector2(0, 0), Vector2(60, 0)], 3)
	var joins := RoadRibbons.junctions(_grid([road, overlap]))
	assert_true((joins["patches"] as Array).is_empty())
	assert_true((joins["cuts"] as Dictionary).is_empty())


func test_a_bridge_over_a_road_without_a_shared_node_is_no_junction() -> void:
	var below := _run([Vector2(-100, 0), Vector2(0, 0), Vector2(100, 0)], 1)
	var over := _run(
		[Vector2(0, -100), Vector2(0, -1), Vector2(0, 1), Vector2(0, 100)],
		3,
		{"flags": RoadGeometry.FLAG_BRIDGE, "layer": 1}
	)
	var joins := RoadRibbons.junctions(_grid([below, over]))
	assert_true((joins["cuts"] as Dictionary).is_empty())
	assert_true((joins["patches"] as Array).is_empty())


func test_same_roads_give_the_same_junctions() -> void:
	var main := _run([Vector2(-100, 3), Vector2(0, 0), Vector2(90, -12)], 3)
	var stem := _run([Vector2(10, 100), Vector2(0, 0)], 4)
	var other := _run([Vector2(-30, -80), Vector2(0, 0)], 5)
	var a := RoadRibbons.mesh(_grid([main, stem, other]))
	var b := RoadRibbons.mesh(_grid([main, stem, other]))
	assert_eq(a["points"], b["points"])
	assert_eq(a["indices"], b["indices"])
