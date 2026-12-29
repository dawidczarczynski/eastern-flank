extends TestCase
## Plan time of the railways (TASK-219b) on the real contact-battle cut at Suwałki station
## (operational hex 34,34) with its water and roads: a worker job's geometry within the 20 ms of the
## performance budget; the profile of every line is solved once, on the first worker.
##
## One sample of a job of 6-10 ms now and then takes 20-40 ms on a busy machine, so a job over the
## budget is timed again and counts with the best of JOB_TRIES. That hides no regression: every
## job is checked, a retry finds the planner's caches as the first try did, and a job that really
## costs more than the budget is over it every time. The solve is timed the same way, each try on a
## new planner.

const JOB_BUDGET_MS := 20.0
const JOB_TRIES := 3
## Wait before the next try: another process's burst slows tries in a row all alike.
const PAUSE_MS := 300
const SOLVE_BUDGET_MS := 500.0


func after_each() -> void:
	MapScale.reset()


## Milliseconds of `job`, the best of JOB_TRIES if the first one is over the budget; `rewind` puts
## back what a try left in the caches.
static func _job_ms(job: Callable, rewind := Callable()) -> float:
	var best := INF
	for n in JOB_TRIES:
		if n > 0:
			OS.delay_msec(PAUSE_MS)
			if rewind.is_valid():
				rewind.call()
		var started := Time.get_ticks_usec()
		job.call()
		best = minf(best, (Time.get_ticks_usec() - started) / 1000.0)
		if best < JOB_BUDGET_MS:
			break
	return best


func test_a_job_over_the_budget_once_is_timed_again_and_a_slow_one_stays_over() -> void:
	var calls := [0]
	var hit_once := func() -> void:
		calls[0] += 1
		if calls[0] == 1:
			OS.delay_msec(roundi(JOB_BUDGET_MS) + 2)
	assert_true(_job_ms(hit_once) < JOB_BUDGET_MS)
	assert_eq(calls[0], 2)
	var slow := func() -> void: OS.delay_msec(roundi(JOB_BUDGET_MS) + 2)
	assert_true(_job_ms(slow) >= JOB_BUDGET_MS)


func test_a_chunk_of_the_suwalki_station_cut_plans_within_the_budget() -> void:
	var setup := TerrainViewSetup.build(&"suwalki_theatre", MapTiles.offset_to_axial(34, 34))
	var grid := Scenario.from_setup(setup).map.grid()
	MapScale.apply_map_id(setup.map_id)
	var mpu := MapScale.metres_per_unit
	var surface := TerrainSurface.new(grid)
	surface.water = WaterTerrain.for_grid(grid, mpu)
	surface.prime()
	var index := RoadRibbonChunks.new(grid)
	var drape := func(points: PackedVector2Array) -> PackedVector3Array:
		return OverlayGeometry.drape_with(points, surface.ground_height, 0.0)
	var planner: RailwayPlanner
	var lines_ms := 0.0
	var solve_ms := INF
	for n in JOB_TRIES:
		if n > 0:
			OS.delay_msec(PAUSE_MS)
		var started := Time.get_ticks_usec()
		planner = RailwayPlanner.new(
			grid, Railways.metres_ground(drape), surface.water, index.runs_in
		)
		lines_ms = (Time.get_ticks_usec() - started) / 1000.0
		planner.solve()
		solve_ms = minf(solve_ms, planner.stats["solve_ms"])
		if solve_ms < SOLVE_BUDGET_MS:
			break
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
				var made := [{}]
				var ms := _job_ms(
					func() -> void: made[0] = railways.plan_part(Vector2i(x, y), part, count)
				)
				whole += ms
				most = maxf(most, ms)
				vertices += (made[0]["track"]["vertices"] as PackedVector3Array).size()
			if vertices > 0:
				chunks += 1
				total += whole
				most_chunk = maxf(most_chunk, whole)
	railways.free()
	print(
		(
			"railways 34:34: lines %.1f, solve %.1f ms, %d chunks, avg %.1f max %.1f ms, job %.1f ms"
			% [lines_ms, solve_ms, chunks, total / maxi(chunks, 1), most_chunk, most]
		)
	)
	assert_true(chunks > 5, "%d chunks" % chunks)
	assert_true(most < JOB_BUDGET_MS, "a job plans in %.1f ms" % most)
	assert_true(solve_ms < SOLVE_BUDGET_MS, "the solve takes %.1f ms" % solve_ms)


## What stands along them (TASK-219c): a chunk within the budget, the sites of the map once.
## 34,34: Suwałki station; 44,48: an electrified station with eight double lines.
func test_a_chunk_of_the_station_furniture_plans_within_the_budget() -> void:
	for contact: Vector2i in [Vector2i(34, 34), Vector2i(44, 48)]:
		_time_furniture(contact)


func _time_furniture(contact: Vector2i) -> void:
	var setup := TerrainViewSetup.build(
		&"suwalki_theatre", MapTiles.offset_to_axial(contact.x, contact.y)
	)
	var grid := Scenario.from_setup(setup).map.grid()
	MapScale.apply_map_id(setup.map_id)
	var surface := TerrainSurface.new(grid)
	surface.water = WaterTerrain.for_grid(grid, MapScale.metres_per_unit)
	surface.prime()
	var drape := func(points: PackedVector2Array) -> PackedVector3Array:
		return OverlayGeometry.drape_with(points, surface.ground_height, 0.0)
	var roads := RoadRibbonChunks.new(grid)
	var planner := RailwayPlanner.new(
		grid, Railways.metres_ground(drape), surface.water, roads.runs_in
	)
	planner.solve()
	var field := RailwayFurnitureField.new()
	var cover := BattleCover.for_battle(setup, "", 1, grid)
	field.setup(planner, grid.rail_points(), Rect2(), cover, surface.water)
	var started := Time.get_ticks_usec()
	field.planner()._find_sites()
	var sites_ms := (Time.get_ticks_usec() - started) / 1000.0
	var planner_of_items := field.planner()
	var times: Array[float] = []
	var most_items := 0
	for x in range(-2, 26):
		for y in range(-2, 22):
			var count := field.parts(Vector2i(x, y))
			for part in count:
				var plan := [{}]
				var near_cells := planner_of_items._near_cells.duplicate()
				var block_feet := planner_of_items._block_feet.duplicate()
				var ms := _job_ms(
					func() -> void: plan[0] = field.plan_part(Vector2i(x, y), part, count),
					func() -> void:
						planner_of_items._near_cells = near_cells.duplicate()
						planner_of_items._block_feet = block_feet.duplicate()
				)
				if not plan[0].is_empty():
					times.append(ms)
					most_items = maxi(most_items, plan[0]["items"])
	field.free()
	times.sort()
	print(
		(
			"railway furniture %s: sites %.1f ms, %d jobs, median %.1f max %.1f ms, %d items"
			% [contact, sites_ms, times.size(), times[times.size() / 2], times[-1], most_items]
		)
	)
	assert_true(times.size() > 5)
	assert_true(times[-1] < JOB_BUDGET_MS, "a job plans in %.1f ms" % times[-1])
	assert_true(sites_ms < SOLVE_BUDGET_MS, "sites in %.1f ms" % sites_ms)
