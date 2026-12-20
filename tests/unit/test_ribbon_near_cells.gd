extends TestCase
## TASK-275o: RibbonNearCells answers the clearance index's ribbon questions from runs of
## segments in a bucket grid – the same booleans as FeatureRibbonPlanner.is_clear / edge_distance
## < limit on 10 000 random points (and points right at the ribbon edges), on hex-link ribbons and
## on real roads, from the main thread and from the pool; the tree lines cut with it (at once, on
## the pool, polled) equal the ones cut through the index lists (hash).

const Fixtures := preload("res://tests/fixtures.gd")
const Streets := preload("res://tests/unit/test_bridge_site_lookup.gd")
const KIND_ROAD := FeatureRibbonPlanner.Kind.ROAD
const KIND_RIVER := FeatureRibbonPlanner.Kind.RIVER
const POINTS := 10000
## The edge questions (8 a point, whole-list scans for the reference) on every EDGE_EVERY-th point.
const EDGE_EVERY := 10
const SEED := 20261220


func after_each() -> void:
	MapScale.reset()
	FeatureRibbonPlanner._index_grid = 0


## Roads crossing at a junction and a winding river over hex links.
static func _links() -> HexGrid:
	var grid := Fixtures.plains_grid(5)
	var river: Array[Vector2i] = [Vector2i(-4, 1)]
	for i in 7:
		river.append(river[-1] + Hex.DIRECTIONS[0 if i % 2 == 0 else 1])
	for i in river.size() - 1:
		_link(grid, KIND_RIVER, river[i], river[i + 1])
	for q in range(-5, 5):
		_link(grid, KIND_ROAD, Vector2i(q, 0), Vector2i(q + 1, 0))
	for r in range(-4, 4):
		_link(grid, KIND_ROAD, Vector2i(1, r), Vector2i(1, r + 1))
	return grid


## The real street grid of the bridge tests plus the hex river links of _links.
static func _real() -> HexGrid:
	var grid := Streets._streets()
	var river: Array[Vector2i] = [Vector2i(-2, 1)]
	for i in 3:
		river.append(river[-1] + Hex.DIRECTIONS[0 if i % 2 == 0 else 1])
	for i in river.size() - 1:
		_link(grid, KIND_RIVER, river[i], river[i + 1])
	return grid


static func _link(grid: HexGrid, kind: FeatureRibbonPlanner.Kind, a: Vector2i, b: Vector2i) -> void:
	var dir := Hex.DIRECTIONS.find(b - a)
	if kind == KIND_ROAD:
		grid.set_road_links(a, grid.road_links(a) | (1 << dir))
		grid.set_road_links(b, grid.road_links(b) | (1 << ((dir + 3) % 6)))
	else:
		grid.set_river_links(a, grid.river_links(a) | (1 << dir))
		grid.set_river_links(b, grid.river_links(b) | (1 << ((dir + 3) % 6)))


## `count` points: half uniform over the grid's box, half within a few metres of a ribbon edge
## (where the answers flip).
static func _points(grid: HexGrid, count: int) -> PackedVector2Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for c in grid.coords():
		var w := Hex.to_world(c, Hex.SIZE)
		lo = lo.min(Vector2(w.x, w.z) - Vector2.ONE)
		hi = hi.max(Vector2(w.x, w.z) + Vector2.ONE)
	var result := PackedVector2Array()
	for n in count / 2:
		result.append(Vector2(rng.randf_range(lo.x, hi.x), rng.randf_range(lo.y, hi.y)))
	var near: Array[PackedVector2Array] = []
	for kind: FeatureRibbonPlanner.Kind in [KIND_ROAD, KIND_RIVER]:
		var halves := FeatureRibbonPlanner.half_widths(grid, kind)
		var lines := FeatureRibbonPlanner.lines(grid, kind)
		for li in lines.size():
			if lines[li].size() > 1:
				near.append(lines[li])
				near.append(PackedVector2Array([Vector2(halves[li][0], 0.0)]))
	var span := MapScale.to_units(6.0)
	while result.size() < count:
		var pick := rng.randi_range(0, near.size() / 2 - 1)
		var line := near[2 * pick]
		var half: float = near[2 * pick + 1][0].x
		var i := rng.randi_range(0, line.size() - 2)
		var p := line[i].lerp(line[i + 1], rng.randf())
		var dir := (line[i + 1] - line[i]).normalized().orthogonal()
		result.append(p + dir * (half + rng.randf_range(-span, span)))
	return result


## Every question's answers on `points`: [is_clear, then on every EDGE_EVERY-th point edge < limit
## per kind and limit].
static func _answers(grid: HexGrid, points: PackedVector2Array, cells: RibbonNearCells) -> Array:
	var limits := _limits()
	var answers: Array = []
	for n in points.size():
		var p := points[n]
		var row := PackedByteArray()
		row.append(
			int(
				(
					cells.is_clear(p.x, p.y)
					if cells != null
					else FeatureRibbonPlanner.is_clear(grid, p.x, p.y)
				)
			)
		)
		if n % EDGE_EVERY != 0:
			answers.append(row)
			continue
		for kind: FeatureRibbonPlanner.Kind in [KIND_ROAD, KIND_RIVER]:
			for limit in limits:
				row.append(
					int(
						(
							cells.edge_within(kind, p.x, p.y, limit)
							if cells != null
							else FeatureRibbonPlanner.edge_distance(grid, kind, p.x, p.y) < limit
						)
					)
				)
		answers.append(row)
	return answers


