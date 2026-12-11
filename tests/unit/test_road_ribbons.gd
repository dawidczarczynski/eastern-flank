# gdlint: disable=max-public-methods
extends TestCase
## Roads drawn from real OSM polylines (TASK-202, presentation half): centrelines, widths, verges,
## markings, ruts, junction lifts, dead-end caps, bridge cuts, drape, and the old hex ribbon kept
## on the balanced preset and on maps without roads.

const Fixtures := preload("res://tests/fixtures.gd")
const KIND_ROAD := FeatureRibbonPlanner.Kind.ROAD

var _styles := RoadStyles.load_default()


func before_each() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)


func after_each() -> void:
	VisualScale.reset()
	MapScale.reset()


## A RoadGeometry of {points, class, surface, width, source, flags, way} runs.
func _roads(runs: Array[Dictionary]) -> RoadGeometry:
	var roads := RoadGeometry.new()
	var way := 100
	for run in runs:
		var pts: PackedVector2Array = run["points"]
		roads.run_way_ids.append(run.get("way", way))
		way += 1
		roads.run_starts.append(0)
		roads.run_sizes.append(pts.size())
		roads.run_classes.append(run.get("class", 3))
		roads.run_surfaces.append(run.get("surface", 0))
		roads.run_widths.append(run.get("width", 0.0))
		roads.run_width_sources.append(run.get("source", RoadGeometry.WidthSource.CLASS_DEFAULT))
		roads.run_flags.append(run.get("flags", 0))
		roads.run_layers.append(0)
		roads.run_points.append_array(pts)
	return roads


func _grid(runs: Array[Dictionary]) -> HexGrid:
	var grid := Fixtures.plains_grid(4)
	grid.set_roads(_roads(runs))
	return grid


func _line(a: Vector2, b: Vector2) -> PackedVector2Array:
	return PackedVector2Array([a, b])


func _straight(klass: int, extra := {}) -> Dictionary:
	var run := {"points": _line(Vector2(-100, 0), Vector2(100, 0)), "class": klass}
	run.merge(extra, true)
	return run


func _near(actual: float, expected: float, eps := 1e-3) -> bool:
	return absf(actual - expected) < eps


func test_active_only_on_true_with_road_runs() -> void:
	var grid := _grid([_straight(3)])
	assert_true(RoadRibbons.active(grid))
	VisualScale.reset()
	assert_false(RoadRibbons.active(grid), "balanced keeps the hex ribbon")
	VisualScale.apply(VisualScale.TRUE_PRESET)
	assert_false(RoadRibbons.active(Fixtures.plains_grid(2)), "no roads")
	var empty := Fixtures.plains_grid(2)
	empty.set_roads(RoadGeometry.new())
	assert_false(RoadRibbons.active(empty), "an empty geometry")


func test_balanced_and_maps_without_roads_keep_the_hex_ribbon_byte_for_byte() -> void:
	var plain := Fixtures.plains_grid(3)
	for a in [Vector2i(-1, 0), Vector2i(0, 0)]:
		plain.set_road_links(a, plain.road_links(a) | 1)
		plain.set_road_links(a + Vector2i.RIGHT, plain.road_links(a + Vector2i.RIGHT) | (1 << 3))
	var with_roads := Fixtures.plains_grid(3)
	for c in plain.coords():
		with_roads.set_road_links(c, plain.road_links(c))
	with_roads.set_roads(_roads([_straight(2)]))
	var before := FeatureRibbonPlanner.mesh(plain, KIND_ROAD)
	# Balanced: the roads are ignored.
	VisualScale.reset()
	var balanced := FeatureRibbonPlanner.mesh(with_roads, KIND_ROAD)
	assert_eq(balanced["points"], before["points"])
	assert_eq(balanced["indices"], before["indices"])
	assert_eq(balanced["across"], before["across"])
	# True on a map without roads.
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var no_roads := FeatureRibbonPlanner.mesh(plain, KIND_ROAD)
	assert_eq(no_roads["points"], before["points"])
	assert_eq(no_roads["indices"], before["indices"])
	var node := FeatureRibbons.build(plain, KIND_ROAD, _flat_drape)
	VisualScale.reset()
	var node_before := FeatureRibbons.build(plain, KIND_ROAD, _flat_drape)
	var a := (node.mesh as ArrayMesh).surface_get_arrays(0)
	var b := (node_before.mesh as ArrayMesh).surface_get_arrays(0)
	assert_eq(a[Mesh.ARRAY_VERTEX], b[Mesh.ARRAY_VERTEX])
	assert_eq(a[Mesh.ARRAY_CUSTOM0], b[Mesh.ARRAY_CUSTOM0])
	node.free()
	node_before.free()


