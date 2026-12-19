extends TestCase
## The terrain viewer's live load log (TASK-276): its text (LoadLogText) from a timeline on a fake
## clock, a LoadJobs registry and chunk progress; the panel lives only on the terrain viewer's
## loading screen and turns its registry off when it goes.

var _now := 0


func _clock() -> int:
	return _now


func after_each() -> void:
	LoadJobs.stop()
	LoadTimeline.active = null


func _timeline() -> LoadTimeline:
	_now = 1000000
	var t := LoadTimeline.new("Terrain 47, 45", _clock)
	t.begin("map_build")
	_now += 1500000
	t.end("map_build")
	t.begin("chunk_prebuild")
	t.begin("unit_views")
	_now += 20000
	t.end("unit_views")
	t.record("plan terrain", _now - 5000, _now, LoadTimeline.Lane.WORKER)
	_now += 300000
	return t


func test_stage_lines_indent_and_mark_the_running_stage() -> void:
	var lines := LoadLogText.stage_lines(_timeline().stages())
	assert_eq(lines.size(), 4)
	assert_true((lines[0]["text"] as String).begins_with("  map_build"), lines[0]["text"])
	assert_true((lines[0]["text"] as String).contains("1500 ms"), lines[0]["text"])
	assert_false(lines[0]["running"])
	assert_true((lines[1]["text"] as String).begins_with("> chunk_prebuild"), lines[1]["text"])
	assert_true((lines[1]["text"] as String).contains("320 ms  running"), lines[1]["text"])
	assert_true(lines[1]["running"])
	assert_true((lines[2]["text"] as String).contains("    unit_views"), lines[2]["text"])
	assert_true((lines[3]["text"] as String).contains("plan terrain /w"), lines[3]["text"])
	assert_true((lines[2]["text"] as String).contains("1.50 s"), lines[2]["text"])


func test_running_stage_is_the_innermost_open_main_stage() -> void:
	var t := _timeline()
	assert_eq(LoadLogText.running_stage(t.stages()), "chunk_prebuild")
	t.begin("warm_up")
	assert_eq(LoadLogText.running_stage(t.stages()), "warm_up")
	t.finish()
	assert_eq(LoadLogText.running_stage(t.stages()), "")


func test_thread_lines_show_jobs_idle_and_the_main_stage() -> void:
	var jobs := LoadJobs.new(_clock, 1)
	jobs.submit(5)
	jobs.begin("plan buildings 12,7", 7)
	jobs.begin("plan roads 0,0", 8)
	_now += 42000
	jobs.end(8)
	var lines := LoadLogText.thread_lines(jobs.rows(), jobs.queued(), jobs.running(), "map_build")
	assert_eq(lines.size(), 4)
	assert_eq(lines[0], "queued 3  running 1")
	assert_true(lines[1].begins_with("main") and lines[1].contains("stage map_build"), lines[1])
	assert_true(lines[2].contains("plan buildings 12,7  42 ms"), lines[2])
	assert_true(lines[3].begins_with("worker 2") and lines[3].contains("idle"), lines[3])
	assert_true(lines[3].contains("1 jobs"), lines[3])


func test_layer_lines_count_planned_and_built_of_total() -> void:
	var progress := {
		&"terrain": {"built": 10, "planned": 12, "total": 40, "plan_ms": 1234.0, "build_ms": 56.0},
		&"roads": {"built": 0, "planned": 0, "total": 9, "plan_ms": 0.0, "build_ms": 0.0},
	}
	var lines := LoadLogText.layer_lines(progress)
	assert_eq(lines.size(), 2)
	assert_true(lines[0].begins_with("terrain"), lines[0])
	assert_true(lines[0].contains("plan   12/40"), lines[0])
	assert_true(lines[0].contains("built   10/40"), lines[0])
	assert_true(lines[0].contains("1234 ms"), lines[0])
	assert_true(lines[1].begins_with("roads"), lines[1])


func test_block_note_only_for_a_long_gap() -> void:
	assert_eq(LoadLogText.block_note(200.0, "map_build"), "")
	assert_eq(
		LoadLogText.block_note(12300.0, "map_build"), "main thread blocked 12.3 s in map_build"
	)


func test_panel_shows_the_three_parts_and_stops_its_registry() -> void:
	LoadTimeline.active = _timeline()
	var jobs := LoadJobs.start()
	jobs.begin("plan terrain 1,1", 99)
	var progress := func() -> Dictionary:
		return {&"terrain": {"built": 1, "planned": 2, "total": 3, "plan_ms": 4.0, "build_ms": 5.0}}
	var panel := LoadLogPanel.new(jobs, progress)
	panel.refresh()
	assert_true(panel.stage_text().contains("chunk_prebuild"), panel.stage_text())
	assert_true(panel.side_text().contains("plan terrain 1,1"), panel.side_text())
	assert_true(panel.side_text().contains("terrain"), panel.side_text())
	assert_true(panel.side_text().contains("plan    2/3"), panel.side_text())
	panel._exit_tree()  # leaving the tree with the loading screen (no live tree in the runner)
	assert_true(LoadJobs.active == null, "the panel leaving the tree turns its registry off")
	panel.free()


func test_only_the_terrain_viewer_puts_the_panel_on_its_loading_screen() -> void:
	var battle := BattleController.new()
	var battle_screen := LoadingScreen.new()
	battle._loading_screen_shown(battle_screen)
	assert_true(battle_screen.find_child("LoadLogPanel", false, false) == null)
	assert_true(LoadJobs.active == null, "the battle turns no registry on")
	var viewer := TerrainViewController.new()
	var viewer_screen := LoadingScreen.new()
	viewer._loading_screen_shown(viewer_screen)
	assert_true(viewer_screen.find_child("LoadLogPanel", false, false) != null)
	assert_true(LoadJobs.active != null)
	for node: Node in [battle, battle_screen, viewer, viewer_screen]:
		node.free()


func test_load_log_off_leaves_the_terrain_viewer_screen_bare() -> void:
	OS.set_environment(TerrainViewController.LOAD_LOG_ENV, "0")
	var viewer := TerrainViewController.new()
	var screen := LoadingScreen.new()
	viewer._loading_screen_shown(screen)
	OS.unset_environment(TerrainViewController.LOAD_LOG_ENV)
	assert_true(screen.find_child("LoadLogPanel", false, false) == null)
	assert_true(LoadJobs.active == null)
	viewer.free()
	screen.free()
