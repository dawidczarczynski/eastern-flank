extends TestCase
## What stands along the railways (TASK-219c, RailwayFurniturePlanner / RailwayFurnitureMesh): every
## kind by the numbers of the rules, clear of roads, buildings and other tracks.

const Earthworks := preload("res://tests/unit/test_railway_earthworks.gd")
const Elevation := preload("res://tests/unit/test_road_elevation.gd")
const Fixtures := preload("res://tests/fixtures.gd")
const Geometry := preload("res://tests/unit/test_rail_geometry.gd")
const Lines := preload("res://tests/unit/test_rail_lines.gd")
const Planner := preload("res://tests/unit/test_railway_planner.gd")
const ALL := Rect2(-5000, -5000, 10000, 10000)
const MAIN := RailStyle.Kind.MAIN
const SIDING := RailStyle.Kind.SIDING
const WIRED := RailGeometry.FLAG_ELECTRIFIED
const Furniture := preload("res://src/presentation/railway_furniture_planner.gd")


func after_each() -> void:
	MapScale.reset()


## Real lines `runs` (Geometry.rails) with their furniture; `roads`, `points`, `built_up` optional.
static func _made(
	runs: Array,
	roads: RoadGeometry = null,
	points: Array[RailPoint] = [],
	town := false,
	rules: RailwayFurnitureRules = null
) -> RailwayFurniturePlanner:
	var grid := Lines.rail_grid(Lines.straight())
	grid.set_rails(Geometry.rails(runs))
	grid.set_rail_points(points)
	var runs_in := Callable()
	if roads != null:
		grid.set_roads(roads)
		runs_in = func(_rect: Rect2) -> PackedInt32Array:
			return PackedInt32Array(range(roads.run_count()))
	var railways := RailwayPlanner.new(grid, Planner.flat, null, runs_in)
	return RailwayFurniturePlanner.new(
		railways,
		rules if rules != null else RailwayFurnitureRules.load_default(),
		points,
		func(_p: Vector2) -> bool: return town
	)


static func _line(flags := 0, tracks := 1, kind := MAIN, z := 0.0, id := 1) -> Array:
	return [id, 0, [Vector2(-900, z), Vector2(900, z)], kind, tracks, flags]


static func _of(planner: RailwayFurniturePlanner, kind: int) -> Array[RailwayFurniturePlanner.Item]:
	var out: Array[RailwayFurniturePlanner.Item] = []
	for item in planner.plan_rect(ALL):
		if item.kind == kind:
			out.append(item)
	return out


static func _road(x: float, klass: int, flags := 0) -> RoadGeometry:
	var roads := RoadGeometry.new()
	Elevation.add_run(roads, PackedVector2Array([Vector2(x, -300), Vector2(x, 300)]), klass, flags)
	return roads


static func _level(x: float) -> Array[RailPoint]:
	return [RailPoint.make(RailPoint.Kind.LEVEL_CROSSING, "", Vector2(x, 0))]


func test_masts_every_60_m_on_an_electrified_line_only() -> void:
	var masts := _of(_made([_line(WIRED)]), Furniture.Kind.MAST)
	assert_eq(masts.size(), 29, "1800 m, none at the very ends")
	for k in masts.size():
		assert_true(absf(absf(masts[k].at.y) - 3.2) < 0.01, "beside the track")
		if k > 0:
			assert_true(absf(masts[k].at.x - masts[k - 1].at.x - 60.0) < 1.0)
	assert_true(_of(_made([_line(WIRED)]), Furniture.Kind.WIRE).size() > 0)
	for kind: int in [Furniture.Kind.MAST, Furniture.Kind.PORTAL, Furniture.Kind.WIRE]:
		assert_eq(_of(_made([_line()]), kind).size(), 0, "not electrified")


func test_the_numbers_come_from_the_rules() -> void:
	var rules := RailwayFurnitureRules.load_default().duplicate() as RailwayFurnitureRules
	rules.mast_spacing_m = 90.0
	rules.mast_offset_m = 4.0
	var masts := _of(_made([_line(WIRED)], null, [], false, rules), Furniture.Kind.MAST)
	assert_eq(masts.size(), 19)
	assert_true(absf(absf(masts[0].at.y) - 4.0) < 0.01)


