extends TestCase
## TASK-275i: the cheaper road ribbon plan – the junction memo shared by the cells
## (RoadJunctions.Memo), the strips' sections and quads, the junction patches and the cells'
## interval ownership written without a call per vertex – gives the arrays of the code before it
## bit for bit. The md5s below were first recorded with the code of c0d9a8b (before the change) and
## anew for the tapers of TASK-314 (with every road at the width of its data that code still gave
## the old ones) on the street grid fixture and on real cells of the terrain viewer's 47:45 cut; the
## plans are the same with a cold or warm memo, in forward or reverse order and on 1 or 4 pool
## threads. The bridge crossings of a road tile (WaterBridges.tile_sites, asked per chunk) skip the
## water queries of road segments far from any water and are the crossings of the per-segment
## search.

const Chunks := preload("res://tests/unit/test_road_ribbon_chunks.gd")
const Lookup := preload("res://tests/unit/test_bridge_site_lookup.gd")
const ORIGIN := Vector2(-0.37, -0.61)
## Every 2-unit and 4-unit cell of the fixture, in `_cells` order (RoadRibbonChunks.plan).
const GOLDEN_CELLS := "7224b5a85a347f37d39950cffae6a576"
## RoadRibbons.mesh of the fixture with its bridge site (the whole-cut strips and patches).
const GOLDEN_WHOLE := "8201b5398a2469290a02198a44a0f4b2"
## RoadJunctions.build of the fixture (cuts, tangents, patches).
const GOLDEN_JUNCTIONS := "9f6d89a75c47ed8d03b2234afc41680c"
## RoadJunctions.build_near of every 2-unit cell (the cell's margins as RoadRibbonChunks.plan).
const GOLDEN_NEAR := "510f03f4932d775ea919bb57a6637587"
## The 47:45 cells REAL_CELLS (REAL_SIZE units, origin 0), no bridge sites.
const GOLDEN_REAL := "89322d7dcfc41d5c7663d6ef1d50876c"
const REAL_SIZE := 2.0
## The 47:45 cells BRIDGED_CELLS (REAL_SIZE units, origin 0) with the real water's bridge sites
## (BridgeSiteLookup.of_water): each cell's sites and its plan, planned in order by one planner,
## so the junction memo is shared across neighbouring real cells.
const GOLDEN_BRIDGED := "68d73b32169e292b74e13aae9a8b6198"
const BRIDGED_CELLS: Array[Vector2i] = [
	Vector2i(-1, 0),
	Vector2i(0, 0),
	Vector2i(1, 0),
	Vector2i(2, 0),
	Vector2i(-1, 1),
	Vector2i(0, 1),
	Vector2i(3, -2),
	Vector2i(4, -2),
]
const REAL_CELLS: Array[Vector2i] = [
	Vector2i(3, 3), Vector2i(4, 3), Vector2i(3, 11), Vector2i(3, 13)
]

static var _grid: HexGrid
static var _sites: Array[Dictionary] = []


func before_all() -> void:
	_grid = Chunks._street_grid_with_bridge()
	_sites = [{"position": Vector2(700.0, 30.0) / MapScale.metres_per_unit, "span_m": 24.0}]


func after_all() -> void:
	_grid = null
	_sites = []


func after_each() -> void:
	MapScale.reset()


## md5 of plan / mesh arrays, keys in RoadRibbons.MeshArrays order.
static func _arrays_md5(data: Dictionary, ctx: HashingContext = null) -> String:
	var own := ctx == null
	if own:
		ctx = HashingContext.new()
		ctx.start(HashingContext.HASH_MD5)
	for key: String in ["points", "indices", "uv", "dirs", "custom0", "custom1", "lift"]:
		ctx.update(var_to_bytes(data[key]))
	return ctx.finish().hex_encode() if own else ""


## md5 of a junction result: cuts by run, tangents by key, patches in order.
static func _joins_md5(joins: Dictionary, ctx: HashingContext = null) -> String:
	var own := ctx == null
	if own:
		ctx = HashingContext.new()
		ctx.start(HashingContext.HASH_MD5)
	var cuts: Dictionary = joins["cuts"]
	var runs := cuts.keys()
	runs.sort()
	for run: int in runs:
		ctx.update(var_to_bytes([run, cuts[run]]))
	var tangents: Dictionary = joins["tangents"]
	var keys := tangents.keys()
	keys.sort()
	for key: Vector2i in keys:
		ctx.update(var_to_bytes([key, tangents[key]]))
	for patch: Dictionary in joins["patches"]:
		ctx.update(var_to_bytes(patch))
	return ctx.finish().hex_encode() if own else ""


static func _cells_md5(chunks: RoadRibbonChunks, order: Array) -> Dictionary:
	var out := {}
	for entry: Array in order:
		out[entry] = _arrays_md5(chunks.plan(ORIGIN, entry[0], entry[1]))
	return out


## [size, cell] of every 2-unit and 4-unit cell of the fixture.
static func _fixture_cells() -> Array:
	var order := []
	for size: float in [2.0, 4.0]:
		for cell in Chunks._cells(_grid, size):
			order.append([size, cell])
	return order


