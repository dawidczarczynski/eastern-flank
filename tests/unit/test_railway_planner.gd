# gdlint: disable=max-public-methods
extends TestCase
## The railways as geometry (TASK-219b, RailwayPlanner / RailwayMesh): widths from RailStyles,
## embankments and cuttings that meet the terrain, decks over water and roads, tunnels, dismantled
## lines, level crossings, determinism.

const Fixtures := preload("res://tests/fixtures.gd")
const Lines := preload("res://tests/unit/test_rail_lines.gd")
const ALL := Rect2(-5000, -5000, 10000, 10000)


func assert_near(actual: float, expected: float, within: float, message := "") -> void:
	assert_true(absf(actual - expected) <= within, "%f is not %f %s" % [actual, expected, message])


func after_each() -> void:
	MapScale.reset()


static func flat(points: PackedVector2Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(points.size())
	out.fill(20.0)
	return out


## A trough 8.5 m deep at x = -700 and a ridge 8.5 m high at x = 700, across the line.
static func waves(points: PackedVector2Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for p in points:
		out.append(
			(
				20.0
				- 8.5 * exp(-pow((p.x + 700.0) / 45.0, 2.0))
				+ 8.5 * exp(-pow((p.x - 700.0) / 45.0, 2.0))
			)
		)
	return out


static func _planner(grid: HexGrid, ground := flat, water: WaterTerrain = null) -> RailwayPlanner:
	return RailwayPlanner.new(grid, ground, water)


static func _roads(points: PackedVector2Array, klass: int, flags := 0) -> RoadGeometry:
	var roads := RoadGeometry.new()
	roads.run_way_ids.append(1)
	roads.run_starts.append(0)
	roads.run_sizes.append(points.size())
	roads.run_classes.append(klass)
	roads.run_surfaces.append(1)
	roads.run_widths.append(0.0)
	roads.run_width_sources.append(RoadGeometry.WidthSource.CLASS_DEFAULT)
	roads.run_flags.append(flags)
	roads.run_layers.append(0)
	roads.run_points = points
	return roads


## Parts of the track arrays: metres across of the vertices whose code has `part`.
static func _across(track: Dictionary, part: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var uv: PackedVector2Array = track["uv"]
	var info: PackedFloat32Array = track["custom1"]
	for k in uv.size():
		if int(info[4 * k + 3]) / 8 == part:
			out.append(uv[k].y)
	return out


func test_the_shipped_numbers() -> void:
	var styles := RailStyles.load_default()
	assert_eq(styles.track_spacing_m, 4.2)
	assert_near(styles.sleeper_pitch_m, 0.6, 1e-6)
	for kind: int in [1, 2, 3, 4, 5, 7]:
		assert_eq(styles.class_style(kind).kind, kind)
	var main := styles.class_style(RailStyle.Kind.MAIN)
	assert_eq(main.ballast_m, 4.2)
	assert_eq(main.shoulder_m, 6.0)
	assert_near(main.gauge_m, 1.435, 1e-6)
	assert_eq(main.max_grade, 0.025)
	assert_true(styles.class_style(RailStyle.Kind.SIDING).shoulder_m < main.shoulder_m)


func test_bed_width_and_track_spacing_in_metres() -> void:
	var single := _planner(Lines.rail_grid(Lines.straight())).plan(ALL)
	for a in _across(single["track"], RailwayMesh.Part.BED):
		assert_near(absf(a), 3.0, 0.001)
	var double := _planner(
		Lines.rail_grid(Lines.straight(), RailStyle.Kind.MAIN, RailStyle.FLAG_DOUBLE)
	)
	var track: Dictionary = double.plan(ALL)["track"]
	for a in _across(track, RailwayMesh.Part.BED):
		assert_near(absf(a), 3.0 + 2.1, 0.001)
	assert_near((track["custom0"] as PackedFloat32Array)[3] * 2.0, 4.2, 0.001, "track centres")
	var siding := _planner(
		Lines.rail_grid(Lines.straight(), RailStyle.Kind.SIDING, RailStyle.FLAG_DOUBLE)
	)
	for a in _across(siding.plan(ALL)["track"], RailwayMesh.Part.BED):
		assert_near(absf(a), 2.1, 0.001, "a siding is a single, narrower track")
	# The vertices lie that far apart in world units.
	var v: PackedVector3Array = single["track"]["vertices"]
	assert_near(v[0].distance_to(v[1]), MapScale.to_units(6.0), 1e-5)


func test_the_planner_takes_the_widths_from_the_data() -> void:
	var planner := _planner(Lines.rail_grid(Lines.straight()))
	planner.styles = planner.styles.duplicate(true) as RailStyles
	planner.styles.classes = [planner.styles.class_style(1).duplicate() as RailClassStyle]
	planner.styles.classes[0].shoulder_m = 9.0
	for a in _across(planner.plan(ALL)["track"], RailwayMesh.Part.BED):
		assert_near(absf(a), 4.5, 0.001)


func test_the_shader_gets_the_numbers_of_the_data() -> void:
	var made := Railways.material(RailStyles.load_default(), null)
	assert_near((made.get_shader_parameter(&"gauge_m") as PackedFloat32Array)[1], 1.435, 1e-5)
	assert_near((made.get_shader_parameter(&"ballast_m") as PackedFloat32Array)[1], 4.2, 1e-5)
	assert_near(float(made.get_shader_parameter(&"sleeper_pitch_m")), 0.6, 1e-6)
	assert_true(made.render_priority < 0, "under the roads")


func test_flat_ground_has_only_the_ribbon_on_the_ground() -> void:
	var planner := _planner(Lines.rail_grid(Lines.straight()))
	var made := planner.plan(ALL)
	assert_eq((made["bank"][0] as PackedVector3Array).size(), 0)
	assert_eq((made["concrete"][0] as PackedVector3Array).size(), 0)
	for h in planner.tracks[0].height:
		assert_near(h, 20.0, 0.05)
	assert_true(RailwayMesh.LIFT_M < RoadRibbons.lift_m(1), "a road lies over the rails")


func test_slopes_meet_the_terrain() -> void:
	var planner := _planner(Lines.rail_grid(Lines.straight()), waves)
	var made := planner.plan(ALL)
	var track := planner.tracks[0]
	var most_fill := 0.0
	var most_cut := 0.0
	for k in track.points.size():
		most_fill = maxf(most_fill, track.height[k] - track.ground[k])
		most_cut = maxf(most_cut, track.ground[k] - track.height[k])
	assert_true(most_fill > 3.0, "fill %f" % most_fill)
	assert_true(most_cut > 3.0, "cut %f" % most_cut)
	var mpu := MapScale.metres_per_unit
	# Embankment: every corner is on the bed's edge or on the terrain.
	var bank: PackedVector3Array = made["bank"][0]
	assert_true(bank.size() > 0)
	var feet := 0
	for v in bank:
		var ground := waves(PackedVector2Array([Vector2(v.x, v.z) * mpu]))[0]
		if absf(v.z * mpu) > 3.01:
			assert_near(v.y * mpu, ground, 0.1, "foot on the terrain")
			feet += 1
		assert_true(v.y * mpu > ground - 0.1, "nothing under the terrain")
	assert_true(feet > 0)
	# Cutting: its upper edge is on the terrain, its lower one on the bed.
	var data: Dictionary = made["track"]
	var vertices: PackedVector3Array = data["vertices"]
	var uv: PackedVector2Array = data["uv"]
	var info: PackedFloat32Array = data["custom1"]
	var below: PackedFloat32Array = data["custom0"]
	var tops := 0
	for k in vertices.size():
		if int(info[4 * k + 3]) / 8 != RailwayMesh.Part.SLOPE:
			continue
		var p := vertices[k] * mpu
		var ground := waves(PackedVector2Array([Vector2(p.x, p.z)]))[0]
		if absf(uv[k].y) < 3.01 and below[4 * k + 2] == 0.0:
			continue  # the cutting ends here, on the bed's edge
		assert_near(p.y + below[4 * k + 2], ground, 0.1)
		if absf(uv[k].y) > 3.01:
			tops += 1
			assert_near(p.y, ground, 0.1, "the edge meets the terrain")
	assert_true(tops > 0)


func test_slope_is_one_to_one_and_a_half() -> void:
	var planner := _planner(Lines.rail_grid(Lines.straight()), waves)
	planner.solve()
	var track := planner.tracks[0]
	var need := PackedInt32Array(range(track.points.size()))
	var sections := RailwayMesh._sections(track, need, planner.styles.slope, waves)
	for k in need:
		var i := sections.slot[k] + 1
		var rise := absf(track.height[k] - sections.toe[i].y)
		if rise > 1.0:
			assert_near((sections.reach[i] - 3.0) / rise, 1.5, 0.05)


func test_chunks_join_without_gap_or_overlap() -> void:
	var planner := _planner(Lines.rail_grid(Lines.straight()), waves)
	var whole := (planner.plan(ALL)["track"]["indices"] as PackedInt32Array).size()
	var sum := 0
	for x in range(-3, 3):
		var rect := Rect2(x * 1000.0, -5000, 1000, 10000)
		sum += (planner.plan(rect)["track"]["indices"] as PackedInt32Array).size()
	assert_eq(sum, whole)


func test_a_deck_over_the_river_clears_the_water() -> void:
	var water := Fixtures.lake_and_rivers_water(MapScale.metres_per_unit)
	var net := water.network
	# A railway row that crosses a reach of the fixture.
	for r in range(-12, 13):
		var path: Array[Vector2i] = []
		var from := -14 - mini(r, 0)
		var to := 14 - maxi(r, 0)
		for q in range(from, to + 1):
			path.append(Vector2i(q, r))
		var grid := Lines.rail_grid(path)
		var before := WaterBridges.sites(grid, water)
		var planner := _planner(grid, flat, water)
		planner.solve()
		if planner.tracks[0].decks.is_empty():
			continue
		assert_eq(WaterBridges.sites(grid, water), before, "road bridges unchanged")
		assert_eq(before, WaterBridges.sites(Fixtures.plains_grid(14), water))
		var track := planner.tracks[0]
		var deck := track.decks[0]
		var middle := (deck.x + deck.y) * 0.5
		var k := track.along.bsearch(middle)
		var at := track.points[k - 1].lerp(
			track.points[k], inverse_lerp(track.along[k - 1], track.along[k], middle)
		)
		var level := net.surface_at(at)
		assert_false(is_nan(level), "the deck's middle is over water")
		var surface := water.water_level_at(at.x / 144.3375673, at.y / 144.3375673) * 144.3375673
		assert_true(
			track.height[k] >= surface + Bridges.DECK_CLEARANCE_M + RoadElevation.DECK_M - 0.01
		)
		assert_true((planner.plan(ALL)["concrete"][0] as PackedVector3Array).size() > 0)
		return
	assert_true(false, "no row of the fixture crosses a river")


func _crossing(flags: int, structure: int, points: Array[RailPoint] = []) -> RailwayPlanner:
	var grid := Lines.rail_grid(
		Lines.straight(), RailStyle.Kind.MAIN, structure << RailStyle.STRUCTURE_SHIFT
	)
	grid.set_rail_points(points)
	grid.set_roads(
		_roads(PackedVector2Array([Vector2(20, -400), Vector2(20, 0), Vector2(20, 400)]), 3, flags)
	)
	var all := func(_rect: Rect2) -> PackedInt32Array: return PackedInt32Array([0])
	var planner := RailwayPlanner.new(grid, flat, null, all)
	planner.solve()
	return planner


func test_a_bridge_tile_lifts_the_track_over_the_road() -> void:
	var planner := _crossing(0, RailStyle.Structure.BRIDGE)
	var track := planner.tracks[0]
	assert_eq(track.decks.size(), 1)
	var most := 0.0
	for k in track.points.size():
		most = maxf(most, track.height[k] - 20.0)
		if k > 0:
			var step := track.along[k] - track.along[k - 1]
			assert_true(absf(track.height[k] - track.height[k - 1]) <= 0.025 * step + 0.003)
	assert_near(most, planner.styles.road_clearance_m, 0.01)
	var made := planner.plan(ALL)
	assert_true((made["concrete"][0] as PackedVector3Array).size() > 0)
	assert_true((made["bank"][0] as PackedVector3Array).size() > 0, "ramps on embankments")


func test_a_level_crossing_or_a_road_bridge_stays_at_grade() -> void:
	var on_record: Array[RailPoint] = [
		RailPoint.make(RailPoint.Kind.LEVEL_CROSSING, "", Vector2(20, 0))
	]
	for planner: RailwayPlanner in [
		_crossing(0, RailStyle.Structure.NONE),
		_crossing(0, RailStyle.Structure.BRIDGE, on_record),
		_crossing(RoadGeometry.FLAG_BRIDGE, RailStyle.Structure.NONE),
	]:
		assert_eq(planner.tracks[0].decks.size(), 0)
		for h in planner.tracks[0].height:
			assert_near(h, 20.0, 0.05)


func test_nothing_is_drawn_in_a_tunnel_and_it_has_two_portals() -> void:
	var grid := Lines.rail_grid(Lines.straight())
	var flags := RailStyle.Structure.TUNNEL << RailStyle.STRUCTURE_SHIFT
	for q in [-1, 0, 1]:
		grid.set_rail_style(Vector2i(q, 0), RailStyle.make(RailStyle.Kind.MAIN, flags))
	var planner := _planner(grid)
	var made := planner.plan(ALL)
	assert_eq(planner.tracks[0].tunnels.size(), 1)
	var span := planner.tracks[0].tunnels[0]
	assert_true(span.y - span.x > 600.0)
	var uv: PackedVector2Array = made["track"]["uv"]
	var info: PackedFloat32Array = made["track"]["custom1"]
	var dark := 0
	for k in uv.size():
		if int(info[4 * k + 3]) / 8 == RailwayMesh.Part.DARK:
			dark += 1
			continue
		assert_false(uv[k].x > span.x + 0.1 and uv[k].x < span.y - 0.1, "%f" % uv[k].x)
	assert_eq(dark, 8, "two dark openings")
	assert_true((made["concrete"][0] as PackedVector3Array).size() > 0)


func test_a_dismantled_line_is_a_strip_without_rails() -> void:
	var styles := RailStyles.load_default()
	assert_eq(styles.class_style(RailStyle.Kind.DISMANTLED).surface, RailClassStyle.Surface.GRASS)
	var made := _planner(Lines.rail_grid(Lines.straight(), RailStyle.Kind.DISMANTLED), waves).plan(
		ALL
	)
	var info: PackedFloat32Array = made["track"]["custom1"]
	for k in range(3, info.size(), 4):
		assert_eq(int(info[k]) % 8, RailStyle.Kind.DISMANTLED)
	assert_true((made["bank"][0] as PackedVector3Array).size() > 0, "its embankment stays")


func test_a_branch_meets_its_line_at_the_same_height() -> void:
	var grid := Lines.rail_grid(Lines.straight())
	Lines.rail_grid(
		[Vector2i(0, 0), Vector2i(1, -1), Vector2i(2, -2), Vector2i(3, -3)],
		RailStyle.Kind.SIDING,
		0,
		grid
	)
	var planner := _planner(grid, waves)
	planner.solve()
	var branch := planner.tracks[1]
	var k := 0 if branch.line.joins_first else branch.points.size() - 1
	var main := planner.tracks[0]
	var best := INF
	var height := 0.0
	for j in main.points.size():
		var d := main.points[j].distance_to(branch.points[k])
		if d < best:
			best = d
			height = main.height[j]
	assert_near(branch.height[k], height, 0.3)


func test_same_map_same_output_and_none_without_rail() -> void:
	var a := _planner(Lines.rail_grid(Lines.stairs()), waves).plan(ALL)
	var b := _planner(Lines.rail_grid(Lines.stairs()), waves).plan(ALL)
	assert_eq(a["track"]["vertices"], b["track"]["vertices"])
	assert_eq(a["bank"][0], b["bank"][0])
	assert_true(_planner(Fixtures.plains_grid(2)).is_empty())


func test_the_view_draws_at_most_three_nodes_a_chunk() -> void:
	var view := Fixtures.map_view(Lines.rail_grid(Lines.straight(3), 1, 0, Fixtures.plains_grid(4)))
	var railways := view.railways()
	assert_true(railways != null)
	view.chunks().finish_all()
	var per_chunk := {}
	for node in railways.chunk_nodes():
		var chunk := String(node.name).split("_", true, 1)[1]
		per_chunk[chunk] = int(per_chunk.get(chunk, 0)) + 1
	assert_true(per_chunk.size() > 0)
	for chunk: String in per_chunk:
		assert_true(per_chunk[chunk] <= 3)
	view.chunks().clear()
	view.free()
	var plain := Fixtures.map_view(Fixtures.plains_grid(1))
	assert_true(plain.railways() == null)
	plain.chunks().clear()
	plain.free()


## Off the map the terrain answers 0 m: that must neither pull the line down nor be drawn.
func test_the_end_of_the_map_does_not_bend_the_profile() -> void:
	var mpu := MapScale.metres_per_unit
	for dir in 3:
		var path: Array[Vector2i] = []
		for n in range(-14, 15):
			path.append(Hex.DIRECTIONS[dir] * n)
		var grid := Lines.rail_grid(path)
		for end: Vector2i in [path[0], path[-1]]:
			grid.set_rail_links(end, (1 << dir) | (1 << (dir + 3)))
		# The terrain ends a hair before the outer hex side, on which the line's last sample lies.
		var ground := func(points: PackedVector2Array) -> PackedFloat32Array:
			var out := PackedFloat32Array()
			for p in points:
				var q := p * 1.00001 / mpu
				var on := grid.has_tile(Hex.from_world(Vector3(q.x, 0.0, q.y), Hex.SIZE))
				out.append(60.0 if on else 0.0)
			return out
		var planner := _planner(grid, ground)
		planner.solve()
		for track in planner.tracks:
			for k in track.points.size():
				assert_near(track.height[k], 60.0, 0.05, "at %.0f m" % track.along[k])
		var made := planner.plan(ALL)
		assert_true((made["track"]["vertices"] as PackedVector3Array).size() > 0)
		for v: Vector3 in made["track"]["vertices"]:
			assert_near(v.y * mpu, 60.0, 0.1)


## The shader needs the ground's rise along the track to find where a view ray enters a cutting.
func test_the_vertices_carry_the_rise_of_the_ground() -> void:
	var slope := func(points: PackedVector2Array) -> PackedFloat32Array:
		var out := PackedFloat32Array()
		for p in points:
			out.append(100.0 + 0.1 * p.x)
		return out
	var track: Dictionary = _planner(Lines.rail_grid(Lines.straight()), slope).plan(ALL)["track"]
	var custom: PackedFloat32Array = track["custom0"]
	var colours: PackedColorArray = track["colours"]
	assert_true(colours.size() > 0)
	for k in colours.size():
		# Along the track = (right.z, -right.x).
		assert_near(colours[k].a - 0.5, 0.1 * signf(custom[4 * k + 1]), 0.005)


## The foot of an embankment fades by its distance from it (UV = metres up the slope, its length),
## and where the embankment stops at a deck a wing wall closes it on both sides.
func test_the_slopes_know_their_foot_and_end_in_wing_walls() -> void:
	var planner := _planner(Lines.rail_grid(Lines.straight()), waves)
	var made := planner.plan(ALL)
	var foot := 0
	var top := 0
	var uvs: PackedVector2Array = made["bank"][2]
	for uv in uvs:
		foot += int(uv.x == 0.0 and uv.y > 1.0)
		top += int(uv.x == uv.y and uv.y > 1.0)
	assert_eq(uvs.size(), (made["bank"][0] as PackedVector3Array).size())
	assert_true(foot > 0 and top > 0, "%d at the foot, %d at the top" % [foot, top])
	var before := (made["concrete"][0] as PackedVector3Array).size()
	var track := planner.tracks[0]
	var lowest := 0
	for k in track.points.size():
		if track.height[k] - track.ground[k] > track.height[lowest] - track.ground[lowest]:
			lowest = k
	track.decks.append(Vector2(track.along[lowest - 1], track.along[lowest + 1]))
	made = planner.plan(ALL)
	# Two ends, two sides, one quad (six vertices) each.
	assert_eq((made["concrete"][0] as PackedVector3Array).size() - before, 24)
