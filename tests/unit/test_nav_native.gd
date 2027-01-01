extends TestCase
## The native reachable-area search (TASK-298, native/src/native_nav.cpp) returns exactly what the
## GDScript search returns: cells in the same order, costs, search tree and outline.

const Fixtures := preload("res://tests/fixtures.gd")


func after_each() -> void:
	NavGrid.use_native = true


## Compares both searches of `nav`; the number of reached cells.
func _compare(nav: NavGrid, start: int, budget: int, obstacles: PackedVector3Array) -> int:
	var native: Dictionary = nav._native.call(&"search_area", start, budget, obstacles)
	var script := nav._search_area(start, budget, obstacles)
	for key: String in ["cells", "costs", "rect", "dist", "parent"]:
		assert_true(native[key] == script[key], "%s of cell %d, budget %d" % [key, start, budget])
	var loops: Array[PackedVector2Array] = []
	loops.assign(native["boundary"])
	assert_true(loops == script["boundary"], "outline of cell %d, budget %d" % [start, budget])
	return (script["cells"] as PackedInt32Array).size()


func test_the_library_is_loaded() -> void:
	# On a platform without a built library the game runs on the GDScript search.
	if OS.get_name() not in ["Linux", "Windows"]:
		return
	assert_true(NavGrid.has_native(), "run tools/build_native.sh, then godot --import")


func test_random_queries_agree_on_random_maps() -> void:
	if not NavGrid.has_native():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 298
	var reached := 0
	for map_seed in 4:
		var map := TacticalMap.from_grid(Fixtures.mixed_map(map_seed + 1, 6, 5))
		var nav := NavGrid.build(map)
		for k in 6:
			var start := rng.randi_range(0, nav.cell_count() - 1)
			while not nav.is_open(start):
				start = rng.randi_range(0, nav.cell_count() - 1)
			var obstacles := PackedVector3Array()
			var centre := nav.cell_centre(start)
			for i in k * 2:
				var at := centre + Vector2(rng.randf_range(-150, 150), rng.randf_range(-150, 150))
				obstacles.append(Vector3(at.x, at.y, rng.randf_range(3.0, 40.0)))
			reached += _compare(nav, start, rng.randi_range(0, 60000), obstacles)
	assert_true(reached > 2000, "%d cells" % reached)


func test_random_paths_agree() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2980
	var found := 0
	var bent := 0
	for map_seed in 3:
		var map := TacticalMap.from_grid(Fixtures.mixed_map(map_seed + 5, 6, 5))
		var navs: Array[NavGrid] = [NavGrid.build(map), NavGrid.build(map)]
		for k in 25:
			var from := (
				map.bounds_m.position + map.bounds_m.size * Vector2(rng.randf(), rng.randf())
			)
			var to := map.bounds_m.position + map.bounds_m.size * Vector2(rng.randf(), rng.randf())
			var obstacles := PackedVector3Array()
			for i in k % 5:
				var at := from.lerp(to, rng.randf())
				obstacles.append(Vector3(at.x, at.y, rng.randf_range(3.0, 40.0)))
			var results: Array[Dictionary] = []
			for native: bool in [true, false]:
				NavGrid.use_native = native
				results.append(navs[int(native)].find_path(from, to, 400000, obstacles))
			assert_eq(results[0], results[1], "%s to %s" % [from, to])
			found += int(results[1]["cost"] > 0)
			bent += int((results[1]["path"] as PackedVector2Array).size() > 2)
	assert_true(found > 20 and bent > 10, "%d paths, %d with a corner" % [found, bent])


func test_both_searches_give_the_same_area_and_path() -> void:
	var map := TacticalMap.from_grid(Fixtures.mixed_map(3, 6, 5))
	var from := Vector2.ZERO
	var areas: Array[NavArea] = []
	var paths: Array[Dictionary] = []
	for native: bool in [true, false]:
		NavGrid.use_native = native
		var nav := NavGrid.build(map)
		var start := 0
		while not nav.is_open(start):
			start += 1
		from = nav.cell_centre(start)
		var area := nav.reachable_area(from, 50000)
		areas.append(area)
		paths.append(nav.find_path(from, nav.cell_centre(area.cells[-1]), 50000))
	assert_eq(areas[0].cells, areas[1].cells)
	assert_eq(areas[0].boundary, areas[1].boundary)
	assert_eq(paths[0], paths[1])


## A path asked for before the area is known is the one the area gives (TASK-292).
func test_a_single_path_equals_the_one_of_the_area() -> void:
	if not NavGrid.has_native():
		return
	var map := TacticalMap.from_grid(Fixtures.mixed_map(9, 6, 5))
	var rng := RandomNumberGenerator.new()
	rng.seed = 292
	var found := 0
	for k in 30:
		var area := map.bounds_m
		var from := area.position + area.size * Vector2(rng.randf(), rng.randf())
		var to := area.position + area.size * Vector2(rng.randf(), rng.randf())
		var budget := rng.randi_range(0, 300000)
		var nav := NavGrid.build(map)
		var alone := nav.find_path(from, to, budget)
		var known := NavGrid.build(map)
		known.reachable_area(from, budget)
		assert_eq(alone, known.find_path(from, to, budget), "%s to %s" % [from, to])
		found += int(alone["cost"] > 0)
	assert_true(found > 8 and found < 30, "%d paths" % found)