func test_no_mast_on_a_bridge_and_no_wire_in_a_tunnel() -> void:
	for flag: int in [RailGeometry.FLAG_BRIDGE, RailGeometry.FLAG_TUNNEL]:
		var planner := _made(
			[
				[1, 0, [Vector2(-900, 0), Vector2(100, 0)], MAIN, 1, WIRED],
				[1, 1, [Vector2(100, 0), Vector2(400, 0)], MAIN, 1, WIRED | flag],
				[1, 2, [Vector2(400, 0), Vector2(900, 0)], MAIN, 1, WIRED],
			]
		)
		var masts := _of(planner, Furniture.Kind.MAST)
		assert_true(masts.size() > 10)
		for mast in masts:
			assert_true(mast.at.x < 100.0 or mast.at.x > 400.0, "%s" % mast.at)
		var inside := 0
		for wire in _of(planner, Furniture.Kind.WIRE):
			inside += int(wire.at.x > 110.0 and wire.at.x < 390.0)
		assert_eq(inside == 0, flag == RailGeometry.FLAG_TUNNEL)


func test_a_double_track_has_a_portal_at_every_fourth_place() -> void:
	var planner := _made([_line(WIRED, 2)])
	var portals := _of(planner, Furniture.Kind.PORTAL)
	assert_eq(portals.size(), 7)
	assert_true(absf(portals[1].at.x - portals[0].at.x - 240.0) < 1.0)
	assert_true(portals[0].extent.x > 2.1 + 3.0, "it spans both tracks")
	var masts := _of(planner, Furniture.Kind.MAST)
	assert_eq(masts.size(), 2 * (29 - 7), "one for each track in between")


func test_signals_stand_200_m_before_a_crossing_and_a_station() -> void:
	var station: Array[RailPoint] = [RailPoint.make(RailPoint.Kind.STATION, "", Vector2(20, 5))]
	for planner: RailwayFurniturePlanner in [
		_made([_line(0, 2)], _road(20.0, 3)), _made([_line(0, 2)], null, station)
	]:
		var signals := _of(planner, Furniture.Kind.SIGNAL)
		assert_eq(signals.size(), 2, "one for each direction")
		for item in signals:
			var way := -item.dir.x  # the driver looks at it
			assert_true(absf(item.at.x - (20.0 - 200.0 * way)) < 5.0, "%s" % item.at)
			assert_true(item.at.y * way > 0.0, "on the right")
	assert_eq(_of(_made([_line(0, 1, SIDING)], _road(20.0, 3)), Furniture.Kind.SIGNAL).size(), 0)


func test_a_road_crossing_gets_panels_and_barriers() -> void:
	var planner := _made([_line()], _road(20.0, 4))
	var panels := _of(planner, Furniture.Kind.PANEL)
	assert_eq(panels.size(), 1)
	assert_true(panels[0].at.distance_to(Vector2(20, 0)) < 0.5)
	assert_true(panels[0].extent.x >= planner._planner.road_half_m(0) - 0.01, "the whole road")
	var barriers := _of(planner, Furniture.Kind.BARRIER)
	assert_eq(barriers.size(), 2)
	assert_true(barriers[0].at.y * barriers[1].at.y < 0.0, "on both sides")
	for barrier in barriers:
		assert_true(absf(barrier.at.y) > 3.0, "before the bed")
		assert_true(absf(barrier.at.x - 20.0) > planner._planner.road_half_m(0), "beside the road")


