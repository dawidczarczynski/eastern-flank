# gdlint: disable=max-public-methods
extends TestCase
## NavGrid (TASK-206, ADR 0029 decision 3): the hidden fine navigation grid of the continuous
## battle map, A* paths with string pulling, and the reachable area (isochrone).

const Fixtures := preload("res://tests/fixtures.gd")

## The shared mixed map and its navigation grid (built once; the tests only read them).
static var _mixed_map: TacticalMap
static var _mixed_nav: NavGrid


func before_all() -> void:
	_mixed_map = TacticalMap.from_grid(Fixtures.mixed_map(3, 6, 5))
	_mixed_nav = NavGrid.build(_mixed_map)


func after_all() -> void:
	_mixed_map = null
	_mixed_nav = null


## An offset-layout map of `width` x `height` hexes of `terrain`.
func _grid(width: int, height: int, terrain := Terrain.Type.PLAINS) -> HexGrid:
	var grid := HexGrid.new()
	for row in height:
		for col in width:
			grid.set_terrain(MapTiles.offset_to_axial(col, row), terrain)
	return grid


func _hex(col: int, row: int) -> Vector2i:
	return MapTiles.offset_to_axial(col, row)


## Links `a` and its neighbour `b` both ways (road or river).
func _link(grid: HexGrid, a: Vector2i, b: Vector2i, road: bool) -> void:
	var d := Hex.DIRECTIONS.find(b - a)
	assert_true(d >= 0, "%s and %s are neighbours" % [a, b])
	var back := (d + 3) % 6
	if road:
		grid.set_road_links(a, grid.road_links(a) | (1 << d))
		grid.set_road_links(b, grid.road_links(b) | (1 << back))
	else:
		grid.set_river_links(a, grid.river_links(a) | (1 << d))
		grid.set_river_links(b, grid.river_links(b) | (1 << back))


## Every metre of `path` lies in an open cell.
func _assert_clear(nav: NavGrid, path: PackedVector2Array, message := "") -> void:
	for k in range(1, path.size()):
		var a := path[k - 1]
		var b := path[k]
		var steps := maxi(1, ceili(a.distance_to(b)))
		for s in steps + 1:
			var p := a.lerp(b, float(s) / steps)
			if not nav.is_open(nav.cell_of(p)):
				_fail("%s: %s on segment %d is in a closed cell" % [message, p, k])
				return


## The smallest distance of `path` to the centre of `circle` (x, y, radius).
func _clearance(path: PackedVector2Array, circle: Vector3) -> float:
	var c := Vector2(circle.x, circle.y)
	var best := INF
	for k in range(1, path.size()):
		var q := Geometry2D.get_closest_point_to_segment(c, path[k - 1], path[k])
		best = minf(best, q.distance_to(c))
	return best


func test_cell_size_comes_from_the_settings() -> void:
	assert_eq(NavigationSettings.default().cell_size_m, 8.0, "default cell size")
	assert_eq(_mixed_nav.cell_size_m, 8.0, "grid cell size")
	var coarse := NavigationSettings.new()
	coarse.cell_size_m = 16.0
	var nav := NavGrid.build(TacticalMap.from_grid(_grid(3, 3)), coarse)
	assert_eq(nav.cell_size_m, 16.0, "custom cell size")
	var map := TacticalMap.from_grid(_grid(3, 3))
	assert_true(nav.width * 16.0 >= map.size_m.x, "cells cover the map width")
	assert_true(nav.height * 16.0 >= map.size_m.y, "cells cover the map height")


func test_cells_agree_with_the_map_terrain() -> void:
	var checked := 0
	for i in range(0, _mixed_nav.cell_count(), 3):
		var p := _mixed_nav.cell_centre(i)
		assert_eq(_mixed_nav.cell_of(p), i, "cell of the centre of %d" % i)
		var passable := _mixed_map.passable_at(p)
		assert_eq(_mixed_nav.is_open(i), passable, "open at %s" % p)
		var expected := _mixed_map.move_cost_at(p) if passable else Terrain.IMPASSABLE
		assert_eq(_mixed_nav.cell_cost(i), expected, "cost at %s" % p)
		checked += 1
	assert_true(checked > 1000, "checked %d cells" % checked)


