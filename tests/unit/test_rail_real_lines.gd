extends TestCase
## The railways of a map with real lines (TASK-305): RailLines follows them, bridges and tunnels are
## as long as in the data, tracks side by side share a bed; a map without them keeps the course
## rebuilt from the hex links (test_rail_lines.gd).

const Geometry := preload("res://tests/unit/test_rail_geometry.gd")
const Lines := preload("res://tests/unit/test_rail_lines.gd")
const Planner := preload("res://tests/unit/test_railway_planner.gd")
const ALL := Rect2(-5000, -5000, 10000, 10000)
const MAIN := RailStyle.Kind.MAIN
const SIDING := RailStyle.Kind.SIDING


func assert_near(actual: float, expected: float, within: float, message := "") -> void:
	assert_true(absf(actual - expected) <= within, "%f is not %f %s" % [actual, expected, message])


func after_each() -> void:
	MapScale.reset()


## A plains map with hex links along r = 0 and the real lines `runs` (Geometry.rails).
static func _grid(runs: Array) -> HexGrid:
	var grid := Lines.rail_grid(Lines.straight())
	grid.set_rails(Geometry.rails(runs))
	return grid


## A line west to east at `z` with a stretch of `flags` from x = 100 to x = 160.
static func _with_span(flags: int, id := 1, z := 0.0, kind := MAIN) -> Array:
	return [
		[id, 0, [Vector2(-900, z), Vector2(100, z)], kind, 1, 0],
		[id, 1, [Vector2(100, z), Vector2(160, z)], kind, 1, flags],
		[id, 2, [Vector2(160, z), Vector2(900, z)], kind, 1, 0],
	]


static func _planned(grid: HexGrid, ground := Planner.flat) -> RailwayPlanner:
	var planner := RailwayPlanner.new(grid, ground)
	planner.solve()
	return planner


func test_real_lines_win_over_the_hex_links() -> void:
	var line := [Vector2(-900, 300), Vector2(0, 330), Vector2(900, 200)]
	var grid := _grid([[1, 0, line, SIDING, 1, 0]])
	var lines := RailLines.build(grid)
	assert_eq(lines.size(), 1)
	assert_true(lines[0].exact)
	assert_eq(int(lines[0].kinds[3]), SIDING)
	assert_eq(lines[0].points[0], line[0])
	assert_eq(lines[0].points[-1], line[2])
	grid.set_rails(null)
	lines = RailLines.build(grid)
	assert_false(lines[0].exact)
	assert_near(lines[0].points[9].y, 0.0, 0.1, "rebuilt from the links")
	grid.set_rails(RailGeometry.new())
	assert_false(RailLines.build(grid)[0].exact, "empty data is no data")


func test_the_line_is_smooth_and_stays_on_the_data() -> void:
	var points := PackedVector2Array()
	for k in 30:
		points.append(Vector2(sin(k / 12.0), cos(k / 12.0)) * 500.0)
	var line := RailLines.build(_grid([[1, 0, points, MAIN, 1, 0]]))[0]
	assert_true(Lines.most_turn(line) < 0.05, "%f" % Lines.most_turn(line))
	for k in line.points.size():
		if k > 0:
			assert_true(line.along[k] - line.along[k - 1] <= RailLines.STEP_M + 0.01)
		var off := INF
		for j in range(1, points.size()):
			var on := Geometry2D.get_closest_point_to_segment(
				line.points[k], points[j - 1], points[j]
			)
			off = minf(off, on.distance_to(line.points[k]))
		assert_true(off <= RailLines.ROUND_M + 0.01, "%f" % off)


func test_spans_and_level_crossings_are_where_the_data_has_them() -> void:
	var grid := _grid(_with_span(RailGeometry.FLAG_BRIDGE))
	(
		grid
		. set_rail_points(
			[
				RailPoint.make(RailPoint.Kind.LEVEL_CROSSING, "", Vector2(-300, 2.1)),
				RailPoint.make(RailPoint.Kind.LEVEL_CROSSING, "", Vector2(-300, 60)),
				RailPoint.make(RailPoint.Kind.STATION, "S", Vector2(-200, 0)),
			]
		)
	)
	var line := RailLines.build(grid)[0]
	assert_eq(line.points.size() > 100, true, "three runs are one line")
	assert_eq(line.spans.size(), 1)
	assert_near(line.spans[0].x, 1000.0, 0.01)
	assert_near(line.spans[0].y, 1060.0, 0.01)
	assert_eq(int(line.spans[0].z), RailStyle.Structure.BRIDGE)
	assert_eq(line.level.size(), 1)
	assert_near(line.level[0], 600.0, 0.01)


