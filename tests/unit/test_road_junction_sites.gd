extends TestCase
## Roundabouts and traffic lights of the real scale (TASK-218b): which junctions the planner
## picks (RoadJunctionSites) and the parts built for them (RoadJunctionMesh).

const Fixtures := preload("res://tests/fixtures.gd")

var _rules: RoadFurnitureRules


func before_each() -> void:
	_rules = RoadFurnitureRules.load_default()


func _poly(points: Array, klass: int, bridge := false) -> Dictionary:
	var styles := RoadStyles.load_default()
	var style := RoadStyles.make_style(klass, 0)
	return {
		"line": PackedVector2Array(points),
		"class": klass,
		"half_m": styles.width_m(style) * 0.5,
		"verge_m": styles.verge_m(style),
		"bridge": bridge,
	}


## Two roads of the given classes crossing at `at` (4 links).
func _cross(at: Vector2, a: int, b: int) -> Array[Dictionary]:
	var runs: Array[Dictionary] = [
		_poly([at + Vector2(-200, 0), at, at + Vector2(200, 0)], a),
		_poly([at + Vector2(0, -200), at, at + Vector2(0, 200)], b),
	]
	return runs


func _tee(klass: int) -> Array[Dictionary]:
	var runs: Array[Dictionary] = [
		_poly([Vector2(-200, 0), Vector2.ZERO, Vector2(200, 0)], klass),
		_poly([Vector2.ZERO, Vector2(0, 200)], klass),
	]
	return runs


func _town() -> Dictionary:
	return {"built_up": func(_p: Vector2) -> bool: return true}


func _plan(runs: Array[Dictionary], world := _town(), rect := Rect2(-100, -100, 200, 200)) -> Array:
	return RoadJunctionSites.new(_rules, runs, world, 3).plan_rect(rect)


func _types(sites: Array) -> Array:
	return sites.map(func(s: Dictionary) -> int: return s["type"])


func test_four_link_class_3_junction_in_a_settlement_is_a_roundabout() -> void:
	var sites := _plan(_cross(Vector2.ZERO, 3, 3))
	assert_eq(sites.size(), 1)
	assert_eq(_types(sites), [JunctionRule.Type.ROUNDABOUT])
	assert_eq((sites[0]["arms"] as Array).size(), 4)


func test_t_junction_and_open_land_get_no_roundabout() -> void:
	assert_eq(_plan(_tee(3)).size(), 0)
	var open := {"built_up": func(_p: Vector2) -> bool: return false}
	assert_eq(_plan(_cross(Vector2.ZERO, 3, 3), open).size(), 0)
	assert_eq(_plan(_cross(Vector2.ZERO, 3, 3), {}).size(), 0, "no land cover: none")


func test_class_2_crossing_in_a_settlement_gets_traffic_lights_not_a_roundabout() -> void:
	for other in [2, 3]:
		var sites := _plan(_cross(Vector2.ZERO, 2, other))
		assert_eq(_types(sites), [JunctionRule.Type.SIGNAL], "2 x %d" % other)


func test_other_classes_get_nothing() -> void:
	assert_eq(_plan(_cross(Vector2.ZERO, 1, 3)).size(), 0, "a trunk road: interchange, not here")
	assert_eq(_plan(_cross(Vector2.ZERO, 4, 4)).size(), 0)
	assert_eq(_plan(_cross(Vector2.ZERO, 3, 4)).size(), 0, "only 2 links of class <= 3")


func test_bridge_water_and_nearby_ribbons_veto_a_site() -> void:
	var on_bridge := _cross(Vector2.ZERO, 3, 3)
	on_bridge[0]["bridge"] = true
	assert_eq(_plan(on_bridge).size(), 0)
	var wet := {
		"built_up": func(_p: Vector2) -> bool: return true,
		"water": func(p: Vector2) -> bool: return p.length() < 3.0,
	}
	assert_eq(_plan(_cross(Vector2.ZERO, 3, 3), wet).size(), 0)
	var runs := _cross(Vector2.ZERO, 3, 3)
	runs.append(_poly([Vector2(-100, 14), Vector2(100, 14)], 4))
	assert_eq(_plan(runs).size(), 0, "a road across the ring")
	var far := _cross(Vector2.ZERO, 3, 3)
	far.append(_poly([Vector2(-100, 60), Vector2(100, 60)], 4))
	assert_eq(_plan(far).size(), 1)


func test_buildings_veto_a_site() -> void:
	var world := _town()
	world["building"] = func(p: Vector2) -> bool: return p.distance_to(Vector2(10, 0)) < 3.0
	assert_eq(_plan(_cross(Vector2.ZERO, 3, 3), world).size(), 0)


func test_two_junctions_closer_than_the_spacing_leave_one() -> void:
	var runs := _cross(Vector2.ZERO, 3, 3)
	runs.append_array(_cross(Vector2(50, 50), 3, 3))
	var rect := Rect2(-100, -100, 300, 300)
	assert_eq(_plan(runs, _town(), rect).size(), 2)
	_rules.junction_rows[0].min_spacing_m = 100.0
	assert_eq(_plan(runs, _town(), rect).size(), 1)


func test_rows_drive_the_output_and_the_plan_is_deterministic_per_chunk() -> void:
	var runs := _cross(Vector2.ZERO, 3, 3)
	var whole := _plan(runs)
	assert_eq(whole, _plan(runs))
	# A site belongs to the rectangle of its position, whatever the chunking.
	var n := 0
	for rect in [Rect2(-100, -100, 100, 200), Rect2(0, -100, 100, 200)]:
		n += _plan(runs, _town(), rect).size()
	assert_eq(n, 1)
	_rules.junction_rows_of(JunctionRule.Type.ROUNDABOUT)[0].min_links = 5
	assert_eq(_plan(runs).size(), 0)