func test_the_cell_plans_are_the_plans_before() -> void:
	var chunks := RoadRibbonChunks.new(_grid, _sites)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	for entry: Array in _fixture_cells():
		_arrays_md5(chunks.plan(ORIGIN, entry[0], entry[1]), ctx)
	assert_eq(ctx.finish().hex_encode(), GOLDEN_CELLS)


func test_the_whole_cut_mesh_is_the_mesh_before() -> void:
	assert_eq(_arrays_md5(RoadRibbons.mesh(_grid, _sites)), GOLDEN_WHOLE)


func test_the_junctions_are_the_junctions_before() -> void:
	assert_eq(_joins_md5(RoadRibbons.junctions(_grid)), GOLDEN_JUNCTIONS)
	var chunks := RoadRibbonChunks.new(_grid, _sites)
	var mpu := MapScale.metres_per_unit
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	for cell in Chunks._cells(_grid, 2.0):
		var rect := Rect2((ORIGIN + Vector2(cell) * 2.0) * mpu, Vector2.ONE * 2.0 * mpu)
		var node_rect := rect.grow(RoadRibbonChunks.NODE_MARGIN_M)
		var count_rect := node_rect.grow(RoadJunctions.COUNT_REACH_M)
		var near := chunks.runs_in(count_rect)
		_joins_md5(
			RoadJunctions.build_near(chunks._courses, chunks._info, near, count_rect, node_rect),
			ctx
		)
	assert_eq(ctx.finish().hex_encode(), GOLDEN_NEAR)


func test_a_cold_or_warm_memo_and_the_order_give_the_same_plans() -> void:
	var order := _fixture_cells()
	var cold := _cells_md5(RoadRibbonChunks.new(_grid, _sites), order)
	var chunks := RoadRibbonChunks.new(_grid, _sites)
	var reverse := order.duplicate()
	reverse.reverse()
	var backwards := _cells_md5(chunks, reverse)
	var warm := _cells_md5(chunks, order)
	assert_true(chunks._memo.hits > 0, "the cells share junctions")
	for entry: Array in order:
		assert_eq(backwards[entry], cold[entry], "reverse order: %s" % [entry])
		assert_eq(warm[entry], cold[entry], "warm memo: %s" % [entry])
	# Each cell planned alone, with a fresh memo.
	for entry: Array in order:
		var alone := RoadRibbonChunks.new(_grid, _sites)
		assert_eq(_arrays_md5(alone.plan(ORIGIN, entry[0], entry[1])), cold[entry], "%s" % [entry])


func test_one_or_four_pool_threads_give_the_same_plans() -> void:
	var order := _fixture_cells()
	var serial := _cells_md5(RoadRibbonChunks.new(_grid, _sites), order)
	for threads in [1, 4]:
		var chunks := RoadRibbonChunks.new(_grid, _sites)
		var got := []
		got.resize(order.size())
		var task := WorkerThreadPool.add_group_task(
			func(k: int) -> void:
				var entry: Array = order[k]
				got[k] = _arrays_md5(chunks.plan(ORIGIN, entry[0], entry[1])),
			order.size(),
			threads,
			true
		)
		WorkerThreadPool.wait_for_group_task_completion(task)
		for k in order.size():
			assert_eq(got[k], serial[order[k]], "%d threads: %s" % [threads, order[k]])


## A run with two vertices of one node key on both sides of a node rectangle's edge has only the
## inner vertex's arms there: that junction is never shared, so a cell that holds the whole node
## still gets the junction of all four arms.
func test_a_node_on_the_node_rectangle_edge_is_not_shared() -> void:
	var grid := Chunks._street_grid_with_bridge()
	var roads := RoadGeometry.new()
	Chunks._add_run(
		roads,
		PackedVector2Array(
			[
				Vector2(0.0, 0.0),
				Vector2(43.0, 0.0),
				Vector2(43.04, 0.02),
				Vector2(43.08, 0.0),
				Vector2(120.0, 0.0)
			]
		),
		3,
		0
	)
	grid.set_roads(roads)
	var chunks := RoadRibbonChunks.new(grid)
	var key := RoadCurves.key(Vector2(43.04, 0.02))
	assert_eq(RoadCurves.key(Vector2(43.0, 0.0)), key, "the two vertices share a key")
	var all := Rect2(-200.0, -200.0, 400.0, 400.0)
	var near := chunks.runs_in(all)
	# An edge between the first two vertices of the key.
	var cut := Rect2(-200.0, -200.0, 243.02, 400.0)
	var whole := RoadJunctions.build_near(chunks._courses, chunks._info, near, all, all)
	assert_true((whole["patches"] as Array).size() > 0, "the node is a junction")
	var memo := RoadJunctions.Memo.new()
	RoadJunctions.build_near(chunks._courses, chunks._info, near, all, cut, memo)
	assert_eq(memo.lookups, 0, "the edge node is neither looked up nor stored")
	var shared := RoadJunctions.build_near(chunks._courses, chunks._info, near, all, all, memo)
	assert_eq(_joins_md5(shared), _joins_md5(whole))