func test_a_double_track_is_one_line_with_two_tracks() -> void:
	var line := RailLines.build(_grid([[1, 0, [Vector2(-900, 0), Vector2(900, 0)], MAIN, 2, 0]]))[0]
	for d in line.double:
		assert_near(d, 1.0, 0.0)


func test_a_deck_is_as_long_as_the_bridge() -> void:
	var track := _planned(_grid(_with_span(RailGeometry.FLAG_BRIDGE))).tracks[0]
	assert_eq(track.decks.size(), 1)
	assert_near(track.decks[0].x, 1000.0, 0.01)
	assert_near(track.decks[0].y, 1060.0, 0.01)


func test_a_tunnel_is_as_long_as_in_the_data_and_a_passage_is_none() -> void:
	var track := _planned(_grid(_with_span(RailGeometry.FLAG_TUNNEL))).tracks[0]
	assert_eq(track.tunnels.size(), 1)
	assert_near(track.tunnels[0].y - track.tunnels[0].x, 60.0, 0.01)
	track = _planned(_grid(_with_span(RailGeometry.FLAG_PASSAGE))).tracks[0]
	assert_eq(track.tunnels.size() + track.gaps.size(), 0)


func test_the_front_of_a_tunnel_in_a_cutting_is_drawn_through_the_ground() -> void:
	# The hill over the tunnel starts before its portals.
	var hill := func(points: PackedVector2Array) -> PackedFloat32Array:
		var out := PackedFloat32Array()
		for p in points:
			out.append(20.0 + 12.0 * exp(-pow((p.x - 130.0) / 60.0, 2.0)))
		return out
	var planner := _planned(_grid(_with_span(RailGeometry.FLAG_TUNNEL)), hill)
	var made: Dictionary = planner.plan(ALL)["track"]
	var info: PackedFloat32Array = made["custom1"]
	var below: PackedFloat32Array = made["custom0"]
	var walls := 0
	var deepest := 0.0
	for k in (made["uv"] as PackedVector2Array).size():
		if int(info[4 * k + 3]) / 8 == RailwayMesh.Part.WALL:
			walls += 1
			deepest = maxf(deepest, below[4 * k + 2])
	assert_eq(walls, 24, "three faces at each end")
	assert_true(deepest > 1.0, "%f" % deepest)


func test_a_bridge_passes_over_another_railway() -> void:
	var runs := _with_span(RailGeometry.FLAG_BRIDGE)
	runs.append([2, 0, [Vector2(130, -800), Vector2(130, 800)], SIDING, 1, 0])
	var planner := _planned(_grid(runs))
	var upper := planner.tracks[0]
	var lower := planner.tracks[1]
	for k in upper.points.size():
		if upper.inside(upper.decks, upper.along[k]):
			assert_near(upper.height[k] - 20.0, planner.styles.road_clearance_m, 0.01, "level")
	for h in lower.height:
		assert_near(h, 20.0, 0.05, "the lower one stays on the ground")


func test_tracks_side_by_side_share_one_bed() -> void:
	var runs := [
		[1, 0, [Vector2(-900, 0), Vector2(900, 0)], MAIN, 2, 0],
		[2, 0, [Vector2(-600, 6.6), Vector2(600, 6.6)], SIDING, 1, 0],
		[3, 0, [Vector2(-600, 40), Vector2(600, 40)], SIDING, 1, 0],
	]
	var slope := func(points: PackedVector2Array) -> PackedFloat32Array:
		var out := PackedFloat32Array()
		for p in points:
			out.append(20.0 + p.y * 0.2)
		return out
	var planner := _planned(_grid(runs), slope)
	var main := planner.tracks[0]
	var beside := planner.tracks[1]
	var k := main.along.bsearch(900.0)
	var j := beside.along.bsearch(600.0)
	assert_near(beside.points[j].y, 6.6, 0.001)
	assert_near(main.half[k] + beside.half[j], 6.6, 0.01, "the beds meet without overlapping")
	assert_near(main.height[k], beside.height[j], 0.01)
	assert_eq(int(main.beside[k]), 2, "on its right")
	assert_eq(int(beside.beside[j]), 1, "on its left")
	assert_eq(int(planner.tracks[2].beside[5]), 0)