func test_off_the_map_is_closed() -> void:
	assert_eq(_mixed_nav.cell_of(Vector2(-1.0e5, 0.0)), -1, "far west")
	assert_eq(_mixed_nav.cell_of(Vector2(0.0, 1.0e5)), -1, "far south")
	assert_false(_mixed_nav.is_open(-1), "no cell is closed")
	# The outer ring of cells lies outside every hex.
	for x in _mixed_nav.width:
		assert_false(_mixed_nav.is_open(x), "top border %d" % x)
	var path := _mixed_nav.find_path(
		Vector2(-1.0e5, 0.0), _mixed_map.hex_centre(_hex(2, 2)), 1 << 30
	)
	assert_true((path["path"] as PackedVector2Array).is_empty(), "no path from off the map")
	assert_eq(path["cost"], -1, "cost of no path")


func test_road_and_river_cells_follow_the_map_strips() -> void:
	var grid := _grid(5, 4, Terrain.Type.FOREST)
	_link(grid, _hex(0, 1), _hex(1, 1), true)
	_link(grid, _hex(1, 1), _hex(2, 1), true)
	_link(grid, _hex(1, 2), _hex(2, 2), false)
	_link(grid, _hex(2, 2), _hex(3, 2), false)
	grid.set_river_width_m(_hex(2, 2), 20.0)
	var map := TacticalMap.from_grid(grid)
	var nav := NavGrid.build(map)
	var roads := 0
	var rivers := 0
	for i in range(0, nav.cell_count(), 2):
		var p := nav.cell_centre(i)
		if not nav.is_open(i):
			continue
		assert_eq(nav.is_road(i), map.road_at(p), "road at %s" % p)
		if map.road_at(p):
			roads += 1
			assert_eq(nav.cell_cost(i), Terrain.features().road_move_cost, "road cost at %s" % p)
		elif map.river_at(p):
			rivers += 1
			assert_true(nav.is_river(i), "river at %s" % p)
	assert_true(roads > 50, "%d road cells" % roads)
	assert_true(rivers > 30, "%d river cells" % rivers)


func test_a_road_through_forest_is_cheaper() -> void:
	var forest := _grid(6, 3, Terrain.Type.FOREST)
	var with_road := _grid(6, 3, Terrain.Type.FOREST)
	for col in 5:
		_link(with_road, _hex(col, 1), _hex(col + 1, 1), true)
	var a := TacticalMap.from_grid(forest)
	var b := TacticalMap.from_grid(with_road)
	var from := a.hex_centre(_hex(0, 1))
	var to := a.hex_centre(_hex(5, 1))
	var budget := NavGrid.cost_of(1500.0, 2)
	var plain_cost: int = NavGrid.build(a).find_path(from, to, budget)["cost"]
	var road_cost: int = NavGrid.build(b).find_path(from, to, budget)["cost"]
	assert_true(plain_cost > 0 and road_cost > 0, "both reachable")
	# The road costs 1 per metre, the forest 2.
	assert_true(road_cost * 3 < plain_cost * 2, "road %d vs forest %d" % [road_cost, plain_cost])


func test_a_river_crossing_costs_extra_and_a_bridge_does_not() -> void:
	var rows := 5
	# Forest, so a path keeps to the road (cost 1) where there is one.
	var plain := _grid(9, rows, Terrain.Type.FOREST)
	var river := _grid(9, rows, Terrain.Type.FOREST)
	var bridge := _grid(9, rows, Terrain.Type.FOREST)
	var plain_road := _grid(9, rows, Terrain.Type.FOREST)
	for col in 8:
		_link(river, _hex(col, 2), _hex(col + 1, 2), false)
		_link(bridge, _hex(col, 2), _hex(col + 1, 2), false)
	for g: HexGrid in [bridge, plain_road]:
		_link(g, _hex(4, 1), _hex(4, 2), true)
		_link(g, _hex(4, 2), _hex(4, 3), true)
	var maps: Array[TacticalMap] = []
	for g: HexGrid in [plain, river, bridge, plain_road]:
		maps.append(TacticalMap.from_grid(g))
	var from := maps[0].hex_centre(_hex(4, 1))
	var to := maps[0].hex_centre(_hex(4, 3))
	var crossing := roundi(NavigationSettings.default().river_crossing_m * NavGrid.COST_PER_M)
	var budget := NavGrid.cost_of(600.0, 2) + crossing
	var costs: Array[int] = []
	for m in maps:
		costs.append(NavGrid.build(m).find_path(from, to, budget)["cost"] as int)
	assert_eq(costs[1] - costs[0], crossing, "one river crossing")
	assert_eq(costs[2], costs[3], "a bridge costs nothing extra")


