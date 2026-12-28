extends TestCase
## Build time of the grade-separated crossings (TASK-255, RoadElevation) on the real contact-battle
## cut at operational hex 32,37 (the S61 interchange), with the real water's ground, as the game
## solves it: exact ground heights asked in two queries (TASK-301). 39-45 ms on the i5-2500K with
## other work running, of it ~9 ms ground; the median of three solves must hold the 50 ms budget of
## TASK-255.

const BUDGET_MS := 50.0
const SOLVES := 3


func after_each() -> void:
	MapScale.reset()


func test_the_32_37_cut_solves_within_the_budget() -> void:
	var setup := TerrainViewSetup.build(&"suwalki_theatre", MapTiles.offset_to_axial(32, 37))
	var grid := Scenario.from_setup(setup).map.grid()
	MapScale.apply_map_id(setup.map_id)
	var mpu := MapScale.metres_per_unit
	var surface := TerrainSurface.new(grid)
	surface.prime()
	var index := RoadRibbonChunks.new(grid)
	var info := RoadRibbons.junction_info(grid)
	var courses := RoadRibbons.courses(grid)
	surface.water = WaterTerrain.for_grid(grid, mpu)
	var ground := func(points: PackedVector2Array) -> PackedFloat32Array:
		var out := PackedFloat32Array()
		out.resize(points.size())
		for k in points.size():
			out[k] = surface.ground_height(points[k].x / mpu, points[k].y / mpu) * mpu
		return out
	var times: Array[float] = []
	var elevation: RoadElevation
	for _solve in SOLVES:
		var started := Time.get_ticks_usec()
		elevation = RoadElevation.solve(
			grid.roads(), courses, ground, info["half"], info["verge"], index.runs_in
		)
		times.append((Time.get_ticks_usec() - started) / 1000.0)
	times.sort()
	var elapsed := times[SOLVES / 2]
	var stats := elevation.stats()
	print("road elevation 32:37: %s ms, %s" % [times, stats])
	assert_true(int(stats["crossings"]) >= 20, "the interchanges' crossings: %s" % stats)
	assert_true(elapsed < BUDGET_MS, "solved in %.1f ms" % elapsed)
