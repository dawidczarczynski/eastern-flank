extends TestCase
## The course of the railways rebuilt from the per-tile data (TASK-219b, RailLines): smooth lines
## through the tiles instead of a zigzag, level crossings met, branches running into their line.

const Fixtures := preload("res://tests/fixtures.gd")


func assert_near(actual: float, expected: float, within: float, message := "") -> void:
	assert_true(absf(actual - expected) <= within, "%f is not %f %s" % [actual, expected, message])


func after_each() -> void:
	MapScale.reset()


## A plains strip with a railway of `kind` through the tiles `path` (axial, neighbours).
static func rail_grid(
	path: Array[Vector2i], kind := RailStyle.Kind.MAIN, flags := 0, grid: HexGrid = null
) -> HexGrid:
	if grid == null:
		grid = Fixtures.plains_grid(14)
	for k in path.size():
		if k + 1 < path.size():
			var dir := Hex.DIRECTIONS.find(path[k + 1] - path[k])
			grid.set_rail_links(path[k], grid.rail_links(path[k]) | (1 << dir))
			var back := (dir + 3) % 6
			grid.set_rail_links(path[k + 1], grid.rail_links(path[k + 1]) | (1 << back))
		if grid.rail_style(path[k]) == 0:
			grid.set_rail_style(path[k], RailStyle.make(kind, flags))
	return grid


## East along r = 0 from q = -count to count.
static func straight(count := 6) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	for q in range(-count, count + 1):
		path.append(Vector2i(q, 0))
	return path


## A line between two directions: alternately a step east and a step south-east.
static func stairs(count := 14) -> Array[Vector2i]:
	var path: Array[Vector2i] = [Vector2i(-8, 0)]
	for k in count:
		path.append(path[-1] + (Vector2i(1, 0) if k % 2 == 0 else Vector2i(0, 1)))
	return path


static func most_turn(line: RailLines.Line) -> float:
	var most := 0.0
	for k in range(1, line.points.size() - 1):
		var a := line.points[k] - line.points[k - 1]
		most = maxf(most, absf(a.angle_to(line.points[k + 1] - line.points[k])))
	return most


func test_a_grid_without_rail_has_no_line() -> void:
	assert_eq(RailLines.of(Fixtures.plains_grid(2)).size(), 0)


func test_a_straight_row_is_one_straight_line() -> void:
	var lines := RailLines.build(rail_grid(straight()))
	assert_eq(lines.size(), 1)
	for p in lines[0].points:
		assert_near(p.y, 0.0, 0.01)
	assert_true(lines[0].along[-1] > 11.5 * 250.0)
	for k in range(1, lines[0].along.size()):
		assert_true(lines[0].along[k] - lines[0].along[k - 1] <= RailLines.STEP_M + 0.01)


func test_a_staircase_of_tiles_is_straight_not_a_zigzag() -> void:
	var line := RailLines.build(rail_grid(stairs()))[0]
	assert_true(most_turn(line) < 0.01, "turn %f" % most_turn(line))
	var length := line.points[0].distance_to(line.points[-1])
	assert_true(line.along[-1] < length * 1.002, "no detour over the tile centres")


func test_the_line_stays_in_its_tiles() -> void:
	var path := stairs()
	var line := RailLines.build(rail_grid(path))[0]
	for p in line.points:
		var tile := Hex.from_world(Vector3(p.x, 0, p.y) / MapScale.metres_per_unit, Hex.SIZE)
		var near := false
		for c in path:
			near = near or Hex.distance(c, tile) == 0
		assert_true(near, "%s" % tile)


func test_the_line_runs_through_its_level_crossing() -> void:
	var grid := rail_grid(straight())
	var at := Vector2(30.0, 40.0)
	(
		grid
		. set_rail_points(
			[
				RailPoint.make(RailPoint.Kind.LEVEL_CROSSING, "", at + Vector2(0, 2)),
				RailPoint.make(RailPoint.Kind.LEVEL_CROSSING, "", at - Vector2(0, 2)),
			]
		)
	)
	var line := RailLines.build(grid)[0]
	assert_eq(line.level.size(), 1, "two tracks' nodes are one crossing")
	var nearest := INF
	for p in line.points:
		nearest = minf(nearest, p.distance_to(at))
	assert_near(nearest, 0.0, 0.1)


func test_a_branch_ends_on_the_line_it_joins() -> void:
	var grid := rail_grid(straight())
	rail_grid(
		[Vector2i(0, 0), Vector2i(1, -1), Vector2i(2, -2), Vector2i(3, -3)],
		RailStyle.Kind.SIDING,
		0,
		grid
	)
	var lines := RailLines.build(grid)
	assert_eq(lines.size(), 2)
	assert_eq(int(lines[0].kinds[5]), RailStyle.Kind.MAIN)
	var branch := lines[1]
	assert_eq(int(branch.kinds[branch.kinds.size() / 2]), RailStyle.Kind.SIDING)
	assert_true(branch.joins_first or branch.joins_last)
	var end := branch.points[0] if branch.joins_first else branch.points[-1]
	assert_near(end.y, 0.0, 0.1, "on the main line")
	assert_true(end.x < 0.0, "it runs into the arm that lies ahead")


func test_double_track_only_over_enough_links() -> void:
	var grid := rail_grid(straight(), RailStyle.Kind.MAIN, RailStyle.FLAG_DOUBLE)
	var line := RailLines.build(grid)[0]
	for d in line.double:
		assert_near(d, 1.0, 0.001)
	grid.set_rail_style(Vector2i(0, 0), RailStyle.make(RailStyle.Kind.MAIN, 0))
	line = RailLines.build(grid)[0]
	assert_near(line.double[line.double.size() / 2], 1.0, 0.001, "one tile's gap is closed")


func test_same_grid_same_lines() -> void:
	var a := RailLines.build(rail_grid(stairs()))
	var b := RailLines.build(rail_grid(stairs()))
	assert_eq(a.size(), b.size())
	assert_eq(a[0].points, b[0].points)


func test_a_grid_change_is_noticed() -> void:
	var grid := rail_grid(straight(3))
	var before := RailLines.of(grid)
	assert_eq(RailLines.of(grid), before, "cached")
	rail_grid([Vector2i(3, 0), Vector2i(4, 0), Vector2i(5, 0)], RailStyle.Kind.MAIN, 0, grid)
	assert_true(RailLines.of(grid)[0].along[-1] > before[0].along[-1] + 200.0)


func test_plants_keep_clear_of_the_track_and_roads_and_rivers_do_not_change() -> void:
	var grid := rail_grid(straight())
	assert_true(FeatureRibbonPlanner.has_features(grid))
	assert_false(FeatureRibbonPlanner.is_clear(grid, 0.0, 0.0))
	assert_true(FeatureRibbonPlanner.is_clear(grid, 0.0, 0.3))
	assert_eq(FeatureRibbonPlanner.lines(grid, FeatureRibbonPlanner.Kind.ROAD).size(), 0)
	assert_eq(FeatureRibbonPlanner.bridges(grid).size(), 0)