func test_a_farm_track_gets_a_cross_sign_where_the_crossing_is_on_record() -> void:
	var planner := _made([_line()], _road(20.0, 5), _level(20.0))
	assert_eq(_of(planner, Furniture.Kind.PANEL).size(), 1)
	assert_eq(_of(planner, Furniture.Kind.BARRIER).size(), 0)
	assert_eq(_of(planner, Furniture.Kind.CROSS_SIGN).size(), 2)
	assert_eq(
		_of(_made([_line()], _road(20.0, 5)), Furniture.Kind.PANEL).size(), 0, "not on record"
	)
	var bridge := _made([_line()], _road(20.0, 3, RoadGeometry.FLAG_BRIDGE))
	assert_eq(_of(bridge, Furniture.Kind.PANEL).size(), 0, "a road bridge")


func test_tracks_side_by_side_share_their_barriers() -> void:
	var planner := _made([_line(), _line(0, 1, MAIN, 5.0, 2)], _road(20.0, 3))
	assert_eq(_of(planner, Furniture.Kind.PANEL).size(), 2)
	var barriers := _of(planner, Furniture.Kind.BARRIER)
	assert_eq(barriers.size(), 2)
	for barrier in barriers:
		assert_true(barrier.at.y < -3.0 or barrier.at.y > 8.0, "%s" % barrier.at)


func test_a_station_has_two_platforms_of_120_m_beside_the_ballast() -> void:
	var station: Array[RailPoint] = [RailPoint.make(RailPoint.Kind.STATION, "", Vector2(20, 5))]
	var planner := _made([_line(0, 2)], null, station)
	var length := {-1.0: 0.0, 1.0: 0.0}
	for piece in _of(planner, Furniture.Kind.PLATFORM):
		var side := signf(piece.at.y)
		length[side] += piece.at.distance_to(piece.to)
		var edge := absf(piece.at.y) - piece.extent.x * 0.5
		assert_true(edge >= 2.1 + 2.1, "clear of the ballast: %f" % edge)
		assert_true(absf(piece.y - 20.9) < 0.05)
	assert_true(absf(length[-1.0] - 120.0) < 1.0 and absf(length[1.0] - 120.0) < 1.0, "%s" % length)
	assert_eq(_of(planner, Furniture.Kind.SHELTER).size(), 2)
	assert_eq(_of(planner, Furniture.Kind.LAMP).size(), 8)


func test_a_platform_keeps_off_roads_and_houses() -> void:
	var station: Array[RailPoint] = [RailPoint.make(RailPoint.Kind.HALT, "", Vector2(20, 5))]
	var planner := _made([_line()], _road(20.0, 3), station)
	var pieces := _of(planner, Furniture.Kind.PLATFORM)
	assert_true(pieces.size() > 0)
	for piece in pieces:
		var low := minf(piece.at.x, piece.to.x)
		var high := maxf(piece.at.x, piece.to.x)
		assert_true(high < 17.0 or low > 23.0, "%f..%f" % [low, high])


func test_a_station_without_room_between_its_tracks_has_platforms_beside_the_outer_ones() -> void:
	var station: Array[RailPoint] = [RailPoint.make(RailPoint.Kind.STATION, "", Vector2(20, 0))]
	var runs := [_line(), _line(0, 1, SIDING, 5.0, 2), _line(0, 1, SIDING, -5.0, 3)]
	var pieces := _of(_made(runs, null, station), Furniture.Kind.PLATFORM)
	assert_true(pieces.size() > 0)
	for piece in pieces:
		assert_true(absf(piece.at.y) > 5.0 + 2.0, "%s" % piece.at)


func test_nothing_stands_in_a_building_or_in_water() -> void:
	var station: Array[RailPoint] = [RailPoint.make(RailPoint.Kind.STATION, "", Vector2(20, 5))]
	var house := Rect2(-60, 3, 160, 20)
	var inside := func(p: Vector2) -> bool: return house.has_point(p)
	var grid := Lines.rail_grid(Lines.straight())
	grid.set_rails(Geometry.rails([_line(WIRED)]))
	var rules := RailwayFurnitureRules.load_default()
	for by_house: bool in [true, false]:
		var railways := RailwayPlanner.new(grid, Planner.flat)
		if by_house:
			railways.buildings = Earthworks._house(
				PackedVector2Array(
					[Vector2(-60, 3), Vector2(100, 3), Vector2(100, 23), Vector2(-60, 23)]
				)
			)
		var planner := RailwayFurniturePlanner.new(
			railways, rules, station, Callable(), Callable() if by_house else inside
		)
		assert_true(_of(planner, Furniture.Kind.PLATFORM).size() > 0)
		for item in planner.plan_rect(ALL):
			if item.kind != Furniture.Kind.WIRE:
				assert_false(inside.call(item.at), "%d at %s" % [item.kind, item.at])