## A siding that runs into the main line crosses its middle there by centimetres: both keep the
## slopes of their cutting on both sides, or gaps open beside the main line.
func test_a_track_that_runs_into_another_leaves_its_slopes() -> void:
	var branch := [Vector2(-600, 40), Vector2(-100, 0.05), Vector2(-60, -0.05), Vector2(0, 0)]
	var runs := [
		[1, 0, [Vector2(-900, 0), Vector2(900, 0)], MAIN, 1, 0],
		[2, 0, branch, SIDING, 1, 0],
	]
	var main := _planned(_grid(runs)).tracks[0]
	for k in main.points.size():
		var x := main.points[k].x
		if x > -95.0:
			assert_eq(int(main.beside[k]), 0, "at %.1f" % x)


func test_even_ground_needs_few_samples_and_the_same_map_gives_the_same_arrays() -> void:
	var a := _planned(_grid(_with_span(RailGeometry.FLAG_BRIDGE)))
	var b := _planned(_grid(_with_span(RailGeometry.FLAG_BRIDGE)))
	assert_eq(a.plan(ALL)["track"]["vertices"], b.plan(ALL)["track"]["vertices"])
	var track := a.tracks[0]
	assert_true(track.points.size() < 90, "%d samples" % track.points.size())
	for k in range(1, track.points.size()):
		assert_true(track.along[k] - track.along[k - 1] <= RailwayPlanner.THIN_LENGTH_M + 0.01)


## The drawn tracks of the station of Suwałki against the lines of the layer (the importer's test
## compares those with OSM), and against the buildings.
func test_the_suwalki_station_is_drawn_on_its_lines_beside_its_buildings() -> void:
	var layer := TacticalLayer.find(&"suwalki_tactical")
	var region := Rect2i(680, 678, 40, 30)
	var grid := layer.region_grid(region)
	var rails := RegionRails.cut(layer, region)
	grid.set_rails(rails)
	MapScale.metres_per_unit = layer.metres_per_world_unit()
	var cells := {}
	var first := 0
	for size in rails.run_sizes:
		for k in range(first + 1, first + size):
			var a := rails.run_points[k - 1]
			var b := rails.run_points[k]
			for t in ceili(a.distance_to(b) / 10.0) + 1:
				var cell := Vector2i((a.move_toward(b, t * 10.0) / 20.0).floor())
				(cells.get_or_add(cell, {}) as Dictionary)[k] = true
		first += size
	var lines := RailLines.build(grid)
	assert_true(lines.size() > 50)
	var off := PackedFloat32Array()
	for line in lines:
		for n in range(0, line.points.size(), 3):
			var p := line.points[n]
			var best := 100.0
			var cell := Vector2i((p / 20.0).floor())
			for x in range(cell.x - 1, cell.x + 2):
				for y in range(cell.y - 1, cell.y + 2):
					for k: int in cells.get(Vector2i(x, y), {}):
						var on := Geometry2D.get_closest_point_to_segment(
							p, rails.run_points[k - 1], rails.run_points[k]
						)
						best = minf(best, on.distance_to(p))
			off.append(best)
	off.sort()
	assert_true(off[int(off.size() * 0.99)] < 0.5, "p99 %f m" % off[int(off.size() * 0.99)])
	_no_main_line_in_a_building(lines, RegionBuildings.cut(layer, region, 0.0))


func _no_main_line_in_a_building(lines: Array[RailLines.Line], buildings: BuildingGeometry) -> void:
	var cells := {}
	for line in lines:
		for k in range(1, line.points.size()):
			if int(line.kinds[k]) == MAIN and line.structures[k] != RailStyle.Structure.TUNNEL:
				var cell := Vector2i((line.points[k] / 20.0).floor())
				(cells.get_or_add(cell, []) as Array).append([line.points[k - 1], line.points[k]])
	assert_true(cells.size() > 100)
	for i in buildings.count():
		if buildings.is_point(i):
			continue
		var box := buildings.bounds(i).grow(10.0)
		var low := Vector2i((box.position / 20.0).floor())
		var high := Vector2i((box.end / 20.0).floor())
		for x in range(low.x, high.x + 1):
			for y in range(low.y, high.y + 1):
				for part: Array in cells.get(Vector2i(x, y), []):
					var ring := buildings.outer_ring(i)
					var hit := Geometry2D.is_point_in_polygon(part[1], ring)
					for n in ring.size():
						var end := ring[(n + 1) % ring.size()]
						hit = (
							hit
							or (
								Geometry2D.segment_intersects_segment(
									part[0], part[1], ring[n], end
								)
								!= null
							)
						)
					assert_false(hit, "building %d" % buildings.ids[i])