func test_edge_lines_bit_only_on_the_true_preset_and_only_for_the_rule_classes() -> void:
	var edge := RoadRibbons.EDGE_LINES_BIT
	var primary := _roads([_straight(3, {"class": 2})])
	var track := _roads([_straight(3, {"class": 5})])
	var grid := Fixtures.plains_grid(3)
	grid.set_roads(primary)
	var code := int((RoadRibbons.mesh(grid)["custom1"] as PackedFloat32Array)[2])
	assert_true(code & edge != 0, "class 2 gets edge lines on the true preset")
	grid.set_roads(track)
	code = int((RoadRibbons.mesh(grid)["custom1"] as PackedFloat32Array)[2])
	assert_true(code & edge == 0, "a track gets none")
	VisualScale.reset()
	grid.set_roads(primary)
	code = int((RoadRibbons.mesh(grid)["custom1"] as PackedFloat32Array)[2])
	assert_true(code & edge == 0, "balanced: ribbon codes are the old ones")


func _flat_drape(points: PackedVector2Array, lift: float) -> PackedVector3Array:
	var result := PackedVector3Array()
	for p in points:
		result.append(Vector3(p.x, lift, p.y))
	return result


func test_centrelines_follow_the_osm_points_with_rounded_bends() -> void:
	var pts := PackedVector2Array([Vector2(-80, 10), Vector2(0, 40), Vector2(90, -20)])
	var grid := _grid([{"points": pts, "class": 4}])
	var lines := FeatureRibbonPlanner.lines(grid, KIND_ROAD)
	assert_eq(lines.size(), 1)
	var mpu := MapScale.metres_per_unit
	var line := lines[0]
	assert_true(line[0].distance_to(pts[0] / mpu) < 1e-5, "first vertex")
	assert_true(line[line.size() - 1].distance_to(pts[2] / mpu) < 1e-5, "last vertex")
	# The bend at the middle vertex is an arc of the class radius, close to the OSM node.
	var radius := _styles.curve_radius_m(RoadStyles.make_style(4, 0))
	var nearest := INF
	for p in line:
		nearest = minf(nearest, p.distance_to(pts[1] / mpu) * mpu)
	assert_true(nearest > 0.1 and nearest < radius, "%f m from the node" % nearest)
	assert_true(line.size() > pts.size(), "the arc adds points")
	assert_true(FeatureRibbonPlanner.has_features(grid))
	assert_false(FeatureRibbonPlanner.is_clear(grid, 0.0, 38.0 / mpu), "scatter keeps off it")
	assert_true(FeatureRibbonPlanner.is_clear(grid, 0.0, 400.0 / mpu))


## The sections of a mesh: first vertex of each cross section.
func _section_offsets(data: Dictionary, index: int) -> PackedFloat32Array:
	var uv: PackedVector2Array = data["uv"]
	var result := PackedFloat32Array()
	for k in 4:
		result.append(uv[4 * index + k].y)
	return result


func test_width_and_verge_per_class_come_from_the_data() -> void:
	for klass in [1, 2, 3, 4, 5, 6]:
		var grid := _grid([_straight(klass)])
		var data := RoadRibbons.mesh(grid)
		var style := RoadStyles.make_style(klass, 0)
		var half := _styles.width_m(style) * 0.5
		var verge := _styles.verge_m(style)
		var o := _section_offsets(data, 1)
		assert_true(_near(o[2], half), "class %d half width" % klass)
		assert_true(_near(o[3], half + verge), "class %d outer edge" % klass)
		assert_true(_near(o[0], -(half + verge)))
		var pts: PackedVector2Array = data["points"]
		var mpu := MapScale.metres_per_unit
		assert_true(_near(pts[4 + 1].distance_to(pts[4 + 2]) * mpu, half * 2.0, 1e-2))


