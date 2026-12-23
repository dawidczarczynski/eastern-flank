extends TestCase
## TASK-275e: the map build overlaps its independent stages on the worker threads; what they make
## stays bit-identical. The ribbon clearance index is registered in parts on the pool (merged in
## part order: the serial index whatever the threads or the completion order), the satellite
## colour is cut on a worker, and the build yields frames while it waits for either.

signal step

const Fixtures := preload("res://tests/fixtures.gd")
const KIND_ROAD := FeatureRibbonPlanner.Kind.ROAD
const KIND_RIVER := FeatureRibbonPlanner.Kind.RIVER
const LAYER_FOLDER := "res://tests/fixtures/maps/sample_layer/"

var _segments := 0


func before_each() -> void:
	_segments = FeatureRibbonPlanner.index_part_segments
	WorkerParts.shuffle_seed = 0


func after_each() -> void:
	FeatureRibbonPlanner.index_part_segments = _segments
	WorkerParts.shuffle_seed = 0
	_forget_index()


## A grid with several roads, a junction and a winding river: many lines, so small parts split it.
func _grid() -> HexGrid:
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
	_link(grid, KIND_ROAD, Vector2i(-3, -2), Vector2i(-2, -2))
	_link(grid, KIND_ROAD, Vector2i(-2, -2), Vector2i(-2, -1))
	return grid


func _link(grid: HexGrid, kind: FeatureRibbonPlanner.Kind, a: Vector2i, b: Vector2i) -> void:
	var dir := Hex.DIRECTIONS.find(b - a)
	if kind == KIND_ROAD:
		grid.set_road_links(a, grid.road_links(a) | (1 << dir))
		grid.set_road_links(b, grid.road_links(b) | (1 << ((dir + 3) % 6)))
	else:
		grid.set_river_links(a, grid.river_links(a) | (1 << dir))
		grid.set_river_links(b, grid.river_links(b) | (1 << ((dir + 3) % 6)))


## Drops the cached index (the next query builds it again).
func _forget_index() -> void:
	if FeatureRibbonPlanner.index_started():
		FeatureRibbonPlanner.clearance_index(Fixtures.plains_grid(1))
	FeatureRibbonPlanner._index_grid = 0


## The index as bytes (tiles in their order, every segment, half width and water width).
func _bytes(index: Dictionary) -> PackedByteArray:
	return var_to_bytes(index)


## The index as one thread registered it before TASK-275e (every segment of every line in order,
## then the discs; the tile of the segment's midpoint and its six neighbours).
func _reference(grid: HexGrid) -> Dictionary:
	var index := {}
	for kind: FeatureRibbonPlanner.Kind in [KIND_ROAD, KIND_RIVER]:
		var tiles := {}
		var lines := FeatureRibbonPlanner.lines(grid, kind)
		var widths := FeatureRibbonPlanner.half_widths(grid, kind)
		var water: Array[PackedFloat32Array] = FeatureRibbonPlanner._plan(grid, kind)["water"]
		for li in lines.size():
			var w := widths[li]
			for i in lines[li].size() - 1:
				var wet := 0.0
				if kind == KIND_RIVER and not water[li].is_empty():
					wet = maxf(water[li][i], water[li][i + 1])
				_add(tiles, lines[li][i], lines[li][i + 1], maxf(w[i], w[i + 1]), wet)
		for disc in FeatureRibbonPlanner.discs(grid, kind):
			_add(tiles, Vector2(disc.x, disc.y), Vector2(disc.x, disc.y), disc.z, 0.0)
		index[kind] = tiles
	return index


static func _add(tiles: Dictionary, a: Vector2, b: Vector2, half: float, water: float) -> void:
	var mid := (a + b) * 0.5
	var coord := Hex.from_world(Vector3(mid.x, 0.0, mid.y), Hex.SIZE)
	for t: Vector2i in [coord] + Hex.neighbors(coord):
		var entry: Array = tiles.get_or_add(
			t, [PackedVector2Array(), PackedFloat32Array(), PackedFloat32Array()]
		)
		entry[0] = (entry[0] as PackedVector2Array) + PackedVector2Array([a, b])
		entry[1] = (entry[1] as PackedFloat32Array) + PackedFloat32Array([half])
		entry[2] = (entry[2] as PackedFloat32Array) + PackedFloat32Array([water])


## The index built with parts of `segments` segments: on the pool (`threads`) or serially.
func _index(grid: HexGrid, segments: int, threads: bool) -> Dictionary:
	_forget_index()
	FeatureRibbonPlanner.index_part_segments = segments
	if threads:
		FeatureRibbonPlanner.start_index(grid, true)
		assert_true(FeatureRibbonPlanner.index_started(), "a build waits to be joined")
	return FeatureRibbonPlanner.clearance_index(grid)