func test_a_siding_that_leaves_a_line_has_a_lantern() -> void:
	var branch := [2, 0, [Vector2(0, 0), Vector2(100, 8), Vector2(600, 60)], SIDING, 1, 0]
	var lanterns := _of(_made([_line(), branch]), Furniture.Kind.LANTERN)
	assert_eq(lanterns.size(), 1)
	assert_true(lanterns[0].at.distance_to(Vector2(0, 2.4)) < 0.5, "%s" % lanterns[0].at)
	branch[3] = MAIN
	assert_eq(_of(_made([_line(), branch]), Furniture.Kind.LANTERN).size(), 0)


func test_fences_in_a_settlement_and_posts_outside() -> void:
	var town := _made([_line()], _road(20.0, 3), [], true)
	var fences := _of(town, Furniture.Kind.FENCE)
	assert_true(fences.size() > 300)
	for fence in fences:
		assert_true(absf(fence.at.x - 20.0) > 3.0, "open at the road")
	assert_eq(_of(town, Furniture.Kind.BOUNDARY).size(), 0)
	var pair := _made([_line(), _line(0, 1, MAIN, 12.0, 2)], null, [], true)
	for fence in _of(pair, Furniture.Kind.FENCE):
		assert_true(fence.at.y < 0.0 or fence.at.y > 12.0, "not between tracks")
	var land := _made([_line()])
	assert_eq(_of(land, Furniture.Kind.FENCE).size(), 0)
	assert_eq(_of(land, Furniture.Kind.BOUNDARY).size(), 17)


func test_rectangles_share_out_the_items_and_the_result_is_the_same_again() -> void:
	var runs := [_line(WIRED, 2)]
	var planner := _made(runs, _road(20.0, 3), [], true)
	var whole := planner.plan_rect(ALL).size()
	var parts := 0
	for x in range(-10, 10):
		parts += planner.plan_rect(Rect2(x * 500.0, -5000, 500, 10000)).size()
	assert_eq(parts, whole)
	var mpu := MapScale.metres_per_unit
	var once := RailwayFurnitureMesh.build(planner.plan_rect(ALL), Vector2.ZERO, mpu)
	var again := _made(runs, _road(20.0, 3), [], true)
	assert_eq(once, RailwayFurnitureMesh.build(again.plan_rect(ALL), Vector2.ZERO, mpu))
	assert_true((once["solid"]["vertices"] as PackedVector3Array).size() > 0)
	assert_true((once["lines"]["vertices"] as PackedVector3Array).size() > 0)


func test_the_view_has_at_most_two_nodes_a_chunk_and_none_without_rail() -> void:
	var view := Fixtures.map_view(Lines.rail_grid(Lines.straight(3), 1, 1, Fixtures.plains_grid(4)))
	view.chunks().finish_all()
	var nodes := view.railway_furniture().chunk_nodes()
	assert_true(nodes.size() > 0)
	var field := view.railway_furniture()
	assert_eq(field.get_child_count(), nodes.size() + 2, "and the warm-up nodes")
	view.end_warm_up()
	assert_eq(field._warm.size(), 0)
	var per_chunk := {}
	for node in nodes:
		var chunk := String(node.name).split("_", true, 1)[1]
		per_chunk[chunk] = int(per_chunk.get(chunk, 0)) + 1
		assert_true(per_chunk[chunk] <= 2)
	view.chunks().clear()
	view.free()
	var plain := Fixtures.map_view(Fixtures.plains_grid(1))
	assert_true(plain.railway_furniture() == null)
	plain.chunks().clear()
	plain.free()
