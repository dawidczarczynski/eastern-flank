extends TestCase
## Layout of the full screens and the journal over real frames (TASK-346k): shown again they keep
## the height of their words, the buttons stay in view and nothing reaches the ribbon. Runs
## tests/hud_layout_probe.gd in a process of its own (the runner has no frames).


func test_screens_and_journal_fit_when_shown_again() -> void:
	var output: Array = []
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://")]
	args.append_array(["-s", "res://tests/run_probe.gd", "--", "res://tests/hud_layout_probe.gd"])
	OS.execute(OS.get_executable_path(), args, output, true)
	var text := "".join(output)
	assert_true(text.contains("DONE"), "the probe ran to its end: " + text.right(400))
	for line in text.split("\n"):
		assert_false(line.begins_with("BAD") or line.begins_with("SCRIPT ERROR"), line)
