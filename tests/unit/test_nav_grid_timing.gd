extends TestCase
## Wall-clock budgets of NavGrid on the Suwalki battle map (TASK-206; listed in
## tests/timing_tests.txt, so they run alone). With the native library (TASK-298) the targets hold:
## an area within 20 ms, a path in it within 5 ms. Without it the GDScript search takes ~0.5 s and
## only loose bounds apply.

static var _map: TacticalMap
static var _nav: NavGrid
static var _build_ms := 0.0


func before_all() -> void:
	_map = TacticalMap.from_imported(ImportedMap.find(Scenario.SUWALKI_MAP_ID))
	var started := Time.get_ticks_usec()
	_nav = NavGrid.build(_map)
	_build_ms = (Time.get_ticks_usec() - started) / 1000.0


func after_all() -> void:
	_map = null
	_nav = null


func _centre(col: int, row: int) -> Vector2:
	return _map.hex_centre(MapTiles.offset_to_axial(col, row))


func test_the_suwalki_grid_builds_within_2_s() -> void:
	assert_true(_nav.cell_count() > 500000, "%d cells" % _nav.cell_count())
	assert_true(_build_ms < 2000.0, "build %.1f ms" % _build_ms)


func test_a_1250_m_reachable_area_and_paths_in_it_stay_within_budget() -> void:
	var from := _centre(4, 12)
	var budget := NavGrid.cost_of(1250.0, 1)
	var started := Time.get_ticks_usec()
	var area := _nav.reachable_area(from, budget)
	var area_ms := (Time.get_ticks_usec() - started) / 1000.0
	assert_true(area.cells.size() > 20000, "%d cells" % area.cells.size())
	assert_true(area_ms < (20.0 if NavGrid.has_native() else 2000.0), "area %.1f ms" % area_ms)
	# Paths inside the area reuse its search tree.
	var far := area.cells[area.cells.size() - 1]
	started = Time.get_ticks_usec()
	var result := _nav.find_path(from, _nav.cell_centre(far), budget)
	var path_ms := (Time.get_ticks_usec() - started) / 1000.0
	assert_false((result["path"] as PackedVector2Array).is_empty(), "the farthest cell")
	assert_true(path_ms < (5.0 if NavGrid.has_native() else 50.0), "path %.1f ms" % path_ms)