func test_a_straight_path_is_two_points_and_costs_metres_times_terrain() -> void:
	var nav := NavGrid.build(TacticalMap.from_grid(_grid(4, 3, Terrain.Type.HILLS)))
	var centre := nav.cell_of(TacticalMap.from_grid(_grid(4, 3)).hex_centre(_hex(1, 1)))
	var from := nav.cell_centre(centre)
	var east := from + Vector2(nav.cell_size_m * 20.0, 0.0)
	var result := nav.find_path(from, east, 1 << 30)
	assert_eq(result["path"], PackedVector2Array([from, east]), "straight east")
	assert_eq(result["cost"], 20 * 800 * 2, "20 cells of hills")
	var diagonal := from + Vector2(nav.cell_size_m, nav.cell_size_m) * 10.0
	result = nav.find_path(from, diagonal, 1 << 30)
	assert_eq(result["path"], PackedVector2Array([from, diagonal]), "straight diagonal")
	assert_eq(
		result["cost"], 10 * 1132 * 2, "10 diagonal cells of hills (diagonal step rounded up)"
	)
	assert_eq(NavGrid.cost_of(1250.0, 1), 125000, "1250 m of cost-1 ground")


func test_a_path_goes_around_impassable_ground() -> void:
	var grid := _grid(7, 5)
	grid.set_terrain(_hex(3, 2), Terrain.Type.WATER)
	grid.set_terrain(_hex(3, 1), Terrain.Type.WATER)
	var map := TacticalMap.from_grid(grid)
	var nav := NavGrid.build(map)
	var from := map.hex_centre(_hex(1, 2))
	var to := map.hex_centre(_hex(5, 2))
	var result := nav.find_path(from, to, 1 << 30)
	var path: PackedVector2Array = result["path"]
	assert_true(path.size() > 2, "bends around the lake: %s" % path)
	assert_eq(path[0], from, "starts at from")
	assert_eq(path[path.size() - 1], to, "ends at to")
	_assert_clear(nav, path, "around the lake")
	var straight := NavGrid.cost_of(from.distance_to(to), 1)
	assert_true((result["cost"] as int) > straight, "longer than the straight line")
	var wet := nav.find_path(from, map.hex_centre(_hex(3, 2)), 1 << 30)
	assert_true((wet["path"] as PackedVector2Array).is_empty(), "no path into the lake")


func test_the_same_inputs_give_the_same_path() -> void:
	var from := _mixed_map.hex_centre(_hex(0, 0)) + Vector2(3.21, -1.5)
	var to := _mixed_map.hex_centre(_hex(5, 4)) + Vector2(-7.0, 2.25)
	var obstacles := PackedVector3Array([Vector3(600.0, 400.0, 30.0)])
	var first := _mixed_nav.find_path(from, to, 1 << 30, obstacles)
	var other := NavGrid.build(TacticalMap.from_grid(Fixtures.mixed_map(3, 6, 5)))
	var second := other.find_path(from, to, 1 << 30, obstacles)
	assert_false((first["path"] as PackedVector2Array).is_empty(), "a path exists")
	assert_eq(second["path"], first["path"], "same path")
	assert_eq(second["cost"], first["cost"], "same cost")
	_assert_clear(_mixed_nav, first["path"], "mixed map")