func test_the_index_in_parts_equals_the_serial_registration_before_the_task() -> void:
	var grid := _grid()
	var want := _bytes(_reference(grid))
	FeatureRibbonPlanner.index_part_segments = 3
	var parts := FeatureRibbonPlanner.index_parts(grid).size()
	assert_true(parts >= 5, "the fixture splits into %d parts" % parts)
	for segments in [1, 3, 7, 1_000_000]:
		assert_eq(_bytes(_index(grid, segments, false)), want, "%d segments a part" % segments)


## TASK-275o: the grouped registration (one tile lookup a segment, slices per tile) on real roads –
## a street grid whose lines leave tiles and come back, a weaving road, hex river links – equals the
## one-by-one registration, tile order included, in parts of any size.
func test_the_grouped_registration_of_real_roads_equals_the_serial_one() -> void:
	var grid: HexGrid = preload("res://tests/unit/test_bridge_site_lookup.gd")._streets()
	var river: Array[Vector2i] = [Vector2i(-2, 1)]
	for i in 3:
		river.append(river[-1] + Hex.DIRECTIONS[0 if i % 2 == 0 else 1])
	for i in river.size() - 1:
		_link(grid, KIND_RIVER, river[i], river[i + 1])
	assert_true(RoadRibbons.active(grid), "real roads")
	var want := _bytes(_reference(grid))
	for segments in [5, 40, 1_000_000]:
		assert_eq(_bytes(_index(grid, segments, false)), want, "%d segments a part" % segments)
	assert_eq(_bytes(_index(grid, 40, true)), want, "parts on the pool")


## The 1-thread vs 4-thread criterion: the serial path runs every part and the merge on the calling
## thread, the pool path spreads them over the worker threads (4 on the target).
func test_one_thread_the_pool_and_any_completion_order_give_the_same_index() -> void:
	var grid := _grid()
	var want := _bytes(_index(grid, 1_000_000, false))
	assert_eq(_bytes(_index(grid, 2, true)), want, "parts on the pool")
	assert_false(FeatureRibbonPlanner.index_started(), "the query joined the build")
	for seed_value in [1, 7, 12345]:
		WorkerParts.shuffle_seed = seed_value
		assert_eq(_bytes(_index(grid, 2, false)), want, "shuffled order, seed %d" % seed_value)


func test_index_parts_are_pure_off_the_main_thread() -> void:
	var grid := _grid()
	FeatureRibbonPlanner.index_part_segments = 4
	FeatureRibbonPlanner.prime_plans(grid)
	var parts := FeatureRibbonPlanner.index_parts(grid)
	var plans := FeatureRibbonPlanner.index_plans(grid)
	var all := func() -> Array:
		var made: Array = []
		for part: Array in parts:
			made.append(FeatureRibbonPlanner.index_part(plans, part))
		return made
	var thread := Thread.new()
	thread.start(all)
	var off_main: Array = thread.wait_to_finish()
	assert_eq(var_to_bytes(off_main), var_to_bytes(all.call()))


func test_a_started_index_of_another_grid_is_joined_and_not_used() -> void:
	var grid := _grid()
	var other := Fixtures.plains_grid(3)
	_link(other, KIND_ROAD, Vector2i(0, 0), Vector2i(1, 0))
	var want := _bytes(_reference(other))
	_forget_index()
	FeatureRibbonPlanner.start_index(grid, true)
	assert_eq(_bytes(FeatureRibbonPlanner.clearance_index(other)), want)
	assert_false(FeatureRibbonPlanner.index_started())
	assert_false(FeatureRibbonPlanner.is_clear(other, 0.5, 0.0), "the other grid's road")


func test_worker_parts_return_in_part_order_threaded_and_shuffled() -> void:
	var square := func(n: int) -> int: return n * n
	var want := [0, 1, 4, 9, 16, 25, 36]
	var pooled := WorkerParts.start(7, square, true, "Parts")
	assert_eq(pooled.results(), want, "pool")
	assert_true(pooled.done())
	WorkerParts.shuffle_seed = 3
	var order: Array = []
	var log_order := func(n: int) -> int:
		order.append(n)
		return n * n
	assert_eq(WorkerParts.start(7, log_order, false).results(), want, "shuffled")
	assert_true(order != range(7), "ran out of order")
	var calls: Array[int] = [0]
	var total := func(results: Array) -> int:
		calls[0] += 1
		var sum := 0
		for r: int in results:
			sum = sum * 10 + r
		return sum
	for threads: bool in [true, false]:
		calls[0] = 0
		var parts := WorkerParts.start(4, func(n: int) -> int: return n + 1, threads, "P", total)
		assert_eq(parts.final(), 1234, "finish sees the results in part order")
		assert_eq(calls[0], 1, "finish runs once")