func test_tagged_width_and_surface_override_the_class_default() -> void:
	var grid := _grid(
		[
			_straight(
				3,
				{
					"width": 6.5,
					"source": RoadGeometry.WidthSource.TAG,
					"surface": RoadStyles.SURFACE_DIRT
				}
			)
		]
	)
	var data := RoadRibbons.mesh(grid)
	assert_true(_near(_section_offsets(data, 1)[2], 3.25))
	var custom1: PackedFloat32Array = data["custom1"]
	assert_eq(int(custom1[2]) % 4, RoadStyles.SURFACE_DIRT, "surface tag wins over asphalt")


func _marking_of(data: Dictionary) -> int:
	var custom1: PackedFloat32Array = data["custom1"]
	return (int(custom1[2]) / 4) % 4


func test_markings_only_on_primary_secondary_and_motorway() -> void:
	assert_eq(_marking_of(RoadRibbons.mesh(_grid([_straight(2)]))), RoadClassStyle.Marking.SOLID)
	assert_eq(_marking_of(RoadRibbons.mesh(_grid([_straight(3)]))), RoadClassStyle.Marking.DASHED)
	assert_eq(
		_marking_of(RoadRibbons.mesh(_grid([_straight(1)]))), RoadClassStyle.Marking.EDGE_LINES
	)
	for klass in [4, 5, 6]:
		assert_eq(
			_marking_of(RoadRibbons.mesh(_grid([_straight(klass)]))),
			RoadClassStyle.Marking.NONE,
			"class %d" % klass
		)
	var material := FeatureRibbons.real_road_material(_ground())
	assert_eq(material.get_shader_parameter(&"dash_m"), 3.0)
	assert_eq(material.get_shader_parameter(&"gap_m"), 6.0)


func _ground() -> ShaderMaterial:
	var ground := ShaderMaterial.new()
	ground.set_shader_parameter(&"layer_repeat_far", PackedFloat32Array([1, 1, 1, 1, 1, 1]))
	return ground


func test_two_oneway_carriageways_are_two_ribbons_with_a_gap() -> void:
	var flags := RoadGeometry.FLAG_ONEWAY
	var north := {"points": _line(Vector2(-100, -9), Vector2(100, -9)), "class": 1, "flags": flags}
	var south := {"points": _line(Vector2(100, 9), Vector2(-100, 9)), "class": 1, "flags": flags}
	var data := RoadRibbons.mesh(_grid([north, south]))
	var pts: PackedVector2Array = data["points"]
	var single := RoadRibbons.mesh(_grid([north]))["points"] as PackedVector2Array
	assert_eq(pts.size(), single.size() * 2, "one strip each")
	var mpu := MapScale.metres_per_unit
	var max_north := -INF
	var min_south := INF
	for k in single.size():
		max_north = maxf(max_north, pts[k].y)
		min_south = minf(min_south, pts[single.size() + k].y)
	# 18 m between the centres, each carriageway 7.5 m + 1.5 m verge: 3 m of clear ground between.
	assert_true(_near((min_south - max_north) * mpu, 18.0 - 2.0 * (3.75 + 1.5), 0.05))