func test_the_budget_limits_a_path() -> void:
	var map := TacticalMap.from_grid(_grid(5, 3))
	var nav := NavGrid.build(map)
	var from := map.hex_centre(_hex(0, 1))
	var to := map.hex_centre(_hex(4, 1))
	var cost: int = nav.find_path(from, to, NavGrid.cost_of(1100.0, 1))["cost"]
	assert_true(cost > 0, "reachable")
	assert_eq(nav.find_path(from, to, cost)["cost"], cost, "exactly the budget")
	var short := nav.find_path(from, to, cost - 1)
	assert_true((short["path"] as PackedVector2Array).is_empty(), "one unit short")
	assert_eq(short["cost"], -1, "no cost")


func test_a_path_never_passes_through_an_obstacle() -> void:
	var map := TacticalMap.from_grid(_grid(6, 3))
	var nav := NavGrid.build(map)
	var from := map.hex_centre(_hex(0, 1))
	var to := map.hex_centre(_hex(5, 1))
	var mid := (from + to) * 0.5
	var obstacles := PackedVector3Array(
		[Vector3(mid.x, mid.y, 40.0), Vector3(mid.x - 200.0, mid.y + 20.0, 25.0)]
	)
	var path: PackedVector2Array = nav.find_path(from, to, 1 << 30, obstacles)["path"]
	assert_true(path.size() > 2, "bends around: %s" % path)
	for circle in obstacles:
		assert_true(_clearance(path, circle) >= circle.z, "clear of %s" % circle)
	var inside := nav.find_path(from, mid + Vector2(10.0, 5.0), 1 << 30, obstacles)
	assert_true((inside["path"] as PackedVector2Array).is_empty(), "destination inside a circle")
	var area := nav.reachable_area(from, 1 << 30, obstacles)
	assert_false(area.contains(mid), "the area leaves the circle out")


func test_the_reachable_area_matches_find_path() -> void:
	var from := _mixed_map.hex_centre(_hex(2, 2)) + Vector2(1.5, -2.0)
	var budget := NavGrid.cost_of(500.0, 1)
	var obstacles := PackedVector3Array([Vector3(from.x + 120.0, from.y, 35.0)])
	var area := _mixed_nav.reachable_area(from, budget, obstacles)
	assert_true(area.cells.size() > 1000, "%d reachable cells" % area.cells.size())
	assert_false(area.boundary.is_empty(), "a boundary")
	var points: Array[Vector2] = []
	# Points on both sides of the boundary, where a mismatch would show.
	for loop in area.boundary:
		var stride := maxi(1, loop.size() / 25)
		for k in range(0, loop.size(), stride):
			for offset: Vector2 in [Vector2(3, 3), Vector2(-3, -3), Vector2(3, -3), Vector2(-3, 3)]:
				points.append(loop[k] + offset)
	for x in range(-6, 7, 2):
		for y in range(-6, 7, 2):
			points.append(from + Vector2(x, y) * 90.0)
	var inside := 0
	for p in points:
		var result := _mixed_nav.find_path(from, p, budget, obstacles)
		var reached := not (result["path"] as PackedVector2Array).is_empty()
		assert_eq(area.contains(p), reached, "reachable %s" % p)
		if reached:
			inside += 1
			assert_eq(area.cost_at(p), result["cost"], "cost at %s" % p)
	assert_true(
		inside > 20 and inside < points.size() - 20, "%d of %d inside" % [inside, points.size()]
	)


func test_the_boundary_encloses_exactly_the_reachable_cells() -> void:
	var from := _mixed_map.hex_centre(_hex(3, 2))
	var area := _mixed_nav.reachable_area(from, NavGrid.cost_of(400.0, 1))
	var reached := {}
	for i in area.cells:
		reached[i] = true
	for i in range(0, _mixed_nav.cell_count(), 2):
		var p := _mixed_nav.cell_centre(i)
		var inside := false
		for loop in area.boundary:
			if Geometry2D.is_point_in_polygon(p, loop):
				inside = not inside
		assert_eq(inside, reached.has(i), "cell %d at %s" % [i, p])


func test_queries_are_cached() -> void:
	var from := _mixed_map.hex_centre(_hex(1, 1))
	var budget := NavGrid.cost_of(300.0, 1)
	var a := _mixed_nav.reachable_area(from, budget)
	assert_true(is_same(_mixed_nav.reachable_area(from, budget), a), "same area object")
	var obstacles := PackedVector3Array([Vector3(from.x + 50.0, from.y, 10.0)])
	assert_false(is_same(_mixed_nav.reachable_area(from, budget, obstacles), a), "other obstacles")
	var to := _mixed_map.hex_centre(_hex(2, 1))
	assert_eq(
		_mixed_nav.find_path(from, to, budget), _mixed_nav.find_path(from, to, budget), "path"
	)


