extends TestCase
## Plan time of the railways (TASK-219b) on the real contact-battle cut at Suwałki station
## (operational hex 34,34) with its water and roads: a worker job's geometry within the 20 ms of the
## performance budget; the profile of every line is solved once, on the first worker.

const JOB_BUDGET_MS := 20.0
const SOLVE_BUDGET_MS := 500.0


func after_each() -> void:
	MapScale.reset()


func test_a_chunk_of_the_suwalki_station_cut_plans_within_the_budget() -> void:
	var setup := TerrainViewSetup.build(&"suwalki_theatre", MapTiles.offset_to_axial(34, 34))
	var grid := Scenario.from_setup(setup).grid
	MapScale.apply_map_id(setup.map_id)
	var mpu := MapScale.metres_per_unit
	var surface := TerrainSurface.new(grid)
	surface.water = WaterTerrain.for_grid(grid, mpu)
	surface.prime()
	var index := RoadRibbonChunks.new(grid)
	var drape := func(points: PackedVector2Array) -> PackedVector3Array:
		return OverlayGeometry.drape_with(points, surface.ground_height, 0.0)
	var started := Time.get_ticks_usec()
	var planner := RailwayPlanner.new(
		grid, Railways.metres_ground(drape), surface.water, index.runs_in
	)
	var lines_ms := (Time.get_ticks_usec() - started) / 1000.0
	planner.solve()
	var railways := Railways.new()
	railways._planner = planner
	var most := 0.0
	var most_chunk := 0.0
	var total := 0.0
	var chunks := 0
	for x in range(-1, 9):
		for y in range(-1, 7):
			var count := railways.parts(Vector2i(x, y))
			var whole := 0.0
			var vertices := 0
			for part in count:
				started = Time.get_ticks_usec()
				var made := railways.plan_part(Vector2i(x, y), part, count)
				var ms := (Time.get_ticks_usec() - started) / 1000.0
				whole += ms
				most = maxf(most, ms)
				vertices += (made["track"]["vertices"] as PackedVector3Array).size()
			if vertices > 0:
				chunks += 1
				total += whole
				most_chunk = maxf(most_chunk, whole)
	railways.free()
	print(
		(
			"railways 34:34: lines %.1f, solve %.1f ms, %d chunks, avg %.1f max %.1f ms, job %.1f ms"
			% [
				lines_ms,
				planner.stats["solve_ms"],
				chunks,
				total / maxi(chunks, 1),
				most_chunk,
				most
			]
		)
	)
	assert_true(chunks > 5, "%d chunks" % chunks)
	assert_true(most < JOB_BUDGET_MS, "a job plans in %.1f ms" % most)
	assert_true(float(planner.stats["solve_ms"]) < SOLVE_BUDGET_MS)