func test_the_colour_cut_off_the_main_thread_equals_the_one_on_it() -> void:
	var layer := TacticalLayer.from_folder(LAYER_FOLDER)
	var region := Rect2i(0, 0, layer.width, layer.height)
	var cut := func() -> SatelliteColour: return SatelliteColour.from_layer(layer, region, 1.0)
	var thread := Thread.new()
	thread.start(cut)
	var off_main: SatelliteColour = thread.wait_to_finish()
	var on_main: SatelliteColour = cut.call()
	assert_true(off_main != null and on_main != null)
	assert_eq(off_main.image.get_data(), on_main.image.get_data())
	assert_eq(off_main.rect, on_main.rect)


func test_a_build_yields_frames_while_the_colour_job_runs_and_then_takes_its_colour() -> void:
	var view := MapView.new()
	view._ready()
	var gate := Semaphore.new()
	view.satellite_job = WorkerJob.start(
		func() -> SatelliteColour:
			gate.wait()
			return null,
		true,
		"Colour"
	)
	view.build_pause = step
	view.build_pause_usec = 0
	view.build(Fixtures.plains_grid(2))
	for i in 30:
		step.emit()
	assert_true(view.is_building(), "the build waits for the colour job, a frame at a time")
	assert_true(view.satellite_job != null, "not joined yet")
	gate.post()
	var pauses := 0
	while view.is_building() and pauses < 20000:
		step.emit()
		pauses += 1
		OS.delay_usec(200)
	assert_false(view.is_building(), "the build finishes once the job is done")
	assert_eq(view.satellite_job, null, "joined")
	assert_true(view.terrain() != null)
	view.free()


## The coarse terrain plans queued on the pool (start_coarse, then joined by build_all_coarse)
## build the same meshes as the plans made on the calling thread.
func test_coarse_plans_queued_on_the_pool_equal_the_serial_ones() -> void:
	var grid := Fixtures.plains_grid(3)
	var lattice := TerrainLattice.new(Rect2(-6.0, -6.0, 12.0, 12.0), TerrainSurface.new(grid))
	var serial := TerrainChunks.new(grid, 1.0, lattice, null)
	serial.build_all_coarse(false)
	var pooled := TerrainChunks.new(grid, 1.0, lattice, null)
	pooled.start_coarse(true)
	pooled.build_all_coarse(true)
	assert_eq(_meshes(pooled.coarse_root), _meshes(serial.coarse_root))
	assert_true(_meshes(serial.coarse_root).size() > 0, "the fixture has coarse groups")
	serial.coarse_root.free()
	serial.fine_root.free()
	pooled.coarse_root.free()
	pooled.fine_root.free()


## The surface arrays of every mesh under `root`, as bytes.
func _meshes(root: Node) -> Array:
	var result: Array = []
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mesh := (child as MeshInstance3D).mesh as ArrayMesh
		for surface in mesh.get_surface_count():
			result.append(var_to_bytes(mesh.surface_get_arrays(surface)))
	return result


## A view freed right after a build queued its worker jobs (the clearance index, the coarse terrain
## plans, a colour job) joins them first: no task outlives the view.
func test_a_view_freed_mid_build_joins_its_worker_jobs() -> void:
	var view := MapView.new()
	view._ready()
	var grid := _grid()
	view.satellite_job = WorkerJob.start(func() -> SatelliteColour: return null, true, "Colour")
	view.build_pause = step
	view.build_pause_usec = 0
	view.build(grid)
	var pauses := 0
	while view.is_building() and not FeatureRibbonPlanner.index_started() and pauses < 20000:
		step.emit()
		pauses += 1
		OS.delay_usec(200)
	assert_true(view.is_building(), "suspended mid-build")
	assert_true(FeatureRibbonPlanner.index_started(), "the index build was queued")
	view.free()
	assert_false(FeatureRibbonPlanner.index_started(), "freeing the view joined the index build")
	assert_true(WaterSurfaces._prepared.is_empty(), "the water mesh arrays")
	assert_true(WaterField._pending == null, "the water field")
	assert_eq(
		WorkerCrew._helpers.size(), 0, "and every crew helper (left at exit they crash Godot)"
	)