func test_the_memo_keeps_two_generations() -> void:
	var memo := RoadJunctions.Memo.new()
	for k in RoadJunctions.Memo.GENERATION + 5:
		memo.store(Vector2i(k, 0), [{}, {}, [k]])
	assert_eq(memo.lookup(Vector2i(0, 0)), [{}, {}, [0]], "the older generation is kept")
	for k in RoadJunctions.Memo.GENERATION * 2:
		memo.store(Vector2i(k, 1), [{}, {}, []])
	assert_eq(memo.lookup(Vector2i(3, 0)), [], "two generations later it is gone")


func test_real_cells_are_the_plans_before() -> void:
	var setup := TerrainViewSetup.build(&"suwalki_theatre", MapTiles.offset_to_axial(47, 45))
	var grid := Scenario.from_setup(setup).map.grid()
	MapScale.apply_map_id(setup.map_id)
	var chunks := RoadRibbonChunks.new(grid)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	var drawn := 0
	for cell in REAL_CELLS:
		var data := chunks.plan(Vector2.ZERO, REAL_SIZE, cell)
		drawn += (data["indices"] as PackedInt32Array).size()
		_arrays_md5(data, ctx)
	assert_eq(drawn, 246825, "the cells' indices")
	assert_eq(ctx.finish().hex_encode(), GOLDEN_REAL)


func test_real_cells_with_bridge_sites_are_the_plans_before() -> void:
	var setup := TerrainViewSetup.build(&"suwalki_theatre", MapTiles.offset_to_axial(47, 45))
	var grid := Scenario.from_setup(setup).map.grid()
	MapScale.apply_map_id(setup.map_id)
	var lookup := BridgeSiteLookup.of_water(
		grid, WaterTerrain.for_grid(grid, MapScale.metres_per_unit)
	)
	var chunks := RoadRibbonChunks.new(grid, [], false, lookup)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	var drawn := 0
	var sites := 0
	for cell in BRIDGED_CELLS:
		var found := lookup.sites_in(Rect2(Vector2(cell) * REAL_SIZE, Vector2.ONE * REAL_SIZE))
		sites += found.size()
		ctx.update(var_to_bytes(found))
		var data := chunks.plan(Vector2.ZERO, REAL_SIZE, cell)
		drawn += (data["indices"] as PackedInt32Array).size()
		_arrays_md5(data, ctx)
	assert_eq(sites, 19, "the cells' bridge sites")
	assert_eq(drawn, 485943, "the cells' indices")
	assert_eq(ctx.finish().hex_encode(), GOLDEN_BRIDGED)


## WaterBridges.tile_sites before TASK-275i: one water query per road segment.
static func _tile_sites_before(
	coord: Vector2i, entry: Array, net: WaterNetwork, mpu: float
) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var pairs: PackedVector2Array = entry[0]
	for i in pairs.size() / 2:
		var ra := pairs[2 * i]
		var rb := pairs[2 * i + 1]
		if ra == rb:
			continue
		var box := Rect2(ra * mpu, Vector2.ZERO).expand(rb * mpu).grow(30.0)
		var segments := net.segments_in(box)
		for k in range(0, segments.size(), 2):
			var reach := net.reaches[segments[k]]
			var s := segments[k + 1]
			var wa := reach.points[s] / mpu
			var wb := reach.points[s + 1] / mpu
			var hit: Variant = Geometry2D.segment_intersects_segment(ra, rb, wa, wb)
			if hit == null:
				continue
			var at: Vector2 = hit
			if Hex.from_world(Vector3(at.x, 0.0, at.y), Hex.SIZE) != coord:
				continue
			var direction := (rb - ra).normalized()
			var sin_angle := absf(direction.cross((wb - wa).normalized()))
			var water_m := lerpf(reach.width[s], reach.width[s + 1], 0.5)
			(
				found
				. append(
					{
						"position": at,
						"direction": direction,
						"span_m": BridgeSites.span_m(water_m, sin_angle),
						"water_m": water_m,
						"width_m": FeatureRibbonPlanner.BRIDGE_WIDTH_M,
						"sin": sin_angle,
					}
				)
			)
	return found


func test_the_crossings_of_every_road_tile_are_the_crossings_before() -> void:
	var grid := Lookup._streets()
	var water := Lookup._river_and_lake()
	var mpu := water.metres_per_unit
	var tiles: Dictionary = FeatureRibbonPlanner.clearance_index(grid)[
		FeatureRibbonPlanner.Kind.ROAD
	]
	var dry := 0
	var wet := 0
	for tile: Vector2i in tiles:
		var found: Array[Dictionary] = []
		WaterBridges.tile_sites(tile, tiles[tile], water.network, mpu, found)
		var before := _tile_sites_before(tile, tiles[tile], water.network, mpu)
		assert_eq(found, before, "tile %s" % tile)
		if before.is_empty():
			dry += 1
		else:
			wet += 1
	assert_true(dry > 0 and wet > 0, "%d tiles without crossings, %d with" % [dry, wet])