func test_dirt_track_has_ruts_and_a_deterministic_grassy_centre() -> void:
	var run := _straight(5, {"surface": RoadStyles.SURFACE_DIRT, "way": 4242})
	run["points"] = _line(Vector2(-300, 0), Vector2(300, 0))
	var grid := _grid([run])
	var data := RoadRibbons.mesh(grid)
	var custom1: PackedFloat32Array = data["custom1"]
	assert_true((int(custom1[2]) / 16) % 2 == 1, "ruts bit")
	var material := FeatureRibbons.real_road_material(_ground())
	assert_eq(material.get_shader_parameter(&"rut_offset"), 0.3)
	assert_eq(material.get_shader_parameter(&"grassy_centre_m"), 0.8)
	var custom0: PackedFloat32Array = data["custom0"]
	var grassy := 0
	var plain := 0
	for k in range(1, custom0.size() / 16 - 1):
		if custom0[16 * k + 2] > 0.5:
			grassy += 1
		else:
			plain += 1
		var uv: PackedVector2Array = data["uv"]
		var along := uv[4 * k].x
		var expected := _styles.has_grassy_centre(
			RoadStyles.make_style(5, RoadStyles.SURFACE_DIRT), 4242, along
		)
		assert_eq(custom0[16 * k + 2] > 0.5, expected, "section %d" % k)
	assert_true(grassy + plain > 20)
	var again := RoadRibbons.mesh(_grid([run]))
	assert_eq(again["custom0"], data["custom0"], "same map twice, same output")
	assert_eq(again["points"], data["points"])
	# Gravel tracks have ruts too (most OSM tracks carry no or a gravel surface tag); asphalt none.
	var gravel := RoadRibbons.mesh(_grid([_straight(5, {"surface": RoadStyles.SURFACE_GRAVEL})]))
	assert_true((int((gravel["custom1"] as PackedFloat32Array)[2]) / 16) % 2 == 1)
	var paved := RoadRibbons.mesh(_grid([_straight(5, {"surface": RoadStyles.SURFACE_ASPHALT})]))
	assert_true((int((paved["custom1"] as PackedFloat32Array)[2]) / 16) % 2 == 0)


func test_edge_alpha_reaches_zero_at_the_verge_outer_edge() -> void:
	assert_eq(RoadRibbons.edge_alpha(0.0, 2.5, 1.5), 1.0)
	assert_eq(RoadRibbons.edge_alpha(2.5, 2.5, 1.5), 1.0)
	assert_eq(RoadRibbons.edge_alpha(4.0, 2.5, 1.5), 0.0)
	assert_eq(RoadRibbons.edge_alpha(-4.0, 2.5, 1.5), 0.0)
	assert_true(RoadRibbons.edge_alpha(3.2, 2.5, 1.5) < 1.0)


func test_ribbon_lies_within_ten_centimetres_of_a_15_percent_slope() -> void:
	var mpu := MapScale.metres_per_unit
	var slope := func(points: PackedVector2Array, lift: float) -> PackedVector3Array:
		var result := PackedVector3Array()
		for p in points:
			result.append(Vector3(p.x, 0.15 * p.x + 0.05 * p.y + lift, p.y))
		return result
	var run := {
		"points": PackedVector2Array([Vector2(-150, -40), Vector2(0, 30), Vector2(150, -10)]),
		"class": 3
	}
	var node := FeatureRibbons.build(_grid([run]), KIND_ROAD, slope, _ground())
	var arrays := (node.mesh as ArrayMesh).surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	assert_true(vertices.size() > 40)
	for v in vertices:
		var ground_y: float = 0.15 * v.x + 0.05 * v.z
		var above := (v.y - ground_y) * mpu
		assert_true(above >= 0.0 and above < 0.1, "vertex %.3f m over the ground" % above)
	node.free()


func test_sections_are_at_most_four_metres_apart() -> void:
	var data := RoadRibbons.mesh(_grid([_straight(3)]))
	var pts: PackedVector2Array = data["points"]
	var mpu := MapScale.metres_per_unit
	for k in range(4, pts.size() - 4, 4):
		assert_true((pts[k + 1] - pts[k - 3]).length() * mpu <= RoadRibbons.MAX_STEP_M + 0.01)


func _lift_range(data: Dictionary, first: int, count: int) -> Vector2:
	var lift: PackedFloat32Array = data["lift"]
	var lo := INF
	var hi := -INF
	for k in range(first, first + count):
		lo = minf(lo, lift[k])
		hi = maxf(hi, lift[k])
	return Vector2(lo, hi)