func test_one_planner_shared_by_worker_threads_plans_like_a_serial_one() -> void:
	# Chunk plans call plan_rect of one planner from several WorkerThreadPool threads at once;
	# the lazy packed-line cache must not race (script errors seen in the battle, 2026-12-23).
	var runs: Array[Dictionary] = []
	for i in 64:
		runs.append_array(_cross(Vector2(i * 600.0, 0.0), 3, 3))
	var rects: Array[Rect2] = []
	for i in 64:
		rects.append(Rect2(i * 600.0 - 100.0, -100.0, 200.0, 200.0))
	var serial: Array = []
	for rect in rects:
		serial.append(_plan(runs, _town(), rect).size())
	for round in 6:
		var shared := RoadJunctionSites.new(_rules, runs, _town(), 3)
		var counts: Array = []
		counts.resize(rects.size() * 4)
		# Four jobs per rectangle: threads hit the same roads' cache entries at the same time.
		var job := func(i: int) -> void:
			counts[i] = shared.plan_rect(rects[i % rects.size()]).size()
		var task := WorkerThreadPool.add_group_task(job, counts.size(), 8, true, "junction race")
		WorkerThreadPool.wait_for_group_task_completion(task)
		assert_eq(counts, serial + serial + serial + serial, "round %d" % round)


func test_roundabout_mesh_has_island_ring_and_four_signs_and_stays_inside_its_radius() -> void:
	var site := _plan(_cross(Vector2.ZERO, 3, 3))[0] as Dictionary
	var row := _rules.junction_rows[site["row"]]
	var parts := RoadJunctionMesh.build(site, row, func(_p: Vector2) -> float: return 0.0)
	assert_eq(parts["signs"], 4)
	assert_true((parts["vertices"] as PackedVector3Array).size() > 100)
	for v: Vector3 in parts["vertices"]:
		var d := Vector2(v.x, v.z).length()
		assert_true(
			(
				d
				< (
					row.island_radius_m
					+ row.ring_width_m
					+ row.arm_offset_m
					+ row.side_offset_m
					+ 15.0
				)
			),
			"near the node"
		)


func test_signal_mesh_has_one_pole_per_arm() -> void:
	var site := _plan(_cross(Vector2.ZERO, 2, 3))[0] as Dictionary
	var row := _rules.junction_rows[site["row"]]
	var parts := RoadJunctionMesh.build(site, row, func(_p: Vector2) -> float: return 0.0)
	assert_eq(parts["poles"], 4)


func _cross_grid() -> HexGrid:
	var grid := Fixtures.plains_grid(4)
	var roads := RoadGeometry.new()
	var lines := [
		PackedVector2Array([Vector2(20, 100), Vector2(120, 100), Vector2(220, 100)]),
		PackedVector2Array([Vector2(120, 0), Vector2(120, 100), Vector2(120, 200)]),
	]
	for i in lines.size():
		roads.run_way_ids.append(100 + i)
		roads.run_starts.append(0)
		roads.run_sizes.append(3)
		roads.run_classes.append(3)
		roads.run_surfaces.append(1)
		roads.run_widths.append(0.0)
		roads.run_width_sources.append(RoadGeometry.WidthSource.CLASS_DEFAULT)
		roads.run_flags.append(0)
		roads.run_layers.append(0)
		roads.run_points.append_array(lines[i])
	grid.set_roads(roads)
	return grid


func test_layer_builds_one_mesh_for_a_town_roundabout_and_none_in_open_land() -> void:
	var grid := _cross_grid()
	var mpu := MapScale.metres_per_unit
	var ground := func(_x: float, _z: float) -> float: return 0.0
	var area := Rect2(-10, -10, 20, 20)
	var town := LandCover.from_cells(
		PackedByteArray([LandCover.Kind.URBAN]), 1, 1, Vector2(120.0 / mpu, 100.0 / mpu), 100.0
	)
	var props := RoadJunctionProps.new()
	assert_true(props.setup(grid, area, ground, town, null, 7, _rules))
	assert_eq(props.get_child_count(), 1, "the warm-up node of the loading screen")
	props.end_warm_up()
	assert_eq(props.get_child_count(), 0)
	var layer := props.chunk_layer()
	var plan: Variant = layer.plan(Vector2i(0, 0))
	assert_true(plan is Dictionary and not (plan as Dictionary).is_empty())
	layer.build_chunk.call(Vector2i(0, 0), plan)
	assert_eq(props.get_child_count(), 1)
	var manager := ChunkManager.new()
	manager.register(layer)
	assert_eq(manager.stats()[RoadJunctionProps.LAYER]["roundabouts"], 1)
	layer.free_chunk.call(Vector2i(0, 0))
	assert_eq(props.get_child_count(), 0)
	props.free()
	var open := RoadJunctionProps.new()
	assert_true(open.setup(grid, area, ground, null, null, 7, _rules))
	assert_true((open.chunk_layer().plan(Vector2i(0, 0)) as Dictionary).is_empty())
	open.free()
	var none := RoadJunctionProps.new()
	assert_false(none.setup(Fixtures.plains_grid(2), area, ground, town, null, 7, _rules))
	none.free()