func test_a_grid_with_cached_areas_is_freed() -> void:
	var nav := NavGrid.build(TacticalMap.from_grid(_grid(3, 3)))
	var map := TacticalMap.from_grid(_grid(3, 3))
	var area := nav.reachable_area(map.hex_centre(_hex(1, 1)), NavGrid.cost_of(200.0, 1))
	assert_true(area.cells.size() > 0, "an area")
	var ref: WeakRef = weakref(nav)
	nav = null
	assert_eq(ref.get_ref(), null, "the grid is freed while its area lives on")
	assert_true(area.contains(map.hex_centre(_hex(1, 1))), "the area still answers")


func test_a_destination_in_the_start_cell_behind_an_obstacle_is_rejected() -> void:
	var map := TacticalMap.from_grid(_grid(3, 3))
	var nav := NavGrid.build(map)
	var centre := nav.cell_centre(nav.cell_of(map.hex_centre(_hex(1, 1))))
	var from := centre + Vector2(-3.5, 0.0)
	var to := centre + Vector2(3.5, 0.0)
	var budget := NavGrid.cost_of(200.0, 1)
	var clear := nav.find_path(from, to, budget)
	assert_eq(clear["path"], PackedVector2Array([from, to]), "same cell, nothing between")
	var blocked := nav.find_path(
		from, to, budget, PackedVector3Array([Vector3(centre.x, centre.y, 1.0)])
	)
	assert_true((blocked["path"] as PackedVector2Array).is_empty(), "a circle between them")


func test_walking_the_smoothed_path_never_costs_more_than_the_grid_cost() -> void:
	# From a cell centre, so the path's points are the grid points it replaces.
	var from := _mixed_nav.cell_centre(_mixed_nav.cell_of(_mixed_map.hex_centre(_hex(1, 1))))
	var budget := NavGrid.cost_of(700.0, 1)
	var area := _mixed_nav.reachable_area(from, budget)
	var stride := maxi(1, area.cells.size() / 40)
	for k in range(0, area.cells.size(), stride):
		var to := _mixed_nav.cell_centre(area.cells[k])
		var result := _mixed_nav.find_path(from, to, budget)
		var path: PackedVector2Array = result["path"]
		var walked := 0
		for s in range(1, path.size()):
			walked += _mixed_nav._segment_cost(path[s - 1], path[s], _mixed_nav._cost)
		assert_true(
			walked <= (result["cost"] as int) + path.size(),
			"walk %d vs cost %s to %s" % [walked, result["cost"], to]
		)


func test_the_area_cache_is_per_start_cell() -> void:
	var c := _mixed_nav.cell_of(_mixed_map.hex_centre(_hex(2, 1)))
	var centre := _mixed_nav.cell_centre(c)
	var budget := NavGrid.cost_of(250.0, 1)
	var a := _mixed_nav.reachable_area(centre, budget)
	var b := _mixed_nav.reachable_area(centre + Vector2(2.5, -3.0), budget)
	assert_true(is_same(a, b), "two points of one cell share the area")


func test_a_segment_leaving_a_cell_edge_ignores_the_cell_it_only_touches() -> void:
	var c := _mixed_nav.cell_of(_mixed_map.hex_centre(_hex(2, 1)))
	var q := _mixed_nav._cost.duplicate()
	q[c + 1] = 0  # The east neighbour is closed.
	var edge := _mixed_nav.cell_centre(c) + Vector2(_mixed_nav.cell_size_m * 0.5, 0.0)
	var west := edge - Vector2(_mixed_nav.cell_size_m * 3.0, 0.0)
	assert_true(_mixed_nav._segment_cost(edge, west, q) > 0, "leaving west from the shared edge")
	assert_eq(
		_mixed_nav._segment_cost(west, edge, q),
		_mixed_nav._segment_cost(edge, west, q),
		"both ways"
	)