func test_a_junction_lifts_the_more_important_road_so_quads_never_coplanar() -> void:
	# A T: a secondary road with a track ending on one of its vertices, then a crossing.
	var main := {
		"points": PackedVector2Array([Vector2(-100, 0), Vector2(0, 0), Vector2(100, 0)]), "class": 3
	}
	var track := {"points": _line(Vector2(0, 120), Vector2(0, 0)), "class": 5}
	var data := RoadRibbons.mesh(_grid([main, track]))
	var lift: PackedFloat32Array = data["lift"]
	var pts: PackedVector2Array = data["points"]
	# Strips come lowest class first: the track's vertices, then the main road's.
	var track_count := pts.size() - (_vertex_count(_grid([main])))
	var track_lift := lift[0]
	var main_lift := lift[track_count]
	assert_true(main_lift > track_lift, "the main road is above the track")
	var mpu := MapScale.metres_per_unit
	assert_true((main_lift - track_lift) * mpu >= RoadRibbons.RANK_LIFT_M * 0.99)
	# A crossing of two classes: every ribbon vertex of one class has its own height.
	var cross := {"points": _line(Vector2(0, -100), Vector2(0, 100)), "class": 4}
	var crossing := RoadRibbons.mesh(_grid([main, cross]))
	var levels := {}
	for h in crossing["lift"] as PackedFloat32Array:
		levels[snappedf(h, 1e-9)] = true
	assert_eq(levels.size(), 2, "one height per class")


func _vertex_count(grid: HexGrid) -> int:
	return (RoadRibbons.mesh(grid)["points"] as PackedVector2Array).size()


func test_dead_end_gets_a_cap_inside_the_verge_and_a_junction_end_does_not() -> void:
	var alone := RoadRibbons.mesh(_grid([_straight(3)]))
	var pts: PackedVector2Array = alone["points"]
	var mpu := MapScale.metres_per_unit
	var custom0: PackedFloat32Array = alone["custom0"]
	var sections := pts.size() / 4
	# Cap sections at both ends fade to 0.
	assert_eq(custom0[3], 0.0)
	assert_eq(custom0[16 * (sections - 1) + 3], 0.0)
	var verge := _styles.verge_m(RoadStyles.make_style(3, 0))
	var uv: PackedVector2Array = alone["uv"]
	assert_true(_near(uv[0].x, -verge) and _near(uv[4 * (sections - 1)].x, 200.0 + verge))
	assert_true(pts[0].x * mpu > -100.0 - verge - 0.01 and pts[0].x * mpu < -100.0)
	# A track ending on the main road's vertex: its joint end has no cap.
	var main := {
		"points": PackedVector2Array([Vector2(-100, 0), Vector2(0, 0), Vector2(100, 0)]), "class": 3
	}
	var track := {"points": _line(Vector2(0, 100), Vector2(0, 0)), "class": 5}
	var t := RoadRibbons.mesh(_grid([main, track]))
	var t_custom0: PackedFloat32Array = t["custom0"]
	var track_end_fade := t_custom0[16 * 0 + 3]
	assert_eq(track_end_fade, 0.0, "its free end is capped")
	# The track's strip comes first; it ends where the along value starts again (the main road).
	var t_uv: PackedVector2Array = t["uv"]
	var track_sections := 1
	while t_uv[4 * track_sections].x >= t_uv[4 * (track_sections - 1)].x:
		track_sections += 1
	# The last section of the track (at the junction) is solid, no cap: it stops at its kerb
	# returns, past the main road's carriageway edge (RoadJunctions rule 3).
	assert_eq(t_custom0[16 * (track_sections - 1) + 3], 1.0)
	var t_pts: PackedVector2Array = t["points"]
	var end_y := t_pts[4 * (track_sections - 1) + 1].y + t_pts[4 * (track_sections - 1) + 2].y
	end_y *= 0.5 * mpu
	var main_half := _styles.width_m(RoadStyles.make_style(3, 0)) * 0.5
	var radius := _styles.corner_radius_m(RoadStyles.make_style(5, 0))
	var expected := main_half - RoadJunctions.MOUTH_INSET_M + radius
	assert_true(_near(end_y, expected, 0.05), "track ends at %f m" % end_y)