## The limits TreeFeatures asks with (crown, margin, margin - verge) and one above the cells'
## reach (the whole-list scan).
static func _limits() -> PackedFloat32Array:
	var m := MapScale.metres_per_unit
	return PackedFloat32Array(
		[
			TreeFeatures.ROAD_CROWN_MIN_M / m,
			TreeFeatures.ROAD_MARGIN_M / m,
			(TreeFeatures.ROAD_MARGIN_M - FeatureRibbonPlanner.ROAD_VERGE_M) / m,
			12.0 / m,
		]
	)


func _assert_same(grid: HexGrid, count: int) -> void:
	var points := _points(grid, count)
	var expected := _answers(grid, points, null)
	var cells := TreeFeatures.near_cells(grid)
	var got := _answers(grid, points, cells)
	var differ := 0
	var yes := 0
	for n in points.size():
		if got[n] != expected[n]:
			differ += 1
		yes += (expected[n] as PackedByteArray).count(1)
	assert_eq(differ, 0, "points answered differently")
	assert_true(yes > count / 8, "the edge points meet the ribbons (%d yes)" % yes)
	var road_runs: PackedVector4Array = cells._kinds[KIND_ROAD][3]
	assert_true(road_runs.size() > 4, "the questions go through the runs")
	# From the pool, another cells object.
	var pooled := TreeFeatures.near_cells(grid)
	var parts: Array = []
	parts.resize(8)
	var part := func(k: int) -> void:
		parts[k] = _answers(grid, points.slice(k * count / 8, (k + 1) * count / 8), pooled)
	var id := WorkerThreadPool.add_group_task(part, 8, 4)
	WorkerThreadPool.wait_for_group_task_completion(id)
	var joined: Array = []
	for k in 8:
		joined.append_array(parts[k])
	assert_eq(var_to_bytes(joined), var_to_bytes(expected), "the pool's answers")


func test_cells_answer_like_the_index_on_hex_link_ribbons() -> void:
	_assert_same(_links(), POINTS)


func test_cells_answer_like_the_index_on_real_roads() -> void:
	var grid := _real()
	assert_true(RoadRibbons.active(grid), "real roads")
	_assert_same(grid, 4000)  # a multiple of 8 x EDGE_EVERY: the pool parts keep the edge rows


func test_a_grid_without_ribbons_is_clear_everywhere() -> void:
	var grid := Fixtures.plains_grid(2)
	var cells := TreeFeatures.near_cells(grid)
	assert_true(cells.is_clear(0.1, 0.2))
	assert_false(cells.edge_within(KIND_ROAD, 0.1, 0.2, 1.0))


## The tree lines along the real roads and two OSM rows (one across a road): cut with the cells,
## on one thread and on the pool, they equal the lines cut through the index lists.
func test_tree_lines_cut_with_the_cells_equal_the_index_cut() -> void:
	var grid := _real()
	var surface := TerrainSurface.new(grid)
	var features := TreeFeatureSet.new()
	for row: PackedVector2Array in [
		PackedVector2Array([Vector2(20, 30), Vector2(400, 90), Vector2(700, 60)]),
		PackedVector2Array([Vector2(130, -50), Vector2(110, 500)]),
	]:
		features.rows.append(row)
		var box := Rect2(row[0], Vector2.ZERO)
		for p in row:
			box = box.expand(p)
		features.row_bounds.append(box)
	var rect := Rect2(Vector2(-6, -6), Vector2(14, 14))
	var lines := func(threads: bool, cells: bool) -> PackedByteArray:
		var made := TreeLines.build(
			grid, surface, 7, rect, null, null, features, Callable(), threads, cells
		)
		return var_to_bytes([made.vertices, made.pieces, made.bounds, made.runs, made.run_kinds])
	var reference: PackedByteArray = lines.call(false, false)
	var made := TreeLines.build(grid, surface, 7, rect, null, null, features, Callable())
	assert_true(made.piece_count() > 20, "%d pieces" % made.piece_count())
	assert_true(made.run_kinds.has(TreeLines.Kind.ROW) and made.run_kinds.has(TreeLines.Kind.ROAD))
	assert_eq(lines.call(false, true), reference, "one thread")
	assert_eq(lines.call(true, true), reference, "the pool")
	# MapView's way: poll the cut (it starts its second step) until done, then take the lines.
	var cut := TreeLines.Cut.new(
		grid, surface, 7, rect, null, null, features, Callable(), true, true
	)
	var polls := 0
	while not cut.poll():
		polls += 1
		OS.delay_usec(200)
	var polled := cut.result()
	assert_eq(
		var_to_bytes(
			[polled.vertices, polled.pieces, polled.bounds, polled.runs, polled.run_kinds]
		),
		reference,
		"polled (%d polls)" % polls
	)
	assert_eq(cut.result(), polled, "the runs are listed once")