func test_runs_meeting_end_to_end_share_their_joint() -> void:
	var a := {"points": PackedVector2Array([Vector2(-100, 0), Vector2(0, 0)]), "class": 4}
	var b := {"points": PackedVector2Array([Vector2(0, 0), Vector2(60, 60)]), "class": 4}
	var data := RoadRibbons.mesh(_grid([a, b]))
	var pts: PackedVector2Array = data["points"]
	var custom0: PackedFloat32Array = data["custom0"]
	# A's strip ends where B's begins (no cap between them): the section after A's last one
	# is B's first; A has a start cap, B an end cap, so A's last section is the one before the
	# first section that repeats a previous section's points.
	var shared := -1
	for s in range(1, pts.size() / 4):
		if pts[4 * s].distance_to(pts[4 * (s - 1)]) < 1e-6:
			shared = s
	assert_true(shared > 0, "a joint section repeated by both strips")
	for k in 4:
		assert_true(
			pts[4 * (shared - 1) + k].distance_to(pts[4 * shared + k]) < 1e-6,
			"joint vertex %d shared" % k
		)
	assert_eq(custom0[16 * shared + 3], 1.0, "no cap at the joint")


func test_bridge_runs_are_cut_under_the_bridge_deck_and_end_on_its_ends() -> void:
	var mpu := MapScale.metres_per_unit
	var bridge := {
		"points": _line(Vector2(-200, 0), Vector2(200, 0)),
		"class": 3,
		"flags": RoadGeometry.FLAG_BRIDGE
	}
	var site := {"position": Vector2.ZERO, "direction": Vector2.RIGHT, "span_m": 60.0}
	var sites: Array[Dictionary] = [site]
	var data := RoadRibbons.mesh(_grid([bridge]), sites)
	var pts: PackedVector2Array = data["points"]
	var nearest := INF
	for p in pts:
		nearest = minf(nearest, absf(p.x * mpu))
	assert_true(absf(nearest - 30.0) < 0.5, "the ribbon ends on the deck ends (%f)" % nearest)
	# The same run without a site is whole.
	var whole := RoadRibbons.mesh(_grid([bridge]))
	var crosses := false
	for p in whole["points"] as PackedVector2Array:
		crosses = crosses or absf(p.x * mpu) < 5.0
	assert_true(crosses)
	# A normal run is not cut by a site.
	var plain := RoadRibbons.mesh(_grid([_straight(3)]), sites)
	assert_eq((plain["points"] as PackedVector2Array).size(), _vertex_count(_grid([_straight(3)])))


func test_water_bridge_decks_meet_the_real_road_height() -> void:
	var site := {
		"position": Vector2.ZERO,
		"direction": Vector2.RIGHT,
		"span_m": 20.0,
		"water_m": 8.0,
		"width_m": 7.0,
		"road_lift_m": RoadRibbons.BASE_LIFT_M
	}
	var drape := _flat_drape
	var real := Bridges.profile(site, drape)
	var mpu := MapScale.metres_per_unit
	assert_true(_near(real["a"].y * mpu, RoadRibbons.BASE_LIFT_M, 1e-4))
	site.erase("road_lift_m")
	var old := Bridges.profile(site, drape)
	assert_true(_near(old["a"].y, FeatureRibbonPlanner.lift(KIND_ROAD), 1e-6), "hex lift as before")


func test_tunnel_runs_are_not_drawn() -> void:
	var grid := _grid([_straight(3, {"flags": RoadGeometry.FLAG_TUNNEL})])
	assert_eq((RoadRibbons.mesh(grid)["points"] as PackedVector2Array).size(), 0)
	assert_eq(FeatureRibbonPlanner.lines(grid, KIND_ROAD).size(), 0)


func test_the_node_is_one_mesh_with_one_material() -> void:
	var node := FeatureRibbons.build(
		_grid([_straight(3), _straight(5, {"points": _line(Vector2(0, -80), Vector2(0, 80))})]),
		KIND_ROAD,
		_flat_drape,
		_ground()
	)
	assert_eq(node.name, &"Roads")
	assert_eq((node.mesh as ArrayMesh).get_surface_count(), 1)
	var material := (node.mesh as ArrayMesh).surface_get_material(0) as ShaderMaterial
	assert_eq(material.get_shader_parameter(&"real_roads"), true)
	node.free()
